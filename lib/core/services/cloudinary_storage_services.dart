import 'dart:io';
import 'package:dio/dio.dart' as dio_pkg;
import 'package:flutter/foundation.dart';
import 'package:social_media_app/core/services/cloudinary_upload_result.dart';
import '../infrastructure/service_health_coordinator.dart';
import '../secrets/app_secrets.dart';
import '../errors/exceptions.dart';
export '../errors/exceptions.dart' show UploadCanceledException;

class CloudinaryStorageServices {
  CloudinaryStorageServices._();

  static final instance = CloudinaryStorageServices._();

  final _dio = dio_pkg.Dio(
    dio_pkg.BaseOptions(
      sendTimeout: const Duration(minutes: 3),
      receiveTimeout: const Duration(minutes: 3),
    ),
  );

  Future<CloudinaryUploadResult> uploadFile(
    File file,
    String topFolder,
    String subFolder, {
    String filePrefix = 'file_',
    void Function(double progress)? onProgress,
    void Function(int sentBytes, int totalBytes)? onProgressBytes,
    dio_pkg.CancelToken? cancelToken,
    bool stickerVideo = false,
  }) async {
    if (!await file.exists()) {
      throw Exception('file_not_found: ${file.path}');
    }

    final cloudName = AppSecrets.cloudinaryCloudName;
    final uploadPreset = AppSecrets.cloudinaryUploadPreset;
    final ext = _extractExtension(file.path);
    final resourceType = _resolveResourceType(ext);

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final publicIdPrefix = '$filePrefix$timestamp';
    final folderPath = '$topFolder/$subFolder';

    const restrictedRawExts = {
      'html',
      'htm',
      'js',
      'ts',
      'php',
      'sh',
      'bat',
      'exe',
      'apk',
      'ipa',
      'msi',
      'dmg',
      'iso',
      'css',
      'java',
      'c',
      'cpp',
      'cc',
      'cxx',
      'h',
      'hpp',
      'cs',
      'py',
      'pyw',
      'kt',
      'kts',
      'dart',
      'swift',
      'go',
      'rb',
      'rs',
      'sql',
      'xml',
      'yaml',
      'yml',
      'json',
      'md',
      'env',
    };

    Future<dio_pkg.Response<dynamic>> performUpload({
      required bool wrapAsTxt,
    }) async {
      final effectivePublicId =
          (wrapAsTxt && ext.isNotEmpty)
              ? '$publicIdPrefix.$ext'
              : publicIdPrefix;
      final effectiveFileName =
          wrapAsTxt
              ? (ext.isNotEmpty
                  ? '$publicIdPrefix.$ext.txt'
                  : '$publicIdPrefix.txt')
              : (ext.isNotEmpty ? '$publicIdPrefix.$ext' : publicIdPrefix);

      final formData = dio_pkg.FormData.fromMap({
        'upload_preset': uploadPreset,
        'folder': folderPath,
        'public_id': effectivePublicId,
        'file': await dio_pkg.MultipartFile.fromFile(
          file.path,
          filename: effectiveFileName,
        ),
      });

      return _dio.post(
        'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload',
        data: formData,
        onSendProgress: (sent, total) {
          final actualTotal = total > 0 ? total : 1;
          onProgress?.call((sent / actualTotal).clamp(0.0, 1.0));
          if (total > 0) onProgressBytes?.call(sent, total);
        },
        cancelToken: cancelToken,
      );
    }

    final shouldWrapInitially =
        resourceType == 'raw' &&
        (ext.isEmpty || restrictedRawExts.contains(ext));

    onProgress?.call(0.0);

    // Service-health telemetry: duration + outcome of the Cloudinary call.
    // A user cancel or a missing local file is NOT a Cloudinary signal.
    final healthTimer = Stopwatch()..start();

    try {
      dio_pkg.Response<dynamic> response;
      try {
        response = await performUpload(wrapAsTxt: shouldWrapInitially);
      } on dio_pkg.DioException catch (e) {
        final serverMsg =
            (e.response?.data is Map)
                ? (e.response?.data['error']?['message'] as String? ?? '')
                : '';
        final isFormatBlocked =
            resourceType == 'raw' &&
            !shouldWrapInitially &&
            serverMsg.toLowerCase().contains('not allowed');

        if (isFormatBlocked) {
          debugPrint(
            '⚠️ Cloudinary blocked raw format ".$ext" ($serverMsg). '
            'Retrying with safe .txt wrapper...',
          );
          response = await performUpload(wrapAsTxt: true);
        } else {
          rethrow;
        }
      }

      onProgress?.call(1.0);

      final data = response.data as Map<String, dynamic>;
      final secureUrl = data['secure_url'] as String?;
      final publicId = data['public_id'] as String?;
      if (secureUrl == null || publicId == null) {
        ServiceHealthCoordinator.instance.reportCloudinaryUpload(
          success: false,
          duration: healthTimer.elapsed,
          error: 'missing secure_url/public_id',
        );
        throw Exception(
          'cloudinary_upload_failed: missing secure_url/public_id',
        );
      }
      ServiceHealthCoordinator.instance.reportCloudinaryUpload(
        success: true,
        duration: healthTimer.elapsed,
      );

      return CloudinaryUploadResult(
        secureUrl:
            resourceType == 'raw' || _isAudioExtension(ext)
                ? secureUrl
                : stickerVideo && resourceType == 'video'
                ? buildStickerVideoUrl(secureUrl)
                : buildOptimizedUrl(
                  secureUrl,
                  isVideo: resourceType == 'video',
                ),
        publicId: publicId,
        resourceType: resourceType,
        width: data['width'] as int?,
        height: data['height'] as int?,
      );
    } on dio_pkg.DioException catch (e) {
      if (e.type == dio_pkg.DioExceptionType.cancel) {
        debugPrint('⚠️ Upload canceled by user');
        throw const UploadCanceledException();
      }
      final serverMessage =
          (e.response?.data is Map)
              ? (e.response?.data['error']?['message'] as String?)
              : null;
      debugPrint('❌ Cloudinary upload error: ${serverMessage ?? e.message}');
      ServiceHealthCoordinator.instance.reportCloudinaryUpload(
        success: false,
        duration: healthTimer.elapsed,
        error: serverMessage ?? e.type.name,
      );
      throw Exception(serverMessage ?? 'cloudinary_upload_failed');
    }
  }

