import '../audio/voice_recorder/services/audio_compression_service.dart';
import '../cache/repository/media_cache_repository.dart';
import '../guards/suspension_interceptor.dart';
import '../supabase/supabase_provider.dart';
import '../../features/notifications/repository/notifications_repository.dart';
import '../../features/single_chats/models/message_model.dart';
import '../../features/single_chats/services/chat_services.dart';
import 'outgoing_message_coordinator.dart';
import 'outgoing_upload.dart';
import 'package:dio/dio.dart';

class SingleOutgoingAdapter
    implements
        OutgoingAdapter<MessageModel>,
        OutgoingCancellationCleanup<MessageModel> {
  SingleOutgoingAdapter(
    this.services,
    MediaCacheRepository cache,
    AudioCompressionService compression,
  ) : upload = OutgoingUpload(services.storage, cache, compression);
  final ChatServices services;
  final OutgoingUpload upload;
  final Set<String> _newInserts = {};

  @override
  Future<void> afterCanceled(OutgoingPayload<MessageModel> payload) =>
      upload.cleanupCanceled(payload);

  @override
  Future<void> prepareAndUpload(
    OutgoingPayload<MessageModel> payload,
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
    folder: 'chats',
    subfolder: '',
    prefix: 'file_',
  );

  @override
  Future<MessageModel> commit(
    OutgoingPayload<MessageModel> p,
    UploadedAssets a,
  ) async {
    final m = p.optimistic;
    final sent = await services.sendMessage(
      senderId: p.key.accountId,
      receiverId: p.receiverId!,
      text: p.text,
      clientMessageId: p.key.cid,
      messageType: p.messageType,
      imageUrl: a.imageUrl,
      videoUrl: a.videoUrl,
      voiceUrl: a.voiceUrl,
      durationSeconds: p.durationSeconds,
      fileUrl: a.fileUrl,
      fileName: p.fileName,
      fileSizeBytes: p.fileSizeBytes,
      caption: p.caption,
      replyToMessageId: m.replyToMessageId,
      replyToText: m.replyToText,
      replyToMessageType: m.replyToMessageType,
      replyToSenderId: m.replyToSenderId,
      replyToMediaUrl: m.replyToMediaUrl,
      replyToStoryId: m.replyToStoryId,
      replyToStoryAuthorId: m.replyToStoryAuthorId,
      replyToStoryType: m.replyToStoryType,
      replyToStoryMediaUrl: m.replyToStoryMediaUrl,
      replyToStoryText: m.replyToStoryText,
      replyToStoryBgColor: m.replyToStoryBgColor,
      replyToStoryDurationSeconds: m.replyToStoryDurationSeconds,
      imagePublicId: a.imagePublicId,
      videoPublicId: a.videoPublicId,
      voicePublicId: a.voicePublicId,
      filePublicId: a.filePublicId,
      forwardedFromUserId: p.forwardedFromUserId,
      forwardedFromUserName: p.forwardedFromUserName,
      forwardedFromUserAvatar: p.forwardedFromUserAvatar,
    );
    if (sent.isNewInsert) _newInserts.add(p.key.cid);
    return m.copyWith(
      id: sent.id,
      createdAt: sent.createdAt,
      imageUrl: a.imageUrl,
      videoUrl: a.videoUrl,
      voiceUrl: a.voiceUrl,
      fileUrl: a.fileUrl,
    );
  }

  @override
  bool isDefiniteRejection(Object error) =>
      SuspensionInterceptor.looksLikePermissionRejection(error) ||
      error.toString().contains('suspension_block_insert');

  @override
  Future<void> afterCommit(
    OutgoingPayload<MessageModel> p,
    MessageModel confirmed,
  ) async {
    if (!_newInserts.remove(p.key.cid)) return;
    if (p.messageType == 'call') return;
    if (SupabaseProvider.idOrNull != p.key.accountId) return;
    await NotificationRepository.instance.notifyChatMessage(
      receiverId: p.receiverId!,
      senderId: p.key.accountId,
      senderName: p.senderName ?? '',
      senderImageUrl: p.senderAvatar ?? '',
      messageBody: p.caption ?? p.text,
      messageType: p.messageType,
      chatReferenceId: p.key.accountId,
      fileName: p.fileName,
    );
  }
}
