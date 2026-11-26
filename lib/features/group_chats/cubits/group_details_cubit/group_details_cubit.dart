import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:social_media_app/core/chat_shared/controllers/chat_search_controller.dart';
import 'package:social_media_app/core/connectivity/services/connectivity_banner_controller.dart';
import 'package:social_media_app/core/mentions/mentions.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/cache/repository/media_cache_repository.dart';
import '../../../../core/cache/services/messages_snapshot_cache.dart';
import '../../../../core/chat_shared/helpers/message_reaction_preview_helper.dart';
import '../../../../core/errors/supabase_error_mapper.dart';
import '../../../../core/helpers/safe_emit_mixin.dart';
import '../../../../core/messaging/message_reconciler.dart';
import '../../../../core/messaging/outgoing_message_coordinator.dart';
import '../../../../core/messaging/group_outgoing_adapter.dart';
import '../../../../core/presence/models/chat_action_type.dart';
import '../../../../core/services/fcm_services.dart';
import '../../../../core/supabase/supabase_provider.dart';
import '../../../../core/localization/app_l10n.dart';
import '../../../../core/toast/app_toast.dart';
import '../../../../core/utilities/supabase_constants.dart';
import '../../../../core/audio/voice_recorder/services/audio_compression_service.dart';
import '../../../../core/helpers/selected_message_star_controller.dart';
import '../../../reactions/services/reaction_profile_resolver.dart';
import '../../helpers/group_chat_clear_store.dart';
import '../../helpers/group_role_resolver.dart';
import '../../models/group_member_model.dart';
import '../../models/group_header_stats.dart';
import '../../models/group_model.dart';
import '../../models/group_presence_entry.dart';
import '../../models/groupe_message_model.dart';
import '../../services/group_chat_services.dart';
import '../../widgets/group_chat_reaction_overlay.dart';
import '../group_list_cubit/group_list_cubit.dart';
part 'group_details_state.dart';
part 'group_messages_stream_mixin.dart';
part 'group_mentions_mixin.dart';
part 'group_reactions_mixin.dart';
part 'group_media_upload_mixin.dart';
part 'group_edit_mixin.dart';
part 'group_selection_mixin.dart';

