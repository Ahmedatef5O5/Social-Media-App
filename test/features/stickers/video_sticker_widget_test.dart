import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:social_media_app/features/stickers/widgets/video_sticker.dart';

class _FakeVideoPlatform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>();
  final calls = <String>[];

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    scheduleMicrotask(
      () => events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          size: const Size(100, 100),
          duration: const Duration(seconds: 1),
        ),
      ),
    );
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;

  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('loop:$looping');

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume:$volume');

  @override
  Future<void> play(int playerId) async => calls.add('play');

  @override
  Future<void> pause(int playerId) async => calls.add('pause');

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      calls.add('seek:${position.inMilliseconds}');

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildView(int playerId) => const ColoredBox(color: Colors.blue);
}

void main() {
  late VideoPlayerPlatform previous;
  late _FakeVideoPlatform fake;

  setUp(() {
    previous = VideoPlayerPlatform.instance;
    fake = _FakeVideoPlatform();
    VideoPlayerPlatform.instance = fake;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() async {
    VideoPlayerPlatform.instance = previous;
    await fake.events.close();
  });

  testWidgets('starts muted and stops after three complete cycles', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 150,
            height: 150,
            child: VideoSticker(url: 'https://example.com/video/upload/a.mp4'),
          ),
        ),
      ),
    );
    VisibilityDetectorController.instance.notifyNow();
    await tester.pump();
    await tester.pump();
    expect(
      fake.calls.indexOf('volume:0.0'),
      lessThan(fake.calls.indexOf('play')),
    );

    for (var i = 0; i < 3; i++) {
      fake.events.add(VideoEvent(eventType: VideoEventType.completed));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(fake.calls.where((c) => c == 'play').length, 3);
    expect(fake.calls, contains('pause'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    expect(fake.calls, contains('dispose'));
  });
}
