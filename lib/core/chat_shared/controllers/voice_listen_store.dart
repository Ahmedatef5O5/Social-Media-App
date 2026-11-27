import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local, per-account voice-listen state. Existing voices are the baseline.
class VoiceListenStore extends ChangeNotifier {
  VoiceListenStore._();
  static final instance = VoiceListenStore._();

  SharedPreferences? _prefs;
  String? _userId;
  int? _baselineMillis;
  Set<String> _heard = <String>{};
  Future<void>? _initFuture;

  String _key(String userId, String suffix) =>
      'voice_listen_v1_${userId}_$suffix';

  Future<void> init(String userId) {
    if (_userId == userId && _baselineMillis != null) return Future.value();
    if (_userId == userId && _initFuture != null) return _initFuture!;
    _userId = userId;
    _baselineMillis = null;
    _heard = <String>{};
    notifyListeners();
    final future = _load(userId);
    _initFuture = future;
    return future;
  }

  Future<void> _load(String userId) async {
    try {
      final firstOpenedAt = DateTime.now().toUtc().millisecondsSinceEpoch;
      final prefs = await SharedPreferences.getInstance();
      final baselineKey = _key(userId, 'baseline');
      var baseline = prefs.getInt(baselineKey);
      if (baseline == null) {
        baseline = firstOpenedAt;
        await prefs.setInt(baselineKey, baseline);
      }
      if (_userId != userId) return;
      _prefs = prefs;
      _baselineMillis = baseline;
      _heard =
          prefs.getStringList(_key(userId, 'heard'))?.toSet() ?? <String>{};
      notifyListeners();
    } catch (e) {
      debugPrint('Voice listen state unavailable: $e');
    } finally {
      if (_userId == userId) _initFuture = null;
    }
  }

  bool isUnheard({
    required String messageId,
    required DateTime createdAt,
    required bool isMe,
  }) =>
      !isMe &&
      _baselineMillis != null &&
      createdAt.toUtc().millisecondsSinceEpoch > _baselineMillis! &&
      !_heard.contains(messageId);

  Future<void> markHeard(String messageId) async {
    final userId = _userId;
    if (userId == null || messageId.isEmpty) return;
    if (_baselineMillis == null) await init(userId);
    if (_userId != userId || !_heard.add(messageId)) return;
    notifyListeners();
    try {
      await _prefs?.setStringList(_key(userId, 'heard'), _heard.toList());
    } catch (e) {
      debugPrint('Could not save voice listen state: $e');
    }
  }
}
