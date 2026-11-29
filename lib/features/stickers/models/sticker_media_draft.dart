import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart' as vt;

class StickerMediaDraft {
  StickerMediaDraft({
    required this.id,
    required this.file,
    required this.sizeBytes,
    required this.isVideo,
    this.durationMs,
    this.posterPath,
  });

  static const maxVideoDurationMs = 45000;
  static const maxVideoDuration = Duration(seconds: 45);
  static int _nextId = 0;

  static bool allowsDuration(Duration duration) =>
      duration > Duration.zero && duration <= maxVideoDuration;

  final String id;
  final XFile file;
  final int sizeBytes;
  final bool isVideo;
  final int? durationMs;
  final String? posterPath;

  static Future<StickerMediaDraft> inspect(
    XFile file, {
    required bool video,
  }) async {
    final size = await file.length();
    if (size <= 0) throw const FormatException('Empty sticker file');
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';
    if (!video) {
      return StickerMediaDraft(
        id: id,
        file: file,
        sizeBytes: size,
        isVideo: false,
      );
    }

    final extension = file.path.split('.').last.toLowerCase();
    if (extension != 'mp4' && extension != 'mov') {
      throw const FormatException(
        'Only MP4 and MOV video stickers are supported',
      );
    }
    final controller = VideoPlayerController.file(File(file.path));
    int durationMs;
    try {
      await controller.initialize();
      final value = controller.value;
      durationMs = value.duration.inMilliseconds;
      if (!allowsDuration(value.duration) ||
          value.size.width <= 0 ||
          value.size.height <= 0) {
        throw const FormatException(
          'Video sticker must be 1–45 seconds with a video track',
        );
      }
    } finally {
      await controller.dispose();
    }
    final dir = await getTemporaryDirectory();
    final poster = await vt.VideoThumbnail.thumbnailFile(
      video: file.path,
      thumbnailPath: dir.path,
      imageFormat: vt.ImageFormat.JPEG,
      maxWidth: 320,
      quality: 70,
    );
    if (poster == null || !await File(poster).exists()) {
      throw const FormatException('Could not create video sticker preview');
    }
    return StickerMediaDraft(
      id: id,
      file: file,
      sizeBytes: size,
      isVideo: true,
      durationMs: durationMs,
      posterPath: poster,
    );
  }
}
