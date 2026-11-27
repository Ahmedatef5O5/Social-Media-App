import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:video_player/video_player.dart';
import '../../cache/repository/media_cache_repository.dart';

class VoiceQueueItem {
  final String playbackKey;
  final String messageId;
  final String url;
  const VoiceQueueItem(this.playbackKey, this.messageId, this.url);
}

/// One native player across chat bubbles and the shared-media viewer.
class VoicePlaybackController extends ChangeNotifier {
  VoicePlaybackController._();
  static final instance = VoicePlaybackController._();

  // Older voice messages stored the image/video optimization chain in their
  // Cloudinary URL. Fetch the original audio so both sides use the same bytes.
  static String _originalAudioSource(String source) {
    const transformed = '/video/upload/c_limit,w_1280,h_1280,q_auto,f_auto/';
    if (!source.contains(transformed)) return source;
    final uri = Uri.tryParse(source);
    if (uri == null ||
        uri.host != 'res.cloudinary.com' ||
        uri.pathSegments.any((segment) => segment.startsWith('s--'))) {
      return source;
    }
    const audioExtensions = {
      'm4a',
      'aac',
      'mp3',
      'ogg',
      'wav',
      'opus',
      'flac',
      'amr',
    };
    final name = uri.pathSegments.last.toLowerCase();
    if (!audioExtensions.any((ext) => name.endsWith('.$ext'))) return source;
    return source.replaceFirst(transformed, '/video/upload/');
  }

  VideoPlayerController? _player;
  String? _key;
  String? _playerKey;
  String? _playerSource;
  final _uploaded = <String, String>{};
  Future<void> Function()? _cleanupOnRelease;

  // Optimistic rows may still refer to the recording until realtime/ack arrives.
  // Keep an open native player's source alive across that handoff.
  Future<void> finishUpload(
    String local,
    String url,
    Future<void> Function() cleanup,
  ) {
    if (_uploaded.length >= 256) _uploaded.remove(_uploaded.keys.first);
    _uploaded[local] = url;
    if (_playerSource == local) {
      _cleanupOnRelease = cleanup;
      return Future.value();
    }
    return cleanup();
  }

  /// A canceled send has no remote URL, but playback may still own its source.
  Future<void> finishCanceledUpload(
    String local,
    Future<void> Function() cleanup,
  ) {
    if (_playerSource == local) {
      _cleanupOnRelease = cleanup;
      return Future.value();
    }
    return cleanup();
  }

  bool _preparing = false;
  String? _failedKey;
  bool failed(String key) => _failedKey == key;
  int _request = 0;
  CancelToken? _download;
  Future<void> _queue = Future.value();
  AudioPlayer? _tone;
  final Map<String, Duration> durationCache = {};
  String? _sequenceScope;
  List<VoiceQueueItem> _sequence = const [];
  MediaCacheRepository? _sequenceCache;
  bool Function()? _mayAdvance;
  void Function(String messageId)? _onVoiceStarted;
  bool _sequenceArmed = false;
  double _sequenceSpeed = 1.0;
  VideoPlayerController? _completionHandledFor;

  void configureSequence({
    required String scope,
    required List<VoiceQueueItem> newestFirst,
    required MediaCacheRepository cache,
    required bool Function() mayAdvance,
    required void Function(String messageId) onVoiceStarted,
  }) {
    if (_sequenceScope != scope) _sequenceArmed = false;
    _sequenceScope = scope;
    _sequence = newestFirst;
    _sequenceCache = cache;
    _mayAdvance = mayAdvance;
    _onVoiceStarted = onVoiceStarted;
  }

  void cancelSequence() => _sequenceArmed = false;

  void clearSequence(String scope) {
    if (_sequenceScope != scope) return;
    _sequenceArmed = false;
    _sequenceScope = null;
    _sequence = const [];
    _sequenceCache = null;
    _mayAdvance = null;
    _onVoiceStarted = null;
  }

  Future<void> _advanceAfterCompletion(
    String finishedKey,
    int ticket,
    String scope,
  ) async {
    if (!_sequenceArmed ||
        ticket != _request ||
        _sequenceScope != scope ||
        _mayAdvance?.call() != true) {
      return;
    }
    final index = _sequence.indexWhere((m) => m.playbackKey == finishedKey);
    if (index <= 0) {
      _sequenceArmed = false;
      return;
    }
    final next = _sequence[index - 1];
    // The immediate next message is the only eligible message.
    if (next.url.isEmpty) {
      _sequenceArmed = false;
      return;
    }
    final cache = _sequenceCache;
    if (cache == null) return;
    await toggle(
      next.playbackKey,
      next.url,
      _sequenceSpeed,
      cache,
      fromSequence: true,
    );
  }

  VideoPlayerController? controllerFor(String key) =>
      _playerKey == key ? _player : null;

