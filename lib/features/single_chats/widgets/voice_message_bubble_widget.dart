import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/chat_shared/controllers/voice_listen_store.dart';
import '../../../core/localization/l10n_extension.dart';
import '../../../core/cache/repository/media_cache_repository.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:social_media_app/core/widgets/custom_loading_indicator.dart';
import 'package:video_player/video_player.dart';
import '../../../core/chat_shared/controllers/voice_playback_controller.dart';
import '../../../core/helpers/formatted_date.dart';
import '../../../core/themes/app_colors.dart';
import '../../../core/widgets/waveform_progress_bar.dart';

class VoiceMessageBubbleWidget extends StatefulWidget {
  final String voiceUrl;
  final String? playbackKey;
  final String? messageId;
  final bool isMe;
  final DateTime timestamp;
  final bool? isRead;
  final bool isUploading;
  final int? initialDurationSeconds;
  const VoiceMessageBubbleWidget({
    super.key,
    required this.voiceUrl,
    this.playbackKey,
    this.messageId,
    required this.isMe,
    required this.timestamp,
    this.isRead,
    required this.isUploading,
    this.initialDurationSeconds,
  });

  static Future<void> clearCache() =>
      VoicePlaybackController.instance.clearCache();

  @override
  State<VoiceMessageBubbleWidget> createState() =>
      _VoiceMessageBubbleWidgetState();
}

class _VoiceMessageBubbleWidgetState extends State<VoiceMessageBubbleWidget> {
  final VoicePlaybackController _voice = VoicePlaybackController.instance;

  String get _key => widget.playbackKey ?? widget.voiceUrl;
  VideoPlayerController? get _controller => _voice.controllerFor(_key);
  bool get _isPlaying => _controller?.value.isPlaying ?? false;
  bool get _isInitialized => _controller?.value.isInitialized ?? false;
  bool _wasRelevant = false;
  static const _speeds = [1.0, 1.25, 1.5, 1.75, 2.0];
  int _speedIndex = 0;
  double get _currentSpeed => _speeds[_speedIndex];

  @override
  void initState() {
    super.initState();
    _voice.addListener(_onUpdate);
  }

  void _onUpdate() {
    final relevant = _voice.owns(_key) || _controller != null;
    if (relevant || _wasRelevant) setState(() {});
    if (relevant && _isPlaying && !widget.isMe && widget.messageId != null) {
      unawaited(VoiceListenStore.instance.markHeard(widget.messageId!));
    }
    _wasRelevant = relevant;
  }

  Future<void> _initAndPlay() => _voice.toggle(
    _key,
    widget.voiceUrl,
    _currentSpeed,
    context.read<MediaCacheRepository>(),
  );

  Future<void> _cycleSpeed() async {
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    if (_isInitialized) await _controller!.setPlaybackSpeed(_currentSpeed);
  }

  @override
  void dispose() {
    _voice.removeListener(_onUpdate);
    super.dispose();
  }

  Duration? get _effectiveDuration {
    final ctrl = _controller;
    if (ctrl != null &&
        ctrl.value.isInitialized &&
        ctrl.value.duration >= const Duration(seconds: 1)) {
      return ctrl.value.duration;
    }

    if (widget.initialDurationSeconds != null &&
        widget.initialDurationSeconds! > 0) {
      return Duration(seconds: widget.initialDurationSeconds!);
    }

    final cached = _voice.durationCache[_key];
    if (cached != null && cached >= const Duration(seconds: 1)) {
      return cached;
    }

    return null;
  }

  String get _durationText {
    final total = _effectiveDuration;
    if (total == null) return '--:--';

    final ctrl = _controller;
    if (_isPlaying && ctrl != null && ctrl.value.isInitialized) {
      final remaining = total - ctrl.value.position;
      return _fmt(remaining.isNegative ? Duration.zero : remaining);
    }
    return _fmt(total);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final activeColor =
        widget.isMe ? AppColors.white : Theme.of(context).primaryColor;
    final showLoadingIcon = _voice.loading(_key) || widget.voiceUrl.isEmpty;
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: VoiceListenStore.instance,
      builder: (context, _) {
        final unheard =
            widget.messageId != null &&
            VoiceListenStore.instance.isUnheard(
              messageId: widget.messageId!,
              createdAt: widget.timestamp,
              isMe: widget.isMe,
            );

        return Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 40,
                    ),
                    iconSize: 36,
                    tooltip: _voice.failed(_key) ? context.l10n.retry : null,
                    onPressed: showLoadingIcon ? null : _initAndPlay,
                    icon:
                        showLoadingIcon
                            ? SizedBox(
                              width: 24,
                              height: 24,
                              child: CustomLoadingIndicator(color: activeColor),
                            )
                            : Icon(
                              _voice.failed(_key)
                                  ? Icons.refresh
                                  : _isPlaying
                                  ? Icons.pause_circle
                                  : Icons.play_circle,
                              color: activeColor,
                            ),
                  ),
                  if (widget.isUploading)
                    const SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Row(
                      children: [
                        if (unheard) ...[
                          const SizedBox(
                            width: 6,
                            height: 6,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0xFF22C55E),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: WaveformProgressBar(
                            seed: widget.voiceUrl,
                            position:
                                _controller?.value.position ?? Duration.zero,
                            duration: _effectiveDuration ?? Duration.zero,
                            activeColor: activeColor,
                            inactiveColor: activeColor.withValues(alpha: 0.25),
                            onSeek:
                                _isInitialized && _controller != null
                                    ? (target) => _voice.seek(_key, target)
                                    : null,
                          ),
                        ),
                        const Gap(8),
                        GestureDetector(
                          onTap: _cycleSpeed,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: activeColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${_currentSpeed == _currentSpeed.truncateToDouble() ? _currentSpeed.toInt() : _currentSpeed}x',
                              style: TextStyle(
                                color: activeColor,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Gap(2),
              Row(
                children: [
                  Text(
                    _durationText,
                    style: theme.textTheme.titleMedium!.copyWith(
                      color:
                          widget.isMe
                              ? AppColors.white70
                              : theme.colorScheme.onSurface,
                      fontSize: 9,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    FormattedDate.getMessageTime(widget.timestamp),
                    style: theme.textTheme.titleMedium!.copyWith(
                      color:
                          widget.isMe
                              ? AppColors.white70
                              : theme.colorScheme.onSurface,
                      fontSize: 9,
                    ),
                  ),
                  if (widget.isMe) ...[
                    const Gap(2),
                    Icon(
                      (widget.isRead ?? false) ? Icons.done_all : Icons.done,
                      size: 12,
                      color:
                          (widget.isRead ?? false)
                              ? Colors.blue[200]
                              : AppColors.white70,
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
