import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../core/widgets/cached_cloudinary_image.dart';
import '../../../core/cache/repository/media_cache_repository.dart';
import '../../../core/chat_shared/controllers/voice_playback_controller.dart';
import '../../posts/helpers/global_video_pause_gate.dart';

/// A controller belongs to one rendered message, never to a sticker URL.
class VideoSticker extends StatefulWidget {
  const VideoSticker({
    super.key,
    required this.url,
    this.thumbnailUrl,
    this.hasAudio,
  });

  final String url;
  final String? thumbnailUrl;
  final bool? hasAudio;

  @override
  State<VideoSticker> createState() => _VideoStickerState();
}

class _VideoStickerState extends State<VideoSticker>
    with WidgetsBindingObserver {
  static _VideoStickerState? _audibleInstance;

  VideoPlayerController? _controller;
  int _generation = 0;
  int _completedLoops = 0;
  bool _completionLatched = false;
  bool _visible = false;
  bool _routeActive = true;
  bool _appActive = true;
  bool _playing = false;
  bool _muted = true;
  bool _ready = false;
  bool _failed = false;
  bool _pausedByGate = false;
  Future<void> _volumeTail = Future<void>.value();

  bool get _mayPlay =>
      mounted &&
      _visible &&
      _routeActive &&
      _appActive &&
      !GlobalVideoPauseGate.instance.isPaused.value;

  void _onGateChanged() {
    if (GlobalVideoPauseGate.instance.isPaused.value) {
      _pausedByGate = true;
      unawaited(_stopAndMute(reset: true));
    } else if (_pausedByGate && _mayPlay && _ready) {
      _pausedByGate = false;
      unawaited(_restart());
    }
  }

  void _onVoiceChanged() {
    if (VoicePlaybackController.instance.blocksMessageTones && !_muted) {
      unawaited(_muteOnly());
    }
  }

  Future<void> _writeVolume(VideoPlayerController controller, double volume) {
    _volumeTail = _volumeTail.catchError((_) {}).then((_) async {
      if (controller.value.isInitialized) await controller.setVolume(volume);
    });
    return _volumeTail;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GlobalVideoPauseGate.instance.isPaused.addListener(_onGateChanged);
    VoicePlaybackController.instance.addListener(_onVoiceChanged);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active =
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (_routeActive != active) {
      _routeActive = active;
      if (!active) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_stopAndMute(reset: true));
        });
      } else if (_visible && _ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_restart());
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (!_appActive) {
      unawaited(_stopAndMute(reset: true));
    } else if (_mayPlay && _ready) {
      unawaited(_restart());
    }
  }

  @override
  void didUpdateWidget(covariant VideoSticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _generation++;
      final old = _controller;
      _controller = null;
      if (_audibleInstance == this) _audibleInstance = null;
      unawaited(old?.dispose() ?? Future<void>.value());
      _ready = false;
      _failed = false;
      _playing = false;
      _muted = true;
      _completedLoops = 0;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    String? cachedPath;
    try {
      cachedPath = context.read<MediaCacheRepository>().resolveLocalPathSync(
        widget.url,
      );
    } catch (_) {
      // The bubble also works outside a cache provider (for example info views).
    }
    final controller =
        cachedPath != null
            ? VideoPlayerController.file(File(cachedPath))
            : VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    try {
      // The first play is always after the platform has applied volume zero.
      await controller.initialize();
      if (!_valid(generation, controller)) return;
      await controller.setLooping(false);
      if (!_valid(generation, controller)) return;
      await _writeVolume(controller, 0);
      if (!_valid(generation, controller)) return;
      controller.addListener(_onPlayerChanged);
      setState(() => _ready = true);
      if (_mayPlay) await _restart();
    } catch (_) {
      if (_valid(generation, controller)) {
        setState(() => _failed = true);
      }
    }
  }

  bool _valid(int generation, VideoPlayerController controller) =>
      mounted &&
      generation == _generation &&
      identical(_controller, controller);

  void _onPlayerChanged() {
    final controller = _controller;
    if (controller == null || !_ready) return;
    final completed = controller.value.isCompleted;
    if (!completed) {
      _completionLatched = false;
      return;
    }
    if (_completionLatched || !_playing) return;
    _completionLatched = true;
    unawaited(_finishLoop());
  }

  Future<void> _finishLoop() async {
    final controller = _controller;
    if (controller == null) return;
    final generation = _generation;
    _completedLoops++;
    if (_completedLoops >= 3 || !_mayPlay) {
      _playing = false;
      if (_audibleInstance == this) _audibleInstance = null;
      await _writeVolume(controller, 0);
      if (!_valid(generation, controller)) return;
      await controller.pause();
      if (mounted) setState(() => _muted = true);
      return;
    }
    await controller.seekTo(Duration.zero);
    if (!_valid(generation, controller) || !_mayPlay || !_playing) return;
    _completionLatched = false;
    await controller.play();
  }

  Future<void> _restart() async {
    final controller = _controller;
    if (controller == null || !_ready || !_mayPlay) return;
    final generation = ++_generation;
    _completedLoops = 0;
    _completionLatched = false;
    _playing = false;
    if (_audibleInstance == this) _audibleInstance = null;
    await _writeVolume(controller, 0);
    if (!_valid(generation, controller) || !_mayPlay) return;
    await controller.pause();
    if (!_valid(generation, controller) || !_mayPlay) return;
    await controller.seekTo(Duration.zero);
    if (!_valid(generation, controller) || !_mayPlay) return;
    setState(() {
      _muted = true;
      _playing = true;
    });
    await controller.play();
  }

  Future<void> _stopAndMute({required bool reset}) async {
    final controller = _controller;
    // Do not invalidate an in-flight initialize: it must still finish muted.
    if (_ready) _generation++;
    final generation = _generation;
    if (_audibleInstance == this) _audibleInstance = null;
    _playing = false;
    _muted = true;
    if (reset) _completedLoops = 0;
    if (mounted) setState(() {});
    if (controller == null || !controller.value.isInitialized) return;
    await _writeVolume(controller, 0);
    if (!_valid(generation, controller)) return;
    await controller.pause();
  }

  Future<void> _toggleSound() async {
    final controller = _controller;
    if (controller == null || !_ready || !_playing || !_mayPlay) return;
    final generation = _generation;
    if (VoicePlaybackController.instance.blocksMessageTones) return;
    final unmute = _muted;
    // Update the desired state before an await, so rapid taps alternate.
    setState(() => _muted = !unmute);
    if (unmute) {
      final previous = _audibleInstance;
      if (previous != null && previous != this) {
        await previous._muteOnly();
      }
      if (!_valid(generation, controller) || !_mayPlay || !_playing) return;
      _audibleInstance = this;
    } else if (_audibleInstance == this) {
      _audibleInstance = null;
    }
    await _writeVolume(controller, unmute ? 1 : 0);
    if (!_valid(generation, controller) || !_mayPlay || !_playing) {
      if (unmute) await _writeVolume(controller, 0);
      return;
    }
  }

  Future<void> _muteOnly() async {
    final controller = _controller;
    if (_audibleInstance == this) _audibleInstance = null;
    _muted = true;
    if (mounted) setState(() {});
    if (controller != null && controller.value.isInitialized) {
      await _writeVolume(controller, 0);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GlobalVideoPauseGate.instance.isPaused.removeListener(_onGateChanged);
    VoicePlaybackController.instance.removeListener(_onVoiceChanged);
    _generation++;
    if (_audibleInstance == this) _audibleInstance = null;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onPlayerChanged);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: ValueKey(
        'video-sticker-visibility-${widget.key ?? identityHashCode(this)}',
      ),
      onVisibilityChanged: (info) {
        final visible = info.visibleFraction > 0.5;
        if (_visible == visible) return;
        _visible = visible;
        if (visible && _mayPlay && _ready) {
          unawaited(_restart());
        } else if (!visible) {
          unawaited(_stopAndMute(reset: true));
        }
      },
      child: GestureDetector(
        onTap: () {
          if (!_ready || !_mayPlay) return;
          if (_playing) {
            unawaited(_stopAndMute(reset: false));
          } else {
            unawaited(_restart());
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.thumbnailUrl != null)
              CachedCloudinaryImage(
                secureUrl: widget.thumbnailUrl!,
                fit: BoxFit.contain,
              )
            else
              const ColoredBox(
                color: Color(0xFFE9EDF1),
                child: Icon(Icons.videocam_outlined),
              ),
            if (_ready && _controller != null)
              FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: _controller!.value.size.width,
                  height: _controller!.value.size.height,
                  child: VideoPlayer(_controller!),
                ),
              ),
            if (!_ready && !_failed)
              const Center(child: CircularProgressIndicator()),
            if (_failed)
              Center(
                child: IconButton(
                  tooltip: 'Retry video sticker',
                  onPressed: () {
                    if (!_failed) return;
                    _failed = false;
                    unawaited(_controller?.dispose() ?? Future<void>.value());
                    unawaited(_load());
                  },
                  icon: const Icon(Icons.refresh),
                ),
              ),
            if (_ready && !_playing)
              const Center(child: Icon(Icons.play_circle, size: 36)),
            if (_ready && widget.hasAudio != false)
              Positioned(
                right: 2,
                bottom: 2,
                child: IconButton(
                  tooltip: _muted ? 'Unmute sticker' : 'Mute sticker',
                  onPressed: _playing ? () => unawaited(_toggleSound()) : null,
                  icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
