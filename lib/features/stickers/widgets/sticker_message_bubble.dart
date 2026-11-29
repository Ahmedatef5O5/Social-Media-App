import 'package:flutter/material.dart';
import '../utils/animated_loop_cloudinary_sticker.dart';
import '../utils/sticker_url_utils.dart';
import 'video_sticker.dart';

class StickerMessageBubble extends StatelessWidget {
  final String url;
  final String instanceId;
  final String? thumbnailUrl;
  final bool? hasAudio;

  const StickerMessageBubble({
    super.key,
    required this.url,
    required this.instanceId,
    this.thumbnailUrl,
    this.hasAudio,
  });

  @override
  Widget build(BuildContext context) {
    if (StickerUrlUtils.isVideoDelivery(url)) {
      return VideoSticker(
        key: ValueKey('sticker-video-$instanceId'),
        url: url,
        thumbnailUrl:
            thumbnailUrl ??
            StickerUrlUtils.staticPreviewUrl(url, isAnimated: false),
        hasAudio: hasAudio,
      );
    }

    return AnimatedLoopCloudinarySticker(secureUrl: url, maxLoops: 3);
  }
}
