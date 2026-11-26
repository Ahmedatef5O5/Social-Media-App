import 'package:dio/dio.dart';

import '../audio/voice_recorder/services/audio_compression_service.dart';
import '../cache/repository/media_cache_repository.dart';
import '../guards/suspension_interceptor.dart';
import '../supabase/supabase_provider.dart';
import '../../features/group_chats/models/groupe_message_model.dart';
import '../../features/group_chats/services/group_chat_services.dart';
import '../../features/notifications/repository/notifications_repository.dart';
import 'outgoing_message_coordinator.dart';
import 'outgoing_upload.dart';

class GroupOutgoingAdapter
    implements
        OutgoingAdapter<GroupMessageModel>,
        OutgoingCancellationCleanup<GroupMessageModel> {
  GroupOutgoingAdapter(
    this.services,
    MediaCacheRepository cache,
    AudioCompressionService compression,
  ) : upload = OutgoingUpload(services.storage, cache, compression);
  final GroupChatServices services;
  final OutgoingUpload upload;
  final Set<String> _newInserts = {};

  @override
  Future<void> afterCanceled(OutgoingPayload<GroupMessageModel> payload) =>
      upload.cleanupCanceled(payload);

  @override
  Future<void> prepareAndUpload(
    OutgoingPayload<GroupMessageModel> payload,
    UploadedAssets assets,
    CancelToken token,
    void Function(double) progress,
    void Function() checkActive,
  ) => upload.run(
    payload,
    assets,
    token,
    progress,
    checkActive,
    folder: 'group_chats',
    subfolder: payload.key.accountId,
    prefix: 'group_',
  );

  @override
  Future<GroupMessageModel> commit(
    OutgoingPayload<GroupMessageModel> p,
    UploadedAssets a,
  ) async {
    final sent = await services.sendGroupMessage(
      groupId: p.key.conversationId,
      groupName: p.groupName!,
      expectedSenderId: p.key.accountId,
      groupImageUrl: p.groupImageUrl,
      text: p.text,
      clientMessageId: p.key.cid,
      messageType: p.messageType,
      imageUrl: a.imageUrl,
      videoUrl: a.videoUrl,
      voiceUrl: a.voiceUrl,
      fileUrl: a.fileUrl,
      fileName: p.fileName,
      fileSizeBytes: p.fileSizeBytes,
      caption: p.caption,
      replyTo: p.reply,
      imagePublicId: a.imagePublicId,
      videoPublicId: a.videoPublicId,
      voicePublicId: a.voicePublicId,
      filePublicId: a.filePublicId,
      durationSeconds: p.durationSeconds,
      mentions: p.mentions,
      forwardedFromUserId: p.forwardedFromUserId,
      forwardedFromUserName: p.forwardedFromUserName,
      forwardedFromUserAvatar: p.forwardedFromUserAvatar,
    );
    if (sent.isNewInsert) _newInserts.add(p.key.cid);
    return sent.message;
  }

  @override
  bool isDefiniteRejection(Object error) =>
      SuspensionInterceptor.looksLikePermissionRejection(error);

  @override
  Future<void> afterCommit(
    OutgoingPayload<GroupMessageModel> p,
    GroupMessageModel confirmed,
  ) async {
    if (!_newInserts.remove(p.key.cid)) return;
    if (SupabaseProvider.idOrNull != p.key.accountId) return;
    await Future.wait(
      p.groupMemberIds.map(
        (memberId) => NotificationRepository.instance.notifyGroupMessage(
          receiverId: memberId,
          senderId: p.key.accountId,
          senderName: p.senderName ?? '',
          senderImageUrl: p.senderAvatar ?? '',
          groupId: p.key.conversationId,
          groupName: p.groupName!,
          messageBody: p.text.isNotEmpty ? p.text : (p.caption ?? ''),
          messageType: p.messageType,
          fileName: p.fileName,
        ),
      ),
    );
  }
}
