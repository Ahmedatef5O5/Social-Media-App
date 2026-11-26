part of 'group_details_cubit.dart';

mixin GroupMediaUploadMixin on Cubit<GroupDetailsState> {
  GroupChatServices get _services;
  GroupModel get group;
  GroupListCubit get groupListCubit;
  String get currentUserId;
  List<GroupMessageModel> get cachedMessages;
  set cachedMessages(List<GroupMessageModel> value);
  Map<String, double> get uploadProgressMap;
  ValueNotifier<GroupMessageModel?> get replyToMessage;
  AudioCompressionService get _audioCompressionService;
  MediaCacheRepository get _mediaCacheRepository;

  void _emitLoaded({bool force = false});
  bool get canSendMessages;
  bool get isMember;
  GroupWhoCanSend get whoCanSend;

  Future<void> sendMessage({
    required String text,
    String messageType = 'text',
    File? imageFile,
    File? videoFile,
    File? voiceFile,
    int? durationSeconds,
    File? documentFile,
    String? fileName,
    int? fileSizeBytes,
    String? remoteImageUrl,
    List<MentionRef> mentions = const [],
    String? caption,
    String? forwardedFromUserId,
    String? forwardedFromUserName,
    String? forwardedFromUserAvatar,
  }) async {
    if (!canSendMessages) {
      replyToMessage.value = null;
      AppToast.info(AppL10n.current.groupMessagingRestrictedToast);
      return;
    }
    if (text.trim().isEmpty &&
        imageFile == null &&
        videoFile == null &&
        voiceFile == null &&
        documentFile == null &&
        remoteImageUrl == null) {
      return;
    }
    final accountId = currentUserId;
    final sender =
        group.members.where((m) => m.userId == accountId).firstOrNull;
    final senderName = sender?.userName ?? 'Me';
    final senderAvatar = sender?.userAvatar ?? '';
    final reply = replyToMessage.value;
    replyToMessage.value = null;
    final tempId = const Uuid().v4();
    final tempMsg = GroupMessageModel(
      id: tempId,
      clientMessageId: tempId,
      groupId: group.id,
      senderId: accountId,
      senderName: senderName,
      senderAvatar: senderAvatar,
      text: text,
      createdAt: DateTime.now(),
      messageType: messageType,
      imageUrl: remoteImageUrl ?? imageFile?.path,
      videoUrl: videoFile?.path,
      voiceUrl: voiceFile?.path,
      caption: caption,
      durationSeconds: durationSeconds,
      fileName: fileName,
      fileUrl: documentFile?.path,
      fileSizeBytes: fileSizeBytes,
      mentions: mentions,
      replyToMessageId: reply?.id,
      replyToText:
          reply?.text.isNotEmpty == true ? reply!.text : reply?.caption,
      replyToSenderId: reply?.senderId,
      replyToSenderName: reply?.senderName,
      replyToMessageType: reply?.messageType,
      replyToMediaUrl: GroupMessageModel.replyMediaUrlFrom(reply),
      forwardedFromUserId: forwardedFromUserId,
      forwardedFromUserName: forwardedFromUserName,
      forwardedFromUserAvatar: forwardedFromUserAvatar,
    );
    (this as GroupDetailsCubit)._outgoing.enqueue(
      OutgoingPayload<GroupMessageModel>(
        key: OutgoingKey(accountId, 'group', group.id, tempId),
        optimistic: tempMsg,
        text: text,
        messageType: messageType,
        imageFile: imageFile,
        videoFile: videoFile,
        voiceFile: voiceFile,
        documentFile: documentFile,
        remoteImageUrl: remoteImageUrl,
        durationSeconds: durationSeconds,
        fileName: fileName,
        fileSizeBytes: fileSizeBytes,
        caption: caption,
        reply: reply,
        mentions: mentions,
        forwardedFromUserId: forwardedFromUserId,
        forwardedFromUserName: forwardedFromUserName,
        forwardedFromUserAvatar: forwardedFromUserAvatar,
        groupName: group.name,
        groupImageUrl: group.avatarUrl,
        senderName: senderName,
        senderAvatar: senderAvatar,
        groupMemberIds:
            group.members
                .map((m) => m.userId)
                .where((id) => id != accountId)
                .toList(),
      ),
      GroupOutgoingAdapter(
        _services,
        _mediaCacheRepository,
        _audioCompressionService,
      ),
    );
    final preview = switch (messageType) {
      'image' || 'video' => caption ?? '',
      'voice' => '',
      'file' || 'document' => fileName ?? 'File',
      _ => text,
    };
    groupListCubit.updateGroupLastMessage(
      groupId: group.id,
      message: preview,
      messageId: tempId,
      messageType: messageType,
      createdAt: tempMsg.createdAt,
      lastMessageSenderId: accountId,
      lastMessageSenderName: senderName,
    );
  }

  Future<void> deleteMessage(String messageId) async {
    if ((this as GroupDetailsCubit).outgoingPhaseFor(messageId) != null) {
      cancelUpload(messageId);
      return;
    }
    final target = cachedMessages.where((m) => m.id == messageId).firstOrNull;
    final cid = target?.clientMessageId;
    if (cid != null) {
      (this as GroupDetailsCubit).discardConfirmedOutgoing(cid);
    }
    cachedMessages = GroupDetailsCubit._reconciler.removeById(
      cachedMessages,
      messageId,
    );
    _emitLoaded();
    await _services.deleteGroupMessage(messageId);
  }

  void cancelUpload(String tempId) {
    final coordinator = (this as GroupDetailsCubit)._outgoing;
    final key = OutgoingKey(currentUserId, 'group', group.id, tempId);
    final committing =
        coordinator.find<GroupMessageModel>(key)?.phase ==
        OutgoingPhase.committing;
    coordinator.cancel(key);
    if (committing) return;
    (this as GroupDetailsCubit)._canceledOutgoingCids.add(tempId);
    cachedMessages = GroupDetailsCubit._reconciler.applyRemoval(
      cachedMessages,
      id: tempId,
      clientMessageId: tempId,
    );
    (this as GroupDetailsCubit)._protectedKeys.remove(
      correlationKeyFor(id: tempId, clientMessageId: tempId),
    );
    _emitLoaded(force: true);
  }
}
