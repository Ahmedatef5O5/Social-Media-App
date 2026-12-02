part of 'chat_details_cubit.dart';

mixin ChatSelectionMixin on Cubit<ChatDetailsState> {
  String get currentUserId;
  ChatServices get _chatServices;
  ChatsCubit? get chatsCubit;
  String? get _activeReceiverId;
  List<MessageModel> get cachedMessages;
  set cachedMessages(List<MessageModel> val);
  void cancelUpload(String messageId);
  void syncLatestChatPreview(String receiverId);
  final ValueNotifier<Set<String>> selectedMessageIds =
      ValueNotifier<Set<String>>({});

  late final SelectedMessageStarController starController =
      SelectedMessageStarController(currentUserId: currentUserId);

  bool get isInSelectionMode => selectedMessageIds.value.isNotEmpty;

  List<MessageModel> get selectedMessages =>
      cachedMessages
          .where((m) => selectedMessageIds.value.contains(m.id))
          .toList();

  bool get canDeleteSelectedForEveryone =>
      selectedMessages.isNotEmpty &&
      selectedMessages.every((m) => m.senderId == currentUserId);

  bool _isSelectableMessage(String messageId) {
    for (final m in cachedMessages) {
      if (m.id == messageId) {
        return m.messageType != 'call';
      }
    }
    return false;
  }

  void startSelection(String messageId) {
    if (!_isSelectableMessage(messageId)) return;
    selectedMessageIds.value = {messageId};
    starController.onSelectionChanged(selectedMessageIds.value);
  }

  void toggleMessageSelection(String messageId) {
    if (!_isSelectableMessage(messageId)) return;
    final current = Set<String>.from(selectedMessageIds.value);
    if (current.contains(messageId)) {
      current.remove(messageId);
    } else {
      current.add(messageId);
    }
    selectedMessageIds.value = current;
    starController.onSelectionChanged(current);
  }

  void clearSelection() {
    selectedMessageIds.value = {};
    starController.onSelectionChanged(const {});
  }

  Future<void> toggleStarSelected() async {
    await starController.toggleSelected();
    clearSelection();
  }

  Future<void> deleteSelectedForMe() async {
    final messages = selectedMessages;
    if (messages.isEmpty) return;
    clearSelection();
    final pending =
        messages
            .where(
              (m) => m.clientMessageId != null && m.id == m.clientMessageId,
            )
            .toList();
    for (final m in pending) {
      cancelUpload(m.id);
    }
    final confirmed = messages.where((m) => !pending.contains(m)).toList();
    if (confirmed.isEmpty) return;
    for (final m in confirmed) {
      final cid = m.clientMessageId;
      if (cid != null) {
        (this as ChatDetailsCubit).discardConfirmedOutgoing(cid);
      }
    }
    try {
      await _chatServices.deleteMessagesForMe(
        messages: confirmed,
        currentUserId: currentUserId,
      );
      unawaited(chatsCubit?.getChats(isRefresh: true, silent: true));
    } catch (e) {
      debugPrint('error deleting selected messages for me: $e');
      emit(MessagesError(SupabaseErrorMapper.toUserMessage(e)));
    }
  }

  Future<void> deleteSelectedForEveryone() async {
    final ids = selectedMessageIds.value.toList();
    if (ids.isEmpty) return;

    final selectedSet = ids.toSet();
    final selected =
        cachedMessages.where((m) => selectedSet.contains(m.id)).toList();

    bool isStillSending(MessageModel m) =>
        m.clientMessageId != null && m.id == m.clientMessageId;

    final stillSendingIds =
        selected.where(isStillSending).map((m) => m.id).toList();
    final realIds =
        selected.where((m) => !isStillSending(m)).map((m) => m.id).toList();
    for (final m in selected.where((m) => !isStillSending(m))) {
      final cid = m.clientMessageId;
      if (cid != null) {
        (this as ChatDetailsCubit).discardConfirmedOutgoing(cid);
      }
    }

    var updated = cachedMessages;
    for (final m in selected) {
      if ((this as ChatDetailsCubit).outgoingPhaseFor(m.id) ==
          OutgoingPhase.committing) {
        continue;
      }
      updated = ChatDetailsCubit._reconciler.applyRemoval(
        updated,
        id: m.id,
        clientMessageId: m.clientMessageId,
      );
    }
    cachedMessages = updated;
    emit(MessagesSuccessLoaded(messages: List.from(cachedMessages)));
    if (_activeReceiverId != null) {
      syncLatestChatPreview(_activeReceiverId!);
    }

    for (final tempId in stillSendingIds) {
      cancelUpload(tempId);
    }

    clearSelection();

    if (realIds.isEmpty) return;

    try {
      await _chatServices.deleteMessagesForEveryone(realIds);
      unawaited(chatsCubit?.getChats(isRefresh: true, silent: true));
    } catch (e) {
      debugPrint('error deleting selected messages for everyone: $e');
      emit(MessagesError(SupabaseErrorMapper.toUserMessage(e)));
    }
  }

  @override
  Future<void> close() {
    selectedMessageIds.dispose();
    starController.dispose();
    return super.close();
  }
}