  Future<void> seek(String key, Duration target) => _enqueue(() async {
    final player = controllerFor(key);
    if (player == null || !player.value.isInitialized) return;
    final duration = player.value.duration;
    if (duration <= Duration.zero) return;
    final end =
        duration > const Duration(milliseconds: 100)
            ? duration - const Duration(milliseconds: 100)
            : duration;
    final position =
        target < Duration.zero
            ? Duration.zero
            : target > end
            ? end
            : target;
    try {
      await player.seekTo(position);
      if (identical(player, _player)) _publish();
    } catch (error) {
      debugPrint('Voice seek failed: ${error.runtimeType}');
    }
  });
  bool loading(String key) =>
      _key == key &&
      (_preparing ||
          ((_player?.value.isPlaying ?? false) &&
              (_player?.value.isBuffering ?? false)));
  bool get blocksMessageTones =>
      _preparing || (_player?.value.isPlaying ?? false);

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object e) {
      debugPrint('Chat audio failed: ${e.runtimeType}');
    });
    return _queue;
  }

  Future<void> messageTone() {
    if (blocksMessageTones) return Future.value();
    return _enqueue(() async {
      if (blocksMessageTones) return;
      final tone = _tone ??= AudioPlayer();
      await tone.play(
        AssetSource('sounds/universfield-new-notification-07-210334.mp3'),
      );
    });
  }

  bool _iosQuiet = false;

  void _publish() {
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        _iosQuiet != blocksMessageTones) {
      _iosQuiet = blocksMessageTones;
      unawaited(
        FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: !_iosQuiet,
            )
            .catchError((Object e) {
              debugPrint('Foreground sound settings: ${e.runtimeType}');
            }),
      );
    }
    super.notifyListeners();
  }

  void _onUpdate() {
    final player = _player;
    if (player == null) return;
    // A decoder/platform error can also arrive after play() returned.
    if (player.value.hasError) {
      if (_playerKey != _key || _failedKey == _key) return;
      final key = _key;
      _failedKey = key;
      unawaited(
        _enqueue(() async {
          if (_player != player) return;
          await _release();
          _publish();
        }),
      );
      return;
    }
    if (_sequenceArmed && _mayAdvance?.call() != true) {
      _sequenceArmed = false;
    }
    if (_sequenceArmed &&
        player.value.isCompleted &&
        !identical(_completionHandledFor, player)) {
      _completionHandledFor = player;
      final finishedKey = _playerKey;
      final scope = _sequenceScope;
      if (finishedKey != null && scope != null) {
        unawaited(_advanceAfterCompletion(finishedKey, _request, scope));
      }
    }
    _publish();
  }

  Future<void> _release() async {
    final old = _player;
    _player = null;
    _playerKey = null;
    old?.removeListener(_onUpdate);
    final cleanup = _cleanupOnRelease;
    _cleanupOnRelease = null;
    _playerSource = null;
    try {
      await old?.dispose();
    } finally {
      await cleanup?.call();
    }
  }

  Future<void> toggle(
    String key,
    String source,
    double speed,
    MediaCacheRepository cache, {
    bool fromSequence = false,
  }) async {
    if (source.isEmpty) return;
    if (!fromSequence) {
      _sequenceArmed = _sequence.any((m) => m.playbackKey == key);
      _sequenceSpeed = speed;
    }
    if (_playerKey == key &&
        _key == key &&
        (_player?.value.isPlaying ?? false)) {
      await pauseActive();
      return;
    }
    final ticket = ++_request;
    _download?.cancel();
    final download = _download = CancelToken();

    _failedKey = null;
    _key = key;
    _preparing = true;
    _publish();
    await _enqueue(() async {
      if (ticket != _request) return;
      try {
        await _tone?.stop();
        if (_playerKey != key || _player?.value.isInitialized != true) {
          await _release();
          final selectedSource = _originalAudioSource(
            _uploaded[source] ?? source,
          );
          final uri = Uri.tryParse(selectedSource);
          final remote = uri?.scheme == 'https' || uri?.scheme == 'http';
          final path =
              remote && !kIsWeb
                  ? cache.resolveLocalPathSync(selectedSource) ??
                      await cache.resolveLocalPath(
                        selectedSource,
                        cancelToken: download,
                      )
                  : null;
          if (ticket != _request) return;
          final player =
              remote && path == null
                  ? VideoPlayerController.networkUrl(uri!)
                  : VideoPlayerController.file(
                    uri?.scheme == 'file'
                        ? File.fromUri(uri!)
                        : File(path ?? selectedSource),
                  );
          _player = player;
          _playerKey = key;
          _playerSource = selectedSource;
          await player.initialize().timeout(const Duration(seconds: 20));
          if (ticket != _request) {
            await _release();
            return;
          }
          if (durationCache.length >= 256) {
            durationCache.remove(durationCache.keys.first);
          }
          durationCache[key] = player.value.duration;
          player.addListener(_onUpdate);
        }
        final player = _player!;
        if (player.value.isCompleted) {
          await player.seekTo(Duration.zero);
        }
        await player.setPlaybackSpeed(speed);
        if (ticket == _request) {
          await player.play();
          if (ticket == _request && player.value.isPlaying) {
            for (final item in _sequence) {
              if (item.playbackKey == key) {
                _onVoiceStarted?.call(item.messageId);
                break;
              }
            }
          }
        }
      } catch (error) {
        if (ticket == _request) {
          _failedKey = key;
          _sequenceArmed = false;
        }
        await _release();
        debugPrint('Voice playback failed: ${error.runtimeType}');
      } finally {
        if (ticket == _request) {
          _preparing = false;
          _publish();
        }
      }
    });
  }

  Future<void> pauseActive() {
    cancelSequence();
    ++_request;
    _download?.cancel();
    _preparing = false;
    return _enqueue(() async {
      await _player?.pause();
      _publish();
    });
  }

  bool owns(String key) => key == _key;

  Future<void> clearCache() {
    cancelSequence();
    ++_request;
    _download?.cancel();
    _preparing = false;
    _key = null;
    _failedKey = null;
    durationCache.clear();
    _uploaded.clear();
    return _enqueue(() async {
      await _release();
      _publish();
    });
  }
}
