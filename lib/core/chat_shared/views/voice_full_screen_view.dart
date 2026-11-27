import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gap/gap.dart';
import 'package:video_player/video_player.dart';
import '../../../features/single_chats/helpers/glass_icon_btn.dart';
import '../../audio/helpers/animated_mic_badge.dart';
import '../../cache/repository/media_cache_repository.dart';
import '../../helpers/formatted_date.dart';
import '../../supabase/supabase_provider.dart';
import '../../themes/app_colors.dart';
import '../../widgets/cached_cloudinary_image.dart';
import '../../widgets/custom_loading_indicator.dart';
import '../../widgets/waveform_progress_bar.dart';
import '../controllers/voice_playback_controller.dart';
import '../models/shared_media_item.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';

class VoiceFullScreenView extends StatefulWidget {
  final SharedMediaItem item;
  final bool isActive;
  final String? currentUserAvatar;

  const VoiceFullScreenView({
    super.key,
    required this.item,
    this.isActive = true,
    this.currentUserAvatar,
  });

  @override
  State<VoiceFullScreenView> createState() => _VoiceFullScreenViewState();
}

class _VoiceFullScreenViewState extends State<VoiceFullScreenView> {
  final VoicePlaybackController _voice = VoicePlaybackController.instance;

  String get _voiceUrl => widget.item.voiceUrl ?? '';
  VideoPlayerController? get _controller => _voice.controllerFor(_voiceUrl);

  bool get _isPlaying => _controller?.value.isPlaying ?? false;
  bool get _isInitialized => _controller?.value.isInitialized ?? false;
  bool get _isLoading => _voice.loading(_voiceUrl);

  static const _speeds = [1.0, 1.25, 1.5, 1.75, 2.0];
  int _speedIndex = 0;
  double get _currentSpeed => _speeds[_speedIndex];

  @override
  void initState() {
    super.initState();
    _voice.addListener(_onUpdate);
  }

  void _onUpdate() => setState(() {});

  @override
  void didUpdateWidget(covariant VoiceFullScreenView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive && _voice.owns(_voiceUrl)) {
      unawaited(_voice.pauseActive());
    } else if (!oldWidget.isActive &&
        widget.isActive &&
        _isInitialized &&
        !_isPlaying) {
      unawaited(_togglePlayback());
    }
  }

  Future<void> _cycleSpeed() async {
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    if (_isInitialized) await _controller!.setPlaybackSpeed(_currentSpeed);
  }

  Future<void> _togglePlayback() => _voice.toggle(
    _voiceUrl,
    _voiceUrl,
    _currentSpeed,
    context.read<MediaCacheRepository>(),
  );

  Duration? get _effectiveDuration {
    final ctrl = _controller;
    if (ctrl != null &&
        ctrl.value.isInitialized &&
        ctrl.value.duration >= const Duration(seconds: 1)) {
      return ctrl.value.duration;
    }
    if (widget.item.durationSeconds != null &&
        widget.item.durationSeconds! > 0) {
      return Duration(seconds: widget.item.durationSeconds!);
    }
    final cached = _voice.durationCache[_voiceUrl];
    if (cached != null && cached >= const Duration(seconds: 1)) {
      return cached;
    }
    return null;
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _voice.removeListener(_onUpdate);

    if (_voice.owns(_voiceUrl)) {
      _voice.pauseActive();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isMe = item.senderId == SupabaseProvider.id;
    final position = _controller?.value.position ?? Duration.zero;
    final duration = _effectiveDuration ?? Duration.zero;

    final avatarUrl =
        isMe
            ? (widget.currentUserAvatar ?? item.senderAvatar)
            : item.senderAvatar;
    final hasAvatar = (avatarUrl ?? '').isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child:
                hasAvatar
                    ? CachedCloudinaryImage(
                      secureUrl: avatarUrl!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      errorWidget: (_, __) => const _AvatarFallbackBackground(),
                    )
                    : const _AvatarFallbackBackground(),
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.35),
                  Colors.black.withValues(alpha: 0.65),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 2),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 170,
                      height: 170,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24, width: 2),
                      ),
                      child:
                          hasAvatar
                              ? CachedCloudinaryImage(
                                secureUrl: avatarUrl!,
                                fit: BoxFit.cover,
                              )
                              : _AvatarFallbackCircle(name: item.senderName),
                    ),
                    Positioned(
                      bottom: 3,
                      right: 3,
                      child: AnimatedMicBadge(isPlaying: _isPlaying),
                    ),
                  ],
                ),
                const Gap(20),
                Text(
                  isMe ? context.l10n.you : item.senderName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Gap(6),
                Text(
                  FormattedDate.getFormattedDate(item.createdAt.toString()),
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const Spacer(flex: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _isLoading
                              ? const SizedBox(
                                width: 42,
                                height: 42,
                                child: CustomLoadingIndicator(
                                  color: Colors.white,
                                ),
                              )
                              : GlassIconButton(
                                icon:
                                    _isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                size: 42,
                                iconSize: 24,
                                onTap: _togglePlayback,
                              ),
                          const Gap(12),
                          Expanded(
                            child: SizedBox(
                              height: 40,
                              child: WaveformProgressBar(
                                seed: _voiceUrl,
                                position: position,
                                duration: duration,
                                activeColor: Colors.white,
                                inactiveColor: Colors.white.withValues(
                                  alpha: 0.28,
                                ),
                                height: 40,
                                barWidth: 3.6,
                                gap: 2.6,
                                onSeek:
                                    _isInitialized && _controller != null
                                        ? (target) =>
                                            _voice.seek(_voiceUrl, target)
                                        : null,
                              ),
                            ),
                          ),
                          const Gap(12),
                          GestureDetector(
                            onTap: _cycleSpeed,
                            child: Container(
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${_currentSpeed == _currentSpeed.truncateToDouble() ? _currentSpeed.toInt() : _currentSpeed}x',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Gap(10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 54),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _fmt(position),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              duration > Duration.zero
                                  ? _fmt(duration)
                                  : '--:--',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Gap(40),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarFallbackBackground extends StatelessWidget {
  const _AvatarFallbackBackground();
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryColor.withValues(alpha: 0.9), Colors.black],
        ),
      ),
    );
  }
}

class _AvatarFallbackCircle extends StatelessWidget {
  final String name;
  const _AvatarFallbackCircle({required this.name});
  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.primaryColor.withValues(alpha: 0.3),
      alignment: Alignment.center,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 56,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
