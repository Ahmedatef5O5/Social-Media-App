import 'package:flutter_test/flutter_test.dart';
import 'package:social_media_app/core/presence/models/presence_info.dart';

void main() {
  Map<String, dynamic> snapshot({String year = '2026', bool online = true}) => {
    'user_id': 'peer',
    'is_online': online,
    'last_seen': '$year-01-01T00:00:00Z',
    'updated_at': '$year-01-01T00:00:00Z',
    'server_now': '$year-01-01T00:00:30Z',
    'online_for_ms': 60000,
  };

  test('freshness ignores device calendar, even decades away from server', () {
    for (final year in ['1970', '2100']) {
      var elapsed = Duration.zero;
      final info = PresenceInfo.fromMap(
        snapshot(year: year),
        elapsed: () => elapsed,
      );
      expect(info.isEffectivelyOnline, isTrue);
      elapsed = const Duration(milliseconds: 59999);
      expect(info.isEffectivelyOnline, isTrue);
      elapsed = const Duration(seconds: 60);
      expect(info.isEffectivelyOnline, isFalse);
    }
  });

  test('network delay consumes validity rather than renewing it', () {
    final info = PresenceInfo.fromMap(
      snapshot(),
      elapsed: () => const Duration(seconds: 65),
    );
    expect(info.isEffectivelyOnline, isFalse);
  });

  test('offline decision wins over a positive lease', () {
    final info = PresenceInfo.fromMap(
      snapshot(online: false),
      elapsed: () => Duration.zero,
    );
    expect(info.isEffectivelyOnline, isFalse);
  });

  test('hidden presence carries neither last-seen nor online fallback', () {
    final info = PresenceInfo.fromMap({
      ...snapshot(online: false),
      'last_seen': null,
      'updated_at': null,
      'online_for_ms': 0,
    }, elapsed: () => Duration.zero);
    expect(info.lastSeen, isNull);
    expect(info.isEffectivelyOnline, isFalse);
  });

  test('last-seen clock advances only by monotonic elapsed time', () {
    var elapsed = const Duration(seconds: 7);
    final info = PresenceInfo.fromMap(
      snapshot(year: '1970'),
      elapsed: () => elapsed,
    );
    expect(info.estimatedServerNow.difference(info.lastSeen!).inSeconds, 37);
    elapsed = const Duration(seconds: 70);
    final tick = info.tick();
    expect(tick.estimatedServerNow.difference(tick.lastSeen!).inSeconds, 100);
    expect(tick.isEffectivelyOnline, isFalse);
    expect(identical(tick, info), isFalse);
  });

  test('raw realtime rows cannot become authoritative snapshots', () {
    final raw = snapshot()..remove('server_now');
    expect(
      () => PresenceInfo.fromMap(raw, elapsed: () => Duration.zero),
      throwsA(isA<TypeError>()),
    );
  });
}
