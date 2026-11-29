import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:social_media_app/core/services/file_picker_services.dart';
import 'package:social_media_app/core/supabase/supabase_provider.dart';
import 'package:social_media_app/core/toast/app_toast.dart';
import 'package:social_media_app/features/social_graph/services/friendship_services.dart';
import '../../../../core/cache/repository/media_cache_repository.dart';
import '../../../../core/cache/utils/cloudinary_url_extensions.dart';
import '../../../../core/errors/supabase_error_mapper.dart';
import '../../../../core/helpers/safe_emit_mixin.dart';
import '../../../../core/services/cloudinary_storage_services.dart';
import '../../../../core/services/media_cleanup_service.dart';
import '../../models/sticker_pack_privacy.dart';
import '../../models/sticker_media_draft.dart';
import '../../repository/stickers_repository.dart';
import 'create_sticker_pack_state.dart';
import 'package:social_media_app/core/localization/app_l10n.dart';

class CreateStickerPackCubit extends Cubit<CreateStickerPackState>
    with SafeEmitMixin<CreateStickerPackState> {
  final StickersRepository _repository;
  final FilePickerServices _filePicker;
  final MediaCacheRepository _mediaCache;
  CancelToken? _uploadCancelToken;
  bool _picking = false;
  bool _saving = false;

  CreateStickerPackCubit({
    StickersRepository? repository,
    FilePickerServices? filePickerServices,
    required MediaCacheRepository mediaCacheRepository,
    this.onReadyToUpload,
  }) : _repository = repository ?? StickersRepository.instance,
       _filePicker = filePickerServices ?? FilePickerServices(),
       _mediaCache = mediaCacheRepository,
       super(CreateStickerPackLoading()) {
    _checkQuota();
  }

  final void Function({
    required String title,
    required List<XFile> images,
    required StickerPackPrivacy privacy,
    required Set<String> friendIds,
  })?
  onReadyToUpload;

  Future<void> _checkQuota() async {
    emit(CreateStickerPackLoading());
    try {
      final myPacks = await _repository.fetchMyPacks();
      if (isClosed) return;
      if (myPacks.length >= 3) {
        emit(CreateStickerPackQuotaBlocked(myPacks: myPacks));
      } else {
        emit(CreateStickerPackForm());
      }
    } catch (e) {
      emit(CreateStickerPackError(SupabaseErrorMapper.toUserMessage(e)));
    }
  }

  Future<void> deleteAndRetry(String packId) async {
    final current = state;
    if (current is! CreateStickerPackQuotaBlocked) return;
    emit(current.copyWith(isDeleting: true));
    try {
      await _repository.deleteMyPack(packId);
      await _checkQuota();
    } catch (_) {
      AppToast.error(AppL10n.current.couldNotDeleteThe);
      emit(current.copyWith(isDeleting: false));
    }
  }

  void setTitle(String title) {
    final current = state;
    if (current is! CreateStickerPackForm) return;
    emit(current.copyWith(title: title));
  }

  void setPrivacy(StickerPackPrivacy privacy) {
    final current = state;
    if (current is! CreateStickerPackForm) return;
    emit(
      current.copyWith(
        privacy: privacy,
        selectedFriendIds:
            privacy == StickerPackPrivacy.friends
                ? current.selectedFriendIds
                : {},
      ),
    );
    if (privacy == StickerPackPrivacy.friends) _loadFriendsIfNeeded();
  }

  Future<void> _loadFriendsIfNeeded() async {
    final current = state;
    if (current is! CreateStickerPackForm || current.allFriends.isNotEmpty) {
      return;
    }
    try {
      final friends = await FriendshipServices().getFriends(
        SupabaseProvider.id,
      );
      final latest = state;
      if (latest is CreateStickerPackForm) {
        emit(latest.copyWith(allFriends: friends));
      }
    } catch (_) {
      // Silently ignore — the sheet will just show empty and the user can reopen it.
    }
  }

  void toggleFriend(String userId) {
    final current = state;
    if (current is! CreateStickerPackForm) return;
    final updated = {...current.selectedFriendIds};
    if (!updated.add(userId)) updated.remove(userId);
    emit(current.copyWith(selectedFriendIds: updated));
  }

  Future<void> pickImages() async {
    await _pickMedia(video: false);
  }

  Future<void> pickVideo() async => _pickMedia(video: true);

  Future<void> _pickMedia({required bool video}) async {
    if (_picking || state is! CreateStickerPackForm) return;
    _picking = true;
    try {
      final files =
          video
              ? [
                await _filePicker.pickVideoFromGallery(),
              ].whereType<XFile>().toList()
              : await _filePicker.pickMultipleImagesFromGallery();
      for (final file in files) {
        if (isClosed || state is! CreateStickerPackForm) return;
        final latest = state as CreateStickerPackForm;
        if (latest.media.length >= CreateStickerPackForm.maxStickers) {
          AppToast.warning(
            AppL10n.current.thisPackAlreadyHas(
              CreateStickerPackForm.maxStickers,
            ),
          );
          return;
        }
        try {
          final draft = await StickerMediaDraft.inspect(file, video: video);
          if (isClosed || state is! CreateStickerPackForm) return;
          final current = state as CreateStickerPackForm;
          if (current.media.length >= CreateStickerPackForm.maxStickers) return;
          final newTotal = current.totalSizeBytes + draft.sizeBytes;
          if (newTotal > CreateStickerPackForm.maxTotalSizeBytes) {
            AppToast.warning(AppL10n.current.thisSelectionPushesThe);
            return;
          }
          emit(
            current.copyWith(
              media: [...current.media, draft],
              totalSizeBytes: newTotal,
            ),
          );
        } catch (_) {
          AppToast.error(
            video
                ? AppL10n.current.videoStickerInvalid
                : AppL10n.current.couldNotOpenThe,
          );
        }
      }
    } catch (_) {
      AppToast.error(AppL10n.current.couldNotOpenThe);
    } finally {
      _picking = false;
    }
  }

  void removeImage(int index) {
    final current = state;
    if (current is! CreateStickerPackForm) return;
    if (index < 0 || index >= current.media.length) return;
    final removed = current.media[index];
    final updated = [...current.media]..removeAt(index);
    emit(
      current.copyWith(
        media: updated,
        totalSizeBytes: (current.totalSizeBytes - removed.sizeBytes).clamp(
          0,
          1 << 62,
        ),
      ),
    );
  }

  Future<void> submit() async {
    final current = state;
    if (current is! CreateStickerPackForm) return;

    if (current.title.trim().isEmpty) {
      AppToast.warning(AppL10n.current.giveYourPackA);
      return;
    }
    if (current.media.isEmpty) {
      AppToast.warning(AppL10n.current.addAtLeastOne);
      return;
    }
    if (current.privacy == StickerPackPrivacy.friends &&
        current.selectedFriendIds.isEmpty) {
      AppToast.warning(AppL10n.current.pickAtLeastOne);
      return;
    }

    emit(current.copyWith(isSubmitting: true));
    try {
      final myPacks = await _repository.fetchMyPacks();
      if (isClosed) return;
      if (myPacks.length >= 3) {
        emit(CreateStickerPackQuotaBlocked(myPacks: myPacks));
        return;
      }
    } catch (_) {
      emit(current.copyWith(isSubmitting: false));
      AppToast.error(AppL10n.current.couldNotVerifyYour);
      return;
    }

    await _uploadAndCreatePack(current);
  }

  Future<void> _uploadAndCreatePack(CreateStickerPackForm form) async {
    final sizes = <int>[];
    try {
      for (final draft in form.media) {
        final size = await draft.file.length();
        if (size <= 0) throw const FormatException('Empty sticker file');
        if (draft.isVideo) {
          final checked = await StickerMediaDraft.inspect(
            draft.file,
            video: true,
          );
          if (checked.durationMs != draft.durationMs) {
            throw const FormatException('Video duration changed');
          }
        }
        sizes.add(size);
      }
    } catch (_) {
      if (!isClosed) emit(form.copyWith(isSubmitting: false));
      AppToast.error(AppL10n.current.videoStickerInvalid);
      return;
    }
    final totalBytes = sizes.fold<int>(0, (a, b) => a + b);
    if (isClosed) return;
    if (form.media.length > CreateStickerPackForm.maxStickers ||
        totalBytes > CreateStickerPackForm.maxTotalSizeBytes) {
      if (!isClosed) emit(form.copyWith(isSubmitting: false));
      AppToast.warning(AppL10n.current.thisSelectionPushesThe);
      return;
    }
    final completedFlags = List<bool>.filled(form.media.length, false);
    int sentBeforeCurrentFile = 0;
    _uploadCancelToken = CancelToken();

    emit(
      CreateStickerPackUploading(
        title: form.title.trim(),
        privacy: form.privacy,
        media: form.media,
        completedFlags: List<bool>.from(completedFlags),
        uploadedBytes: 0,
        totalBytes: totalBytes,
      ),
    );

    final uploaded = <Map<String, dynamic>>[];
    final uploadedPublicIds = <String, List<String>>{};
    bool rpcStarted = false;
    try {
      for (var i = 0; i < form.media.length; i++) {
        final draft = form.media[i];
        final result = await CloudinaryStorageServices.instance.uploadFile(
          File(draft.file.path),
          'stickers',
          'user_${SupabaseProvider.id}',
          filePrefix: 'sticker_',
          stickerVideo: draft.isVideo,
          cancelToken: _uploadCancelToken,
          onProgressBytes: (sent, total) {
            final latest = state;
            if (!isClosed && latest is CreateStickerPackUploading) {
              emit(
                latest.copyWith(
                  uploadedBytes:
                      sentBeforeCurrentFile + sent.clamp(0, sizes[i]),
                ),
              );
            }
          },
        );

        sentBeforeCurrentFile += sizes[i];
        completedFlags[i] = true;
        uploadedPublicIds
            .putIfAbsent(result.resourceType, () => [])
            .add(result.publicId);

        final poster =
            draft.isVideo ? result.secureUrl.cloudinaryVideoThumbnailUrl : null;
        if (draft.isVideo &&
            (result.resourceType != 'video' || poster == null)) {
          throw const FormatException('Invalid video sticker delivery');
        }

        uploaded.add({
          'image_url': result.secureUrl,
          'is_animated': draft.isVideo,
          'format':
              draft.isVideo
                  ? 'mp4'
                  : draft.file.path.split('.').last.toLowerCase(),
          'size_bytes': sizes[i],
          'media_type': draft.isVideo ? 'video' : 'image',
          'duration_ms': draft.isVideo ? draft.durationMs : null,
          'thumbnail_url': poster,
          'has_audio': null,
        });

        final latest = state;
        if (!isClosed && latest is CreateStickerPackUploading) {
          emit(
            latest.copyWith(
              completedFlags: List<bool>.from(completedFlags),
              uploadedBytes: sentBeforeCurrentFile,
            ),
          );
        }
      }

      if (_uploadCancelToken?.isCancelled ?? false) {
        throw const UploadCanceledException();
      }
      rpcStarted = true;
      _saving = true;
      _uploadCancelToken = null;
      final pack = await _repository.createUserPack(
        title: form.title.trim(),
        privacy: form.privacy,
        stickers: uploaded,
        friendIds: form.selectedFriendIds,
      );
      _saving = false;
      try {
        for (var i = 0; i < form.media.length; i++) {
          final url = uploaded[i]['image_url'] as String;
          if (form.media[i].isVideo) {
            final poster = uploaded[i]['thumbnail_url'] as String;
            final videoPath = await _mediaCache.resolveLocalPath(url);
            final posterPath = await _mediaCache.resolveLocalPath(poster);
            if (videoPath == null || posterPath == null) {
              throw StateError('Video sticker cache is incomplete');
            }
          } else {
            await _mediaCache.adoptUploadedFile(
              url,
              File(form.media[i].file.path),
            );
          }
        }
        await _repository.markPackDownloaded(pack.id);
      } catch (_) {
        // A cache failure cannot undo a successfully created pack.
      }

      if (!isClosed) emit(CreateStickerPackSuccess(pack));
    } catch (e) {
      _saving = false;
      if (!rpcStarted) {
        for (final entry in uploadedPublicIds.entries) {
          await MediaCleanupService.instance.deleteRawAssets(
            publicIds: entry.value,
            resourceType: entry.key,
          );
        }
      }
      if (isClosed) return;
      if (e is UploadCanceledException) {
        AppToast.warning(AppL10n.current.uploadCancelled);
        emit(form.copyWith(isSubmitting: false));
      } else if (rpcStarted) {
        try {
          final cover =
              uploaded.first['thumbnail_url'] as String? ??
              uploaded.first['image_url'] as String;
          final saved = await _repository.findMyPackByCover(cover);
          if (isClosed) return;
          if (saved != null) {
            emit(CreateStickerPackSuccess(saved));
            return;
          }
        } catch (_) {
          // Connectivity may also prevent reconciliation.
        }
        emit(CreateStickerPackError(AppL10n.current.stickerPackOutcomeUnknown));
      } else {
        AppToast.error(AppL10n.current.couldNotCreateThe);
        emit(form.copyWith(isSubmitting: false));
      }
    }
  }

  void cancelUpload() {
    if (!_saving) _uploadCancelToken?.cancel('user_cancelled');
  }

  @override
  Future<void> close() {
    _uploadCancelToken?.cancel('cubit_closed');
    return super.close();
  }
}
