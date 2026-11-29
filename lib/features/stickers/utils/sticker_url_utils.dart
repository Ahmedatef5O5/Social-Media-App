import '../../../core/cache/utils/cloudinary_url_extensions.dart';

class StickerUrlUtils {
  StickerUrlUtils._();

  static bool isVideoDelivery(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return false;
    final path = uri.path.toLowerCase();
    return path.contains('/video/upload/') && path.endsWith('.mp4');
  }

  static String? staticPreviewUrl(
    String imageUrl, {
    required bool isAnimated,
    String? thumbnailUrl,
  }) {
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) return thumbnailUrl;
    if (isVideoDelivery(imageUrl)) {
      final uri = Uri.tryParse(imageUrl);
      if (uri == null || uri.pathSegments.any((s) => s.startsWith('s--'))) {
        return null; // Rewriting a signed delivery would invalidate it.
      }
      return imageUrl.cloudinaryVideoThumbnailUrl;
    }
    if (!isAnimated || !imageUrl.contains('/upload/')) return imageUrl;
    if (imageUrl.contains('pg_1')) return imageUrl;
    return imageUrl.replaceFirst('/upload/', '/upload/pg_1,');
  }
}
