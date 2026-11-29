import 'package:flutter/material.dart';
import 'package:social_media_app/core/widgets/cached_cloudinary_image.dart';
import 'package:social_media_app/core/widgets/custom_loading_indicator.dart';
import '../models/sticker_model.dart';
import '../utils/sticker_url_utils.dart';

class StickerThumbnail extends StatelessWidget {
  final StickerModel sticker;
  final BoxFit fit;

  const StickerThumbnail({
    super.key,
    required this.sticker,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    final previewUrl = StickerUrlUtils.staticPreviewUrl(
      sticker.imageUrl,
      isAnimated: sticker.isAnimated,
      thumbnailUrl: sticker.thumbnailUrl,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (previewUrl == null)
          const ColoredBox(
            color: Color(0xFFE9EDF1),
            child: Icon(Icons.videocam_outlined),
          )
        else
          CachedCloudinaryImage(
            secureUrl: previewUrl,
            fit: fit,
            placeholder: (context) => const CustomLoadingIndicator(),
          ),
        if (sticker.mediaType == 'video')
          const Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.play_circle, color: Colors.white),
            ),
          ),
      ],
    );
  }
}