class GroupDetailsCubit extends Cubit<GroupDetailsState>
    with
        GroupMessagesStreamMixin,
        GroupMentionsMixin,
        GroupReactionsMixin,
        GroupEditMixin,
        GroupMediaUploadMixin,
        GroupSelectionMixin,
        WidgetsBindingObserver,
        SafeEmitMixin<GroupDetailsState> {
  @override
  final GroupChatServices _services;
  @override
  final GroupModel group;
  @override
  final GroupListCubit groupListCubit;
  @override
  final MediaCacheRepository _mediaCacheRepository;

  @override
  final AudioCompressionService _audioCompressionService;
  final OutgoingMessageCoordinator _outgoing;
  final String _accountId;

  static final _snapshotCache = MessagesSnapshotCache<GroupMessageModel>(
    toCacheJson: (m) => m.toCacheJson(),
    fromJson: GroupMessageModel.fromJson,
  );

  static final _reconciler = MessageReconciler<GroupMessageModel>(
    idOf: (m) => m.id,
    clientMessageIdOf: (m) => m.clientMessageId,
    createdAtOf: (m) => m.createdAt,
    merge:
        (existing, incoming) => incoming.copyWith(
          reactions: incoming.reactions,
          reactionsCreatedAt:
              incoming.reactionsCreatedAt ?? existing.reactionsCreatedAt,
          mentions:
              incoming.mentions.isNotEmpty
                  ? incoming.mentions
                  : existing.mentions,
        ),
  );

  Set<String> _protectedKeys = {};
  final Set<String> _canceledOutgoingCids = {};

  GroupDetailsCubit(
    this._services,
    this.group,
    this.groupListCubit,
    this._mediaCacheRepository, {
    AudioCompressionService? audioCompressionService,
    OutgoingMessageCoordinator? outgoingCoordinator,
    String Function()? currentUserIdProvider,
  }) : _audioCompressionService =
           audioCompressionService ?? AudioCompressionService(),
       _outgoing = outgoingCoordinator ?? OutgoingMessageCoordinator.instance,
       _accountId = (currentUserIdProvider ?? (() => SupabaseProvider.id))(),
       super(GroupDetailsLoading()) {
    WidgetsBinding.instance.addObserver(this);
    _outgoing.addListener(_onOutgoingChanged);
    _onOutgoingChanged();
  }

  String? _outgoingVisualSignature;
  void _onOutgoingChanged() {
    if (isClosed) return;
    final accountId = _accountId;
    final ops = _outgoing.forConversation<GroupMessageModel>(
      accountId,
      'group',
      group.id,
    );
    final progressIds = <String>{};
    for (final op in ops) {
      final cid = op.payload.key.cid;
      if ((op.phase == OutgoingPhase.preparing ||
              op.phase == OutgoingPhase.uploading) &&
          (op.payload.imageFile != null ||
              op.payload.videoFile != null ||
              op.payload.voiceFile != null ||
              op.payload.documentFile != null)) {
        progressIds.add(cid);
        uploadProgressMap[cid] = op.progress ?? 0;
        progressNotifierFor(cid).value = op.progress ?? 0;
      }
    }
    for (final cid in uploadProgressMap.keys.toList()) {
      if (!progressIds.contains(cid)) {
        uploadProgressMap.remove(cid);
        disposeProgressNotifier(cid);
      }
    }
    final signature = ops
        .map(
          (o) =>
              '${o.payload.key.cid}:${o.phase}:${o.confirmed == null ? '' : 'confirmed'}',
        )
        .join('|');
    if (ops.isEmpty && _outgoingVisualSignature == null) {
      _outgoingVisualSignature = '';
      return;
    }
    if (signature == _outgoingVisualSignature) return;
    _outgoingVisualSignature = signature;
    final activeCids = ops.map((o) => o.payload.key.cid).toSet();
    final clearedAt = GroupChatClearStore.instance.clearedAtFor(group.id);
    cachedMessages =
        cachedMessages
            .where(
              (m) =>
                  (clearedAt == null || m.createdAt.isAfter(clearedAt)) &&
                  (m.clientMessageId == null ||
                      m.id != m.clientMessageId ||
                      activeCids.contains(m.clientMessageId)),
            )
            .toList();
    cachedMessages = _overlayOutgoing(cachedMessages);
    _emitLoaded(force: true);
  }

  List<GroupMessageModel> _overlayOutgoing(List<GroupMessageModel> source) {
    final accountId = _accountId;
    final clearedAt = GroupChatClearStore.instance.clearedAtFor(group.id);
    var result =
        source
            .where((m) => clearedAt == null || m.createdAt.isAfter(clearedAt))
            .toList();
    for (final op in _outgoing.forConversation<GroupMessageModel>(
      accountId,
      'group',
      group.id,
    )) {
      if (clearedAt != null &&
          !op.payload.optimistic.createdAt.isAfter(clearedAt)) {
        continue;
      }
      result = _reconciler.applyPointEvent(
        result,
        op.confirmed ?? op.payload.optimistic,
      );
      _protectedKeys.add(
        correlationKeyFor(
          id: op.payload.key.cid,
          clientMessageId: op.payload.key.cid,
        ),
      );
    }
    return result;
  }

  Future<void> _handoffConfirmed(
    String accountId,
    List<GroupMessageModel> source,
    List<GroupMessageModel> visible,
  ) async {
    await _snapshotCache.persistAndWait(
      'group_messages_snapshot_${group.id}',
      visible
          .where((m) => m.clientMessageId == null || m.id != m.clientMessageId)
          .toList(),
    );
    for (final m in source) {
      final cid = m.clientMessageId;
      if (cid != null) {
        _outgoing.releaseDelivered(
          OutgoingKey(accountId, 'group', group.id, cid),
        );
      }
    }
  }

  int _messagesEpoch = 0;
  AppLifecycleState? _lastLifecycleState;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasBackgrounded =
        _lastLifecycleState == AppLifecycleState.paused ||
        _lastLifecycleState == AppLifecycleState.inactive ||
        _lastLifecycleState == AppLifecycleState.hidden;
    _lastLifecycleState = state;

    if (state == AppLifecycleState.resumed && wasBackgrounded && isMember) {
      _listenMembership();
      _listenGroupPolicy();
      _listenMessages();
      _listenReadReceipts();
      _listenPresence();
    }
  }

  @override
  List<GroupMessageModel> cachedMessages = [];
  @override
  String? _messagesSnapshotKey;

  @override
  final ValueNotifier<bool> isAtBottomNotifier = ValueNotifier<bool>(true);

  bool get isUserAtBottom => isAtBottomNotifier.value;

  void setUserAtBottom(bool isAtBottom) {
    isAtBottomNotifier.value = isAtBottom;
  }

  GroupPresenceSnapshot get presence => _presence;
  Stream<GroupHeaderStats> watchHeaderStats() =>
      _services.watchGroupHeaderStats(group.id);

  @override
  final Map<String, double> uploadProgressMap = {};
  final Map<String, ValueNotifier<double>> uploadProgressNotifiers = {};

  @override
  final ValueNotifier<GroupMessageModel?> replyToMessage = ValueNotifier(null);
  final ValueNotifier<GroupMessageModel?> editingMessage = ValueNotifier(null);
  final ValueNotifier<String?> highlightedMessageId = ValueNotifier(null);

  @override
  String get currentUserId => _accountId;
  @override
  bool isMember = true;

  /// Live copy of `groups.who_can_send` / my active role (kept fresh by the
  /// realtime watchers in [GroupMessagesStreamMixin]).
  @override
  GroupWhoCanSend whoCanSend = GroupWhoCanSend.all;
  @override
  GroupMemberRole? myRole;

  /// Mirrors `can_send_in_group`. Reactions and joining a running call stay
  /// allowed for restricted members, so they never read this flag.
  @override
  bool get canSendMessages {
    if (!isMember) return false;
    final role =
        myRole ??
        (group.createdBy == currentUserId ? GroupMemberRole.owner : null);
    if (role == null) return whoCanSend == GroupWhoCanSend.all;
    return whoCanSend.allows(role);
  }

  /// Clears every in-flight compose state when sending becomes restricted.
  @override
  void _handleSendPermissionChange() {
    if (canSendMessages) return;
    replyToMessage.value = null;
    editingMessage.value = null;
    stopRecordingAction();
  }

  /// Optimistic patch from the owner's settings screen.
  void applyPolicyLocal({GroupWhoCanSend? whoCanSend}) {
    if (whoCanSend == null || whoCanSend == this.whoCanSend) return;
    this.whoCanSend = whoCanSend;
    _handleSendPermissionChange();
    _emitLoaded(force: true);
  }

  bool get hasConfirmedInitialLoad => _hasReceivedFirstStreamEvent;

  final GroupChatReactionProfileResolver reactionProfileResolver =
      GroupChatReactionProfileResolver();

  late final ChatSearchController<GroupMessageModel> searchController =
      ChatSearchController<GroupMessageModel>(
        getMessages: () => cachedMessages,
        getSearchableText:
            (m) => (m.caption?.isNotEmpty == true ? m.caption! : m.text),
        getId: (m) => m.id,
      );

  Future<void> init() async {
    _messagesSnapshotKey = 'group_messages_snapshot_${group.id}';
    _onOutgoingChanged();

    final listState = groupListCubit.state;
    final liveGroup =
        listState is GroupListLoaded
            ? listState.groups.firstWhere(
              (g) => g.id == group.id,
              orElse: () => group,
            )
            : group;
    isMember = liveGroup.isMember;
    whoCanSend = liveGroup.whoCanSend;
    myRole = liveGroup.myRole;

    final clearedAt = GroupChatClearStore.instance.clearedAtFor(group.id);
    final rawDiskMessages =
        _readMessagesSnapshot(_messagesSnapshotKey!)
            .where((m) => clearedAt == null || m.createdAt.isAfter(clearedAt))
            .toList();
    if (rawDiskMessages.isNotEmpty) {
      final diskMessages = _reconciler.dedupe(rawDiskMessages);

      for (var m in diskMessages) {
        if (m.mentions.isNotEmpty) {
          _mentionsCache[m.id] = List<MentionRef>.from(m.mentions);
        }

        if (m.reactions.isNotEmpty) {
          _reactionsCache[m.id] = Map<String, String>.from(m.reactions);
        }
      }

      cachedMessages = _overlayOutgoing(diskMessages);
      _isFirstLoad = false;
      emit(
        GroupDetailsLoaded(
          messages: cachedMessages,
          uploadProgress: Map.of(uploadProgressMap),
          isMember: isMember,
          canSendMessages: canSendMessages,
          whoCanSend: whoCanSend,
        ),
      );
    } else {
      if (cachedMessages.isEmpty) emit(GroupDetailsLoading());
    }

    if (isMember) {
      groupListCubit.setActiveGroupId(group.id);
    }

    try {
      final confirmedIsMember = await _services.checkIsActiveMember(
        groupId: group.id,
        userId: currentUserId,
      );
      if (isClosed) return;
      if (confirmedIsMember != isMember) {
        isMember = confirmedIsMember;
        _emitLoaded(force: true);
      }
    } catch (e) {
      debugPrint('[GroupDetailsCubit] membership check failed: $e');
    }

    if (isClosed) return;
    groupListCubit.setActiveGroupId(group.id);
    _listenMembership();
    _listenGroupPolicy();
    _listenMentions();
    _listenReactions();
    _listenMessages();
    _listenReadReceipts();
    _listenPresence();
    isAtBottomNotifier.addListener(_recomputeListVisiblePresence);
    unawaited(markRead());
  }

  @override
  void _emitLoaded({bool force = false}) {
    if (_isFirstLoad && !force) return;
    emit(
      GroupDetailsLoaded(
        messages: cachedMessages,
        uploadProgress: Map.of(uploadProgressMap),
        isMember: isMember,
        canSendMessages: canSendMessages,
        whoCanSend: whoCanSend,
      ),
    );
  }

  Future<List<String>> getMemberIdsForMentions() =>
      _services.getGroupMemberIds(group.id);

  @override
  void _persistMessagesSnapshot(String key, List<GroupMessageModel> messages) {
    return _snapshotCache.persist(
      key,
      messages
          .where((m) => m.clientMessageId == null || m.id != m.clientMessageId)
          .toList(),
    );
  }

  List<GroupMessageModel> _readMessagesSnapshot(String key) {
    return _snapshotCache.read(key);
  }

  @override
  Future<void> markRead() async {
    if (!isMember) return;
    final latestServerTime =
        cachedMessages.isNotEmpty ? cachedMessages.first.createdAt : null;
    groupListCubit.beginMarkGroupRead(
      group.id,
      upToServerTime: latestServerTime,
    );
    try {
      await _services.markGroupMessagesRead(group.id);
    } finally {
      groupListCubit.endMarkGroupRead(group.id);
    }
  }

  int? findMessageIndex(String messageId) {
    final index = cachedMessages.indexWhere((m) => m.id == messageId);
    return index == -1 ? null : index;
  }

  Future<void> scrollToMessage({
    required String messageId,
    required ItemScrollController itemScrollController,
  }) async {
    final index = cachedMessages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    await itemScrollController.scrollTo(
      index: index,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
      alignment: 0.3,
    );

    highlightedMessageId.value = messageId;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!isClosed) highlightedMessageId.value = null;
    });
  }

  GroupModel get currentGroup => group;

  void onGroupAvatarUpdated(String newUrl) {}

  ValueNotifier<double> progressNotifierFor(String messageId) {
    return uploadProgressNotifiers.putIfAbsent(
      messageId,
      () => ValueNotifier<double>(0),
    );
  }

  void disposeProgressNotifier(String messageId) {
    uploadProgressNotifiers.remove(messageId)?.dispose();
  }

  OutgoingPhase? outgoingPhaseFor(String cid) =>
      _outgoing
          .find<GroupMessageModel>(
            OutgoingKey(currentUserId, 'group', group.id, cid),
          )
          ?.phase;

  void retryMessage(String cid) =>
      _outgoing.retry(OutgoingKey(currentUserId, 'group', group.id, cid));

  void discardConfirmedOutgoing(String cid) => _outgoing.discardConfirmed(
    OutgoingKey(currentUserId, 'group', group.id, cid),
  );

  @override
  Future<void> close() async {
    _outgoing.removeListener(_onOutgoingChanged);
    WidgetsBinding.instance.removeObserver(this);
    final latestServerTime =
        cachedMessages.isNotEmpty ? cachedMessages.first.createdAt : null;
    if (isMember) {
      groupListCubit.beginMarkGroupRead(
        group.id,
        upToServerTime: latestServerTime,
      );
      unawaited(
        _services.markGroupMessagesRead(group.id).whenComplete(() {
          groupListCubit.endMarkGroupRead(group.id);
        }),
      );
    } else {
      groupListCubit.resetGroupUnreadCount(
        group.id,
        upToServerTime: latestServerTime,
      );
    }
    groupListCubit.setActiveGroupId(null);
    _messagesSubscription?.cancel();
    _readReceiptsSubscription?.cancel();
    _typingSubscription?.cancel();
    _membershipSubscription?.cancel();
    _policySubscription?.cancel();
    _typingDebounce?.cancel();

    await super.close();

    isAtBottomNotifier.dispose();
    searchController.dispose();
    for (final notifier in uploadProgressNotifiers.values) {
      notifier.dispose();
    }
    replyToMessage.dispose();
    editingMessage.dispose();
    highlightedMessageId.dispose();
  }
}
