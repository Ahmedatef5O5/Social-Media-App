import 'package:social_media_app/features/social_graph/models/friend_list_item_model.dart';
import '../../models/sticker_media_draft.dart';
import '../../models/sticker_pack_model.dart';
import '../../models/sticker_pack_privacy.dart';

abstract class CreateStickerPackState {}

class CreateStickerPackLoading extends CreateStickerPackState {}

class CreateStickerPackUploading extends CreateStickerPackState {
  final String title;
  final StickerPackPrivacy privacy;
  final List<StickerMediaDraft> media;
  final List<bool> completedFlags;
  final int uploadedBytes;
  final int totalBytes;

  CreateStickerPackUploading({
    required this.title,
    required this.privacy,
    required this.media,
    required this.completedFlags,
    required this.uploadedBytes,
    required this.totalBytes,
  });

  int get doneCount => completedFlags.where((c) => c).length;
  double get overallProgress =>
      totalBytes == 0 ? 0 : (uploadedBytes / totalBytes).clamp(0.0, 1.0);

  CreateStickerPackUploading copyWith({
    List<bool>? completedFlags,
    int? uploadedBytes,
  }) {
    return CreateStickerPackUploading(
      title: title,
      privacy: privacy,
      media: media,
      completedFlags: completedFlags ?? this.completedFlags,
      uploadedBytes: uploadedBytes ?? this.uploadedBytes,
      totalBytes: totalBytes,
    );
  }
}

class CreateStickerPackSuccess extends CreateStickerPackState {
  final StickerPackModel pack;
  CreateStickerPackSuccess(this.pack);
}

class CreateStickerPackQuotaBlocked extends CreateStickerPackState {
  final List<StickerPackModel> myPacks;
  final bool isDeleting;

  CreateStickerPackQuotaBlocked({
    required this.myPacks,
    this.isDeleting = false,
  });

  CreateStickerPackQuotaBlocked copyWith({
    List<StickerPackModel>? myPacks,
    bool? isDeleting,
  }) => CreateStickerPackQuotaBlocked(
    myPacks: myPacks ?? this.myPacks,
    isDeleting: isDeleting ?? this.isDeleting,
  );
}

class CreateStickerPackForm extends CreateStickerPackState {
  static const int maxStickers = 20;
  static const int maxTotalSizeBytes = 25 * 1024 * 1024; // 25 MB

  final String title;
  final List<StickerMediaDraft> media;
  final int totalSizeBytes;
  final StickerPackPrivacy privacy;
  final List<FriendListItemModel> allFriends;
  final Set<String> selectedFriendIds;
  final bool isSubmitting;

  CreateStickerPackForm({
    this.title = '',
    this.media = const [],
    this.totalSizeBytes = 0,
    this.privacy = StickerPackPrivacy.public,
    this.allFriends = const [],
    this.selectedFriendIds = const {},
    this.isSubmitting = false,
  });

  bool get canSubmit =>
      title.trim().isNotEmpty &&
      media.isNotEmpty &&
      media.length <= maxStickers &&
      totalSizeBytes <= maxTotalSizeBytes &&
      (privacy != StickerPackPrivacy.friends || selectedFriendIds.isNotEmpty) &&
      !isSubmitting;

  CreateStickerPackForm copyWith({
    String? title,
    List<StickerMediaDraft>? media,
    int? totalSizeBytes,
    StickerPackPrivacy? privacy,
    List<FriendListItemModel>? allFriends,
    Set<String>? selectedFriendIds,
    bool? isSubmitting,
  }) {
    return CreateStickerPackForm(
      title: title ?? this.title,
      media: media ?? this.media,
      totalSizeBytes: totalSizeBytes ?? this.totalSizeBytes,
      privacy: privacy ?? this.privacy,
      allFriends: allFriends ?? this.allFriends,
      selectedFriendIds: selectedFriendIds ?? this.selectedFriendIds,
      isSubmitting: isSubmitting ?? this.isSubmitting,
    );
  }
}

class CreateStickerPackError extends CreateStickerPackState {
  final String message;
  CreateStickerPackError(this.message);
}
