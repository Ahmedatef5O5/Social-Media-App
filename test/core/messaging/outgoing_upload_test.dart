import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:social_media_app/core/audio/voice_recorder/services/audio_compression_service.dart';
import 'package:social_media_app/core/cache/repository/media_cache_repository.dart';
import 'package:social_media_app/core/messaging/outgoing_message_coordinator.dart';
import 'package:social_media_app/core/messaging/outgoing_upload.dart';
import 'package:social_media_app/core/services/cloudinary_storage_services.dart';

class MockCache extends Mock implements MediaCacheRepository {}

class MockCompression extends Mock implements AudioCompressionService {}

void main() {
  test(
    'missing media fails before Cloudinary and never reaches commit',
    () async {
      final uploader = OutgoingUpload(
        CloudinaryStorageServices.instance,
        MockCache(),
        MockCompression(),
      );
      final request = OutgoingPayload<String>(
        key: const OutgoingKey('a', 'single', 'chat', 'cid'),
        optimistic: 'cid',
        text: '',
        messageType: 'image',
        imageFile: File(
          '${Directory.systemTemp.path}/missing-outgoing-cid.jpg',
        ),
      );
      await expectLater(
        uploader.run(
          request,
          UploadedAssets(),
          CancelToken(),
          (_) {},
          () {},
          folder: 'chats',
          subfolder: '',
          prefix: 'file_',
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('payload freezes mention and recipient lists', () {
    final members = <String>['one'];
    final request = OutgoingPayload<String>(
      key: const OutgoingKey('a', 'group', 'g', 'cid'),
      optimistic: 'cid',
      text: 'hello',
      messageType: 'text',
      caption: 'caption',
      fileName: 'file.txt',
      forwardedFromUserId: 'source',
      groupMemberIds: members,
    );
    members.add('two');
    expect(request.groupMemberIds, ['one']);
    expect(() => request.groupMemberIds.add('three'), throwsUnsupportedError);
    expect(request.caption, 'caption');
    expect(request.forwardedFromUserId, 'source');
  });

  test(
    'canceled voice removes its recording after playback releases it',
    () async {
      final folder = await Directory.systemTemp.createTemp('outgoing-cancel-');
      addTearDown(() => folder.delete(recursive: true));
      final voice = File('${folder.path}/voice.wav');
      await voice.writeAsBytes([1, 2, 3]);
      final uploader = OutgoingUpload(
        CloudinaryStorageServices.instance,
        MockCache(),
        MockCompression(),
      );
      await uploader.cleanupCanceled(
        OutgoingPayload<String>(
          key: const OutgoingKey('a', 'single', 'chat', 'cid'),
          optimistic: 'cid',
          text: '',
          messageType: 'voice',
          voiceFile: voice,
        ),
      );
      expect(await voice.exists(), isFalse);
    },
  );
}
