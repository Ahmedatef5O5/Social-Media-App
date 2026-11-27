import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:social_media_app/core/cache/repository/media_cache_repository.dart';
import 'package:social_media_app/core/chat_shared/controllers/voice_playback_controller.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Cache extends Mock implements MediaCacheRepository {}

class _Platform extends VideoPlayerPlatform {
  final sources = <DataSource>[];
  final events = <int, StreamController<VideoEvent>>{};
  final seeks = <Duration>[];
  int pauseCalls = 0;
  @override
  Future<void> init() async {}
  @override
  Future<int> create(DataSource source) async {
    sources.add(source);
    final id = sources.length;
    events[id] =
        StreamController<VideoEvent>()..add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 5),
          ),
        );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async {
    await events.remove(playerId)?.close();
  }

  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {
    pauseCalls++;
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'upload acknowledgement keeps the local player and protects the recording from cleanup',
    () async {
      final voice = VoicePlaybackController.instance;
      final original = VideoPlayerPlatform.instance;
      final platform = _Platform();
      VideoPlayerPlatform.instance = platform;
      addTearDown(() async {
        await voice.clearCache();
        VideoPlayerPlatform.instance = original;
      });
      final cache = _Cache();
      const local = '/tmp/recording.wav';
      const remote = 'https://example.test/recording.m4a';
      final starting = voice.toggle('message', local, 1, cache);
      expect(voice.blocksMessageTones, isTrue);
      await voice.messageTone();
      await starting;
      expect(voice.controllerFor('message')!.value.isPlaying, isTrue);
      var cleaned = false;
      await voice.finishUpload(local, remote, () async {
        cleaned = true;
      });
      expect(cleaned, isFalse);
      await voice.toggle('message', remote, 1, cache);
      expect(voice.blocksMessageTones, isFalse);
      await voice.toggle('message', remote, 1, cache);
      expect(platform.sources, hasLength(1));
      when(
        () => cache.resolveLocalPathSync(remote),
      ).thenReturn('/tmp/cached.m4a');
      await voice.toggle('another', remote, 1, cache);
      expect(cleaned, isTrue);
      expect(platform.sources.last.sourceType, DataSourceType.file);
      expect(platform.sources.last.uri, contains('cached.m4a'));
    },
  );
  test(
    'a failed open releases sound priority and the next tap can retry',
    () async {
      final voice = VoicePlaybackController.instance;
      final original = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = _Platform();
      addTearDown(() async {
        await voice.clearCache();
        VideoPlayerPlatform.instance = original;
      });
      final cache = _Cache();
      const url = 'https://example.test/voice.m4a';
      when(
        () => cache.resolveLocalPathSync(url),
      ).thenThrow(StateError('unavailable'));
      await voice.toggle('message', url, 1, cache);
      expect(voice.failed('message'), isTrue);
      expect(voice.blocksMessageTones, isFalse);
      expect(voice.controllerFor('message'), isNull);
      when(() => cache.resolveLocalPathSync(url)).thenReturn('/tmp/voice.m4a');
      await voice.toggle('message', url, 1, cache);
      expect(voice.controllerFor('message')!.value.isPlaying, isTrue);
      expect(voice.failed('message'), isFalse);
    },
  );
  test(
    'received voice seek keeps the requested position when playback resumes',
    () async {
      final voice = VoicePlaybackController.instance;
      final original = VideoPlayerPlatform.instance;
      final platform = _Platform();
      VideoPlayerPlatform.instance = platform;
      addTearDown(() async {
        await voice.clearCache();
        VideoPlayerPlatform.instance = original;
      });
      const url = 'https://example.test/received.m4a';
      final cache = _Cache();
      when(
        () => cache.resolveLocalPathSync(url),
      ).thenReturn('/tmp/received.m4a');
      await voice.toggle('received', url, 1, cache);
      await voice.seek('received', const Duration(seconds: 3));
      expect(platform.seeks.last, const Duration(seconds: 3));
      await voice.pauseActive();
      await voice.toggle('received', url, 1, cache);
      expect(platform.seeks.last, const Duration(seconds: 3));
      expect(
        voice.controllerFor('received')!.value.position,
        const Duration(seconds: 3),
      );
    },
  );
  test('legacy transformed voice downloads and plays original audio', () async {
    final voice = VoicePlaybackController.instance;
    final originalPlatform = VideoPlayerPlatform.instance;
    final platform = _Platform();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() async {
      await voice.clearCache();
      VideoPlayerPlatform.instance = originalPlatform;
    });
    const oldUrl =
        'https://res.cloudinary.com/demo/video/upload/'
        'c_limit,w_1280,h_1280,q_auto,f_auto/v123/chat/voice.m4a';
    const originalUrl =
        'https://res.cloudinary.com/demo/video/upload/v123/chat/voice.m4a';
    final cache = _Cache();
    when(
      () => cache.resolveLocalPathSync(originalUrl),
    ).thenReturn('/tmp/original-voice.m4a');

    await voice.toggle('received', oldUrl, 1, cache);
    await voice.seek('received', const Duration(seconds: 3));

    verify(() => cache.resolveLocalPathSync(originalUrl)).called(1);
    verifyNever(() => cache.resolveLocalPathSync(oldUrl));
    expect(platform.sources.single.sourceType, DataSourceType.file);
    expect(platform.sources.single.uri, contains('original-voice.m4a'));
    expect(platform.seeks.single, const Duration(seconds: 3));
  });
  test('a new message tone leaves active voice playback running', () async {
    final voice = VoicePlaybackController.instance;
    final original = VideoPlayerPlatform.instance;
    final platform = _Platform();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() async {
      await voice.clearCache();
      VideoPlayerPlatform.instance = original;
    });
    await voice.toggle('active-voice', '/tmp/active-voice.wav', 1, _Cache());
    expect(voice.blocksMessageTones, isTrue);
    final pauseCallsBeforeMessage = platform.pauseCalls;
    await voice.messageTone();
    expect(platform.pauseCalls, pauseCallsBeforeMessage);
    expect(voice.controllerFor('active-voice')!.value.isPlaying, isTrue);
  });
}