  String buildOptimizedUrl(String secureUrl, {bool isVideo = false}) {
    const marker = '/upload/';
    final idx = secureUrl.indexOf(marker);
    if (idx == -1) return secureUrl;

    // Images and videos intentionally share one upload-time chain. [isVideo]
    // is kept so call sites stay unchanged; a video-specific chain needs
    // on-device validation first (`f_auto` changes the delivered container).
    // Display-time sizing for images lives in
    // `CloudinaryUrlX.cloudinarySizedImageUrl`.
    const transformation = 'c_limit,w_1280,h_1280,q_auto,f_auto';
    final insertAt = idx + marker.length;
    return '${secureUrl.substring(0, insertAt)}$transformation/${secureUrl.substring(insertAt)}';
  }

  /// Fixed MP4 delivery for sticker messages. No mute transformation is used.
  String buildStickerVideoUrl(String secureUrl) {
    const marker = '/video/upload/';
    if (!secureUrl.contains(marker)) {
      throw const FormatException('Sticker video must be a Cloudinary video');
    }
    return secureUrl
        .replaceFirst(
          marker,
          '$marker'
          'c_limit,w_512,h_512,vc_h264:baseline,ac_aac,f_mp4/',
        )
        .replaceFirst(RegExp(r'\.[^.\/]+$'), '.mp4');
  }

  String _extractExtension(String path) {
    final fileName = path.split('/').last.split('\\').last;
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex == -1 || dotIndex == fileName.length - 1) return '';
    return fileName.substring(dotIndex + 1).toLowerCase();
  }

  String _resolveResourceType(String ext) {
    const imageExts = {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'heif',
      'heic',
      'svg',
      'bmp',
      'tiff',
      'tif',
      'avif',
      'ico',
    };
    const videoOrAudioExts = {
      'mp4',
      'mov',
      'm4a',
      'webm',
      'mkv',
      'avi',
      '3gp',
      'flv',
      'wmv',
      'aac',
      'mp3',
      'ogg',
      'wav',
      'opus',
      'flac',
      'amr',
    };

    if (imageExts.contains(ext)) return 'image';
    if (videoOrAudioExts.contains(ext)) return 'video';
    return 'raw';
  }

  bool _isAudioExtension(String ext) => const {
    'm4a',
    'aac',
    'mp3',
    'ogg',
    'wav',
    'opus',
    'flac',
    'amr',
  }.contains(ext);
}
