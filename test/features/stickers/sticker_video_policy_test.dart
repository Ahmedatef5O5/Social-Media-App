import 'package:flutter_test/flutter_test.dart';
import 'package:social_media_app/core/services/cloudinary_storage_services.dart';
import 'package:social_media_app/features/stickers/models/sticker_media_draft.dart';
import 'package:social_media_app/features/stickers/utils/sticker_url_utils.dart';

void main() {
  test('45-second boundary is exact even below one millisecond', () {
    expect(StickerMediaDraft.allowsDuration(Duration.zero), isFalse);
    expect(
      StickerMediaDraft.allowsDuration(const Duration(microseconds: 44999999)),
      isTrue,
    );
    expect(
      StickerMediaDraft.allowsDuration(const Duration(microseconds: 45000000)),
      isTrue,
    );
    expect(
      StickerMediaDraft.allowsDuration(const Duration(microseconds: 45000001)),
      isFalse,
    );
  });

  test('only explicit MP4 sticker delivery is video', () {
    expect(
      StickerUrlUtils.isVideoDelivery(
        'https://res.cloudinary.com/demo/video/upload/v1/sticker.mp4?x=1',
      ),
      isTrue,
    );
    expect(
      StickerUrlUtils.isVideoDelivery(
        'https://res.cloudinary.com/demo/video/upload/fl_awebp,fl_animated/v1/old.webp',
      ),
      isFalse,
    );
    expect(
      StickerUrlUtils.isVideoDelivery(
        'https://res.cloudinary.com/demo/image/upload/v1/sticker.mp4',
      ),
      isFalse,
    );
  });

  test('video delivery keeps MP4 and derives a still poster', () {
    final url = CloudinaryStorageServices.instance.buildStickerVideoUrl(
      'https://res.cloudinary.com/demo/video/upload/v1/sticker.mov',
    );
    expect(url, contains('vc_h264:baseline,ac_aac,f_mp4'));
    expect(url, endsWith('/v1/sticker.mp4'));
    final poster = StickerUrlUtils.staticPreviewUrl(url, isAnimated: false);
    expect(poster, contains('so_0,f_jpg,q_auto'));
    expect(poster, endsWith('/v1/sticker.jpg'));
  });
}
