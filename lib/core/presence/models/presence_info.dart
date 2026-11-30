/// A server decision with a bounded lease, independent of device wall time.
class PresenceInfo {
  final String userId;
  final bool isOnline;
  final DateTime? lastSeen;
  final DateTime? updatedAt;

  final DateTime serverNow;
  final Duration _onlineFor;
  final Duration Function() _elapsed;

  PresenceInfo._({
    required this.userId,
    required this.isOnline,
    required this.lastSeen,
    required this.updatedAt,
    required this.serverNow,
    required Duration onlineFor,
    required Duration Function() elapsed,
  }) : _onlineFor = onlineFor,
       _elapsed = elapsed;

  /// [elapsed] starts before the request, so network delay consumes the lease.
  factory PresenceInfo.fromMap(
    Map<String, dynamic> map, {
    required Duration Function() elapsed,
  }) {
    DateTime? parseUtc(dynamic raw) =>
        raw == null ? null : DateTime.parse(raw.toString());

    return PresenceInfo._(
      userId: map['user_id'] as String,
      isOnline: map['is_online'] as bool? ?? false,
      lastSeen: parseUtc(map['last_seen']),
      updatedAt: parseUtc(map['updated_at']),
      serverNow: DateTime.parse(map['server_now'] as String).toUtc(),
      onlineFor: Duration(
        milliseconds: ((map['online_for_ms'] as num?)?.toInt() ?? 0).clamp(
          0,
          90000,
        ),
      ),
      elapsed: elapsed,
    );
  }

  bool get isEffectivelyOnline => isOnline && _elapsed() < _onlineFor;

  DateTime get estimatedServerNow => serverNow.add(_elapsed());

  /// Refresh selector identity when the lease expires or last-seen text ages.
  PresenceInfo tick() => PresenceInfo._(
    userId: userId,
    isOnline: isOnline,
    lastSeen: lastSeen,
    updatedAt: updatedAt,
    serverNow: serverNow,
    onlineFor: _onlineFor,
    elapsed: _elapsed,
  );
}
