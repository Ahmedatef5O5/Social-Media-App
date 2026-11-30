import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../bootstrap/app_bootstrap.dart';
import '../../../helpers/safe_emit_mixin.dart';
import '../../../observability/error_category.dart';
import '../../../observability/observability.dart';
import '../../../observability/realtime_diagnostics.dart';
import '../../../supabase/supabase_provider.dart';
import '../../../utilities/supabase_constants.dart';
import '../../models/presence_info.dart';
import '../../services/presence_snapshot_service.dart';

class PresenceCubit extends Cubit<Map<String, PresenceInfo>>
    with WidgetsBindingObserver, SafeEmitMixin<Map<String, PresenceInfo>> {
  PresenceCubit({SupabaseClient? client, PresenceSnapshotService? snapshots})
    : _injectedClient = client,
      _injectedSnapshots = snapshots,
      super(const {}) {
    WidgetsBinding.instance.addObserver(this);
    unawaited(_init());
  }

  /// Realtime accepts at most 100 values inside an `in` filter.
  static const int maxIdsPerChannel = 100;
  static const int maxLiveChannels = 3;
  static const int maxLiveIds = maxIdsPerChannel * maxLiveChannels;

  static const Duration _reconcileDebounce = Duration(milliseconds: 1200);
  static const Duration _reconcileMaxWait = Duration(seconds: 3);
  static const Duration _retryDelay = Duration(seconds: 5);
  static const String _channelPrefix = 'presence_scope_';

  final SupabaseClient? _injectedClient;
  final PresenceSnapshotService? _injectedSnapshots;
  SupabaseClient get _supabase => _injectedClient ?? SupabaseProvider.client;

  final Map<String, int> _interest = <String, int>{};

  Set<String> _liveIds = <String>{};

  final List<RealtimeChannel> _channels = <RealtimeChannel>[];
  final Map<String, PresenceInfo> _pending = <String, PresenceInfo>{};

  StreamSubscription<AuthState>? _authSub;
  Timer? _reconcileTimer;
  Timer? _retryTimer;
  Timer? _snapshotTimer;
  Timer? _leaseTimer;
  Timer? _snapshotDebounce;
  final Map<String, bool> _renderedOnline = {};
  bool _resyncing = false;
  bool _resyncAgain = false;
  bool _channelsNeedRebuild = false;
  final Set<String> _snapshotIds = {};
  bool _foreground = true;
  int _leaseTicks = 0;
  DateTime? _firstPendingAt;

  bool _ready = false;
  bool _reconciling = false;
  bool _reconcileAgain = false;
  bool _overflowReported = false;
  int _generation = 0;
  int _channelEpoch = 0;
  String? _sessionUserId;

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  PresenceInfo? of(String userId) => state[userId];

  bool isOnline(String userId) => state[userId]?.isEffectivelyOnline ?? false;

  void watch(String userId) => watchAll([userId]);

  void unwatch(String userId) => unwatchAll([userId]);

  void watchAll(Iterable<String> userIds) {
    if (isClosed) return;
    var changed = false;
    for (final id in userIds) {
      if (id.isEmpty) continue;
      final next = (_interest[id] ?? 0) + 1;
      _interest[id] = next;
      if (next == 1) changed = true;
    }
    if (changed) _scheduleReconcile();
  }

  void unwatchAll(Iterable<String> userIds) {
    if (isClosed) return;
    var changed = false;
    for (final id in userIds) {
      final current = _interest[id];
      if (current == null) continue;
      if (current <= 1) {
        _interest.remove(id);
        changed = true;
      } else {
        _interest[id] = current - 1;
      }
    }
    if (changed) _scheduleReconcile();
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> _init() async {
    try {
      if (_injectedClient == null) await waitForCoreServicesReady();
      if (isClosed) return;

      _sessionUserId = _supabase.auth.currentUser?.id;
      _authSub = _supabase.auth.onAuthStateChange.listen(_onAuth);
      _ready = true;
      _startTimers();

      if (_interest.isNotEmpty) _scheduleReconcile();
    } catch (e, st) {
      obs.recordError(
        e,
        st,
        category: ErrorCategory.realtime,
        feature: 'presence',
        operation: 'init',
        reason: 'PresenceCubit init failed',
      );
    }
  }

  void _onAuth(AuthState authState) {
    if (isClosed) return;
    switch (authState.event) {
      case AuthChangeEvent.signedOut:
        _endSession();
      case AuthChangeEvent.signedIn:
        {
          final uid = authState.session?.user.id;
          if (uid != null && uid != _sessionUserId) {
            _endSession();
            _sessionUserId = uid;
          }
          if (_channels.isEmpty && _interest.isNotEmpty) _scheduleReconcile();
        }
      case AuthChangeEvent.tokenRefreshed:
        if (_channels.isEmpty && _interest.isNotEmpty) _scheduleReconcile();
        _queueSnapshot();
      default:
        break;
    }
  }

  void _startTimers() {
    _snapshotTimer?.cancel();
    _leaseTimer?.cancel();
    _snapshotTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _queueSnapshot();
    });
    _leaseTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (isClosed || state.isEmpty) return;
      final refreshText = ++_leaseTicks % 30 == 0;
      var changed = false;
      final next = Map<String, PresenceInfo>.of(state);
      for (final entry in state.entries) {
        final online = entry.value.isEffectivelyOnline;
        if (refreshText || _renderedOnline[entry.key] != online) {
          next[entry.key] = entry.value.tick();
          _renderedOnline[entry.key] = online;
          changed = true;
        }
      }
      if (changed) emit(next);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isClosed) return;
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      // A suspended monotonic timer is platform-dependent: discard old leases.
      _generation++;
      _pending.clear();
      _snapshotIds.clear();
      _renderedOnline.clear();
      _liveIds = {};
      emit(const {});
      _startTimers();
      _scheduleReconcile();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _generation++;
      _snapshotTimer?.cancel();
      _leaseTimer?.cancel();
      _snapshotDebounce?.cancel();
      _snapshotDebounce = null;
      _pending.clear();
      _snapshotIds.clear();
    }
  }

  void _queueSnapshot([Iterable<String>? ids]) {
    if (isClosed || !_foreground || !_isAuthenticated) return;
    final live = _interest.keys.take(maxLiveIds).toSet();
    _snapshotIds.addAll((ids ?? live).where(live.contains));
    if (_snapshotIds.isEmpty) return;
    // Fixed batching window: frequent heartbeats cannot postpone the fetch.
    _snapshotDebounce ??= Timer(const Duration(milliseconds: 300), () {
      _snapshotDebounce = null;
      unawaited(_resyncSnapshot(_generation));
    });
  }

  /// Drops everything that belongs to the previous account. Widget interest is
  /// kept: it is balanced by widget mount/dispose, not by auth events.
  void _endSession() {
    _generation++;
    _sessionUserId = null;
    _reconcileTimer?.cancel();
    _retryTimer?.cancel();
    _firstPendingAt = null;
    _pending.clear();
    _renderedOnline.clear();
    _snapshotIds.clear();
    _liveIds = <String>{};
    unawaited(_teardownChannels());
    if (state.isNotEmpty) emit(const {});
  }

  // ---------------------------------------------------------------------------
  // Reconciliation (interest set -> snapshot + channels)
  // ---------------------------------------------------------------------------

  bool get _isAuthenticated {
    try {
      return _supabase.auth.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  void _scheduleReconcile() {
    if (isClosed || !_ready) return;

    final now = DateTime.now();
    _firstPendingAt ??= now;
    final waited = now.difference(_firstPendingAt!);
    final delay =
        waited >= _reconcileMaxWait ? Duration.zero : _reconcileDebounce;

    _reconcileTimer?.cancel();
    _reconcileTimer = Timer(delay, () {
      _firstPendingAt = null;
      unawaited(_reconcile());
    });
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelay, _scheduleReconcile);
  }

  Future<void> _reconcile() async {
    if (isClosed || !_ready || !_foreground || !_isAuthenticated) return;
    if (_reconciling) {
      _reconcileAgain = true;
      return;
    }

    _reconciling = true;
    try {
      do {
        _reconcileAgain = false;
        await _reconcileOnce();
      } while (_reconcileAgain && !isClosed);
    } catch (e, st) {
      obs.recordError(
        e,
        st,
        category: ErrorCategory.realtime,
        feature: 'presence',
        operation: 'reconcile',
        reason: 'presence reconcile failed',
      );
      _scheduleRetry();
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _reconcileOnce() async {
    final generation = _generation;
    final desired = _interest.keys.take(maxLiveIds).toList(growable: false);
    _reportOverflowIfNeeded();

    final desiredSet = desired.toSet();
    final needsChannels =
        desired.isNotEmpty && (_channels.isEmpty || _channelsNeedRebuild);
    if (!needsChannels && setEquals(desiredSet, _liveIds)) return;

    if (desired.isEmpty) {
      await _teardownChannels();
      _liveIds = <String>{};
      if (state.isNotEmpty) emit(const {});
      return;
    }

    _channelsNeedRebuild = false;
    await _rebuildChannels(desired, generation);
    if (isClosed || generation != _generation) return;

    final failed = await _fetchSnapshot(desired, generation);
    if (isClosed || generation != _generation) return;

    _liveIds = desiredSet.difference(failed);
    _pruneState(desiredSet);
    if (failed.isNotEmpty) _scheduleRetry();
  }

  void _reportOverflowIfNeeded() {
    if (_interest.length > maxLiveIds) {
      if (_overflowReported) return;
      _overflowReported = true;
      obs.breadcrumb(
        'presence interest ${_interest.length} exceeds cap $maxLiveIds',
        feature: 'presence',
      );
    } else {
      _overflowReported = false;
    }
  }

  void _pruneState(Set<String> keep) {
    _renderedOnline.removeWhere((id, _) => !keep.contains(id));
    _snapshotIds.removeWhere((id) => !keep.contains(id));
    if (state.keys.every(keep.contains)) return;
    emit({
      for (final entry in state.entries)
        if (keep.contains(entry.key)) entry.key: entry.value,
    });
  }

  // ---------------------------------------------------------------------------
  // Snapshot
  // ---------------------------------------------------------------------------

  /// Returns the ids whose snapshot failed (they are retried later).
  Future<Set<String>> _fetchSnapshot(List<String> ids, int generation) async {
    final failed = <String>{};
    for (var i = 0; i < ids.length; i += maxIdsPerChannel) {
      final chunk = ids.sublist(i, math.min(i + maxIdsPerChannel, ids.length));
      try {
        final rows = await (_injectedSnapshots ??
                PresenceSnapshotService(_supabase))
            .fetch(chunk);
        if (isClosed || generation != _generation) return failed;
        for (final info in rows) {
          if (_interest.containsKey(info.userId)) _stage(info);
        }
        _flush();
      } catch (e, st) {
        failed.addAll(chunk);
        obs.recordError(
          e,
          st,
          category: ErrorCategory.realtime,
          feature: 'presence',
          operation: 'snapshot',
          reason: 'presence snapshot failed for ${chunk.length} ids',
        );
      }
    }
    return failed;
  }

  Future<void> _resyncSnapshot(int generation) async {
    if (isClosed || generation != _generation || !_foreground) return;
    if (_resyncing) {
      _resyncAgain = true;
      return;
    }
    _resyncing = true;
    try {
      do {
        _resyncAgain = false;
        final ids = _snapshotIds.where(_interest.containsKey).toList();
        _snapshotIds.clear();
        await _fetchSnapshot(ids, _generation);
      } while (_resyncAgain && !isClosed && _foreground && _isAuthenticated);
    } finally {
      _resyncing = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Channels
  // ---------------------------------------------------------------------------

  Future<void> _rebuildChannels(List<String> ids, int generation) async {
    await _teardownChannels();
    if (isClosed || generation != _generation) return;

    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    _channelEpoch++;
    final epoch = _channelEpoch;
    for (var i = 0, n = 0; i < ids.length; i += maxIdsPerChannel, n++) {
      final chunk = ids.sublist(i, math.min(i + maxIdsPerChannel, ids.length));
      final channel = _supabase.channel('$_channelPrefix${_channelEpoch}_$n');
      final topic = channel.topic;
      var hadError = false;

      RealtimeDiagnostics.instance.onChannelCreated(topic, ownerUserId: uid);

      channel
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: SupabaseConstants.userPresence,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.inFilter,
              column: PresenceColumns.userId,
              value: chunk,
            ),
            callback: (payload) => _onChange(payload, generation),
          )
          .subscribe((status, [error]) {
            if (isClosed ||
                generation != _generation ||
                epoch != _channelEpoch) {
              return;
            }
            switch (status) {
              case RealtimeSubscribeStatus.subscribed:
                RealtimeDiagnostics.instance.onChannelSubscribed(topic);
                hadError = false;
                _queueSnapshot(chunk);
              case RealtimeSubscribeStatus.channelError:
              case RealtimeSubscribeStatus.timedOut:
                hadError = true;
                _channelsNeedRebuild = true;
                _scheduleRetry();
                if (status == RealtimeSubscribeStatus.channelError) {
                  RealtimeDiagnostics.instance.onChannelError(
                    topic,
                    error ?? status,
                    StackTrace.current,
                  );
                }
              case RealtimeSubscribeStatus.closed:
                if (!hadError) {
                  _channelsNeedRebuild = true;
                  _scheduleRetry();
                }
                break;
            }
          });

      _channels.add(channel);
    }
  }

  Future<void> _teardownChannels() async {
    _channelEpoch++;
    if (_channels.isEmpty) return;
    final old = List<RealtimeChannel>.of(_channels);
    _channels.clear();

    await Future.wait(
      old.map((channel) async {
        RealtimeDiagnostics.instance.onChannelClosed(channel.topic);
        try {
          await _supabase.removeChannel(channel);
        } catch (e, st) {
          obs.recordError(
            e,
            st,
            category: ErrorCategory.realtime,
            feature: 'presence',
            operation: 'remove_channel',
            reason: 'failed to remove ${channel.topic}',
          );
        }
      }),
    );
  }

  void _onChange(PostgresChangePayload payload, int generation) {
    if (isClosed || generation != _generation) return;

    final isDelete = payload.eventType == PostgresChangeEvent.delete;
    final record = isDelete ? payload.oldRecord : payload.newRecord;
    final id = record[PresenceColumns.userId] as String?;
    if (id == null || !_interest.containsKey(id)) return;

    // Raw Realtime rows have no server freshness decision. Re-read via RPC.
    _queueSnapshot([id]);
  }

  // ---------------------------------------------------------------------------
  // Coalesced state updates
  // ---------------------------------------------------------------------------

  void _stage(PresenceInfo incoming) {
    final staged = _pending[incoming.userId];
    final stagedAt = staged?.serverNow;
    final incomingAt = incoming.serverNow;
    if (stagedAt != null && incomingAt.isBefore(stagedAt)) {
      return;
    }
    _pending[incoming.userId] = incoming;
  }

  void _flush() {
    if (isClosed || _pending.isEmpty) return;

    final next = Map<String, PresenceInfo>.of(state);
    for (final info in _pending.values) {
      final previousAt = next[info.userId]?.serverNow;
      final incomingAt = info.serverNow;
      if (previousAt != null && incomingAt.isBefore(previousAt)) {
        continue;
      }
      next[info.userId] = info;
      _renderedOnline[info.userId] = info.isEffectivelyOnline;
    }
    _pending.clear();
    emit(next);
  }

  // ---------------------------------------------------------------------------

  @override
  Future<void> close() async {
    WidgetsBinding.instance.removeObserver(this);
    _snapshotTimer?.cancel();
    _leaseTimer?.cancel();
    _snapshotDebounce?.cancel();
    _reconcileTimer?.cancel();
    _retryTimer?.cancel();
    await _authSub?.cancel();
    _generation++;
    await _teardownChannels();
    return super.close();
  }
}
