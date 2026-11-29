import 'package:social_media_app/core/utilities/supabase_constants.dart';

class StickerModel {
  final String id;
  final String packId;
  final String imageUrl;
  final int sizeBytes;
  final int sortOrder;
  final bool isAnimated;
  final String? format;
  final String mediaType;
  final int? durationMs;
  final String? thumbnailUrl;
  final bool? hasAudio;

  const StickerModel({
    required this.id,
    required this.packId,
    required this.imageUrl,
    this.sizeBytes = 0,
    required this.sortOrder,
    this.isAnimated = false,
    this.format,
    this.mediaType = 'image',
    this.durationMs,
    this.thumbnailUrl,
    this.hasAudio,
  });

  factory StickerModel.fromMap(Map<String, dynamic> map) => StickerModel(
    id: map[StickerColumns.id] as String,
    packId: map[StickerColumns.packId] as String,
    imageUrl: map[StickerColumns.imageUrl] as String,
    sizeBytes: (map[StickerColumns.sizeBytes] as num?)?.toInt() ?? 0,
    sortOrder: (map[StickerColumns.sortOrder] as num?)?.toInt() ?? 0,
    isAnimated: map[StickerColumns.isAnimated] as bool? ?? false,
    format: map[StickerColumns.format] as String?,
    mediaType: map[StickerColumns.mediaType] as String? ?? 'image',
    durationMs: (map[StickerColumns.durationMs] as num?)?.toInt(),
    thumbnailUrl: map[StickerColumns.thumbnailUrl] as String?,
    hasAudio: map[StickerColumns.hasAudio] as bool?,
  );
}
