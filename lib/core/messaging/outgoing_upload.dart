import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../audio/voice_recorder/services/audio_compression_service.dart';
import '../cache/repository/media_cache_repository.dart';
import '../chat_shared/controllers/voice_playback_controller.dart';
import '../services/cloudinary_storage_services.dart';
import 'outgoing_message_coordinator.dart';

/// Shared upload work used by the single and group adapters.
class OutgoingUpload {
  OutgoingUpload(this.storage, this.cache, this.compression);
  final CloudinaryStorageServices storage;
  final MediaCacheRepository cache;
  final AudioCompressionService compression;

  Future<void> cleanupCanceled<T>(OutgoingPayload<T> payload) async {
    final voice = payload.voiceFile;
    if (voice == null) return;
    await VoicePlaybackController.instance.finishCanceledUpload(
      voice.path,
      () async {
        if (await voice.exists()) await voice.delete();
      },
    );
  }

  Future<void> run<T>(
    OutgoingPayload<T> payload,
    UploadedAssets assets,
    CancelToken token,
    void Function(double) progress,
    void Function() checkActive, {
    required String folder,
    required String subfolder,
    required String prefix,
  }) async {
    assets.imageUrl ??= payload.remoteImageUrl;

    Future<({String url, String publicId})> upload(
      File file,
      String kind, {
      String? filePrefix,
    }) async {
      checkActive();
      if (!await file.exists()) throw StateError('file_not_found');
      checkActive();
      progress(0);
      final result = await storage.uploadFile(
        file,
        folder,
        folder == 'chats' ? kind : subfolder,
        filePrefix: filePrefix ?? prefix,
        cancelToken: token,
        onProgress: progress,
      );
      checkActive();
      try {
        await cache.adoptUploadedFile(result.secureUrl, file);
      } catch (error) {
        debugPrint('Media cache adoption failed: $error');
      }
      return (url: result.secureUrl, publicId: result.publicId);
    }

    if (payload.imageFile != null && assets.imageUrl == null) {
      final result = await upload(payload.imageFile!, 'image');
      assets.imageUrl = result.url;
      assets.imagePublicId = result.publicId;
    }
    if (payload.videoFile != null && assets.videoUrl == null) {
      final result = await upload(payload.videoFile!, 'video');
      assets.videoUrl = result.url;
      assets.videoPublicId = result.publicId;
    }
    if (payload.voiceFile != null && assets.voiceUrl == null) {
      checkActive();
      if (!await payload.voiceFile!.exists()) {
        throw StateError('file_not_found');
      }
      final compressed = await compression.compress(payload.voiceFile!);
      try {
        checkActive();
        final result = await upload(compressed.fileToUpload, 'voice');
        assets.voiceUrl = result.url;
        assets.voicePublicId = result.publicId;
      } finally {
        if (assets.voiceUrl != null) {
          await VoicePlaybackController.instance.finishUpload(
            payload.voiceFile!.path,
            assets.voiceUrl!,
            () => compression.cleanup(compressed),
          );
        } else {
          // Keep the original recording available for retry.
          if (compressed.wasCompressed &&
              await compressed.fileToUpload.exists()) {
            await compressed.fileToUpload.delete();
          }
        }
      }
    }
    if (payload.documentFile != null && assets.fileUrl == null) {
      final originalName =
          payload.fileName ??
          payload.documentFile!.path.split('/').last.split('\\').last;
      final withoutExt =
          originalName.contains('.')
              ? originalName.substring(0, originalName.lastIndexOf('.'))
              : originalName;
      final safeName = withoutExt.replaceAll(RegExp(r'[^a-zA-Z0-9\-_]'), '_');
      final result = await upload(
        payload.documentFile!,
        'file',
        filePrefix: '${safeName}_',
      );
      assets.fileUrl = result.url;
      assets.filePublicId = result.publicId;
    }
  }
}
