import 'dart:async';
import 'dart:io';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/audio/voice_recorder/services/audio_compression_service.dart';
import '../../../../core/messaging/outgoing_message_coordinator.dart';
import '../../../../core/messaging/single_outgoing_adapter.dart';
import '../../../../core/cache/repository/media_cache_repository.dart';
import '../../../../core/cache/services/messages_snapshot_cache.dart';
import '../../../../core/chat_shared/controllers/chat_search_controller.dart';
import '../../../../core/chat_shared/helpers/chat_mute_status_cache.dart';
import '../../../../core/chat_shared/services/chat_mute_service.dart';
import '../../../../core/connectivity/services/connectivity_banner_controller.dart';
import '../../../../core/errors/supabase_error_mapper.dart';
import '../../../../core/helpers/chat_helper.dart';
import '../../../../core/helpers/safe_emit_mixin.dart';
import '../../../../core/helpers/selected_message_star_controller.dart';
import '../../../../core/messaging/message_reconciler.dart';
import '../../../../core/presence/models/chat_action_type.dart';
import '../../../../core/services/fcm_services.dart';
import '../../../../core/supabase/supabase_provider.dart';
import '../../../../core/toast/app_toast.dart';
import '../../../../core/utilities/supabase_constants.dart';
import '../../../settings/repository/settings_repository.dart';
import '../../../../core/chat_shared/helpers/message_reaction_preview_helper.dart';
import '../../helpers/chat_clear_store.dart';
import '../../models/chat_block_status.dart';
import '../../models/message_model.dart';
import '../../services/chat_permission_service.dart';
import '../../services/chat_presence_service.dart';
import '../../services/chat_services.dart';
import '../../widgets/chat_bubble.dart';
import '../chats_cubit/chats_cubit.dart';
part 'chat_details_state.dart';
part 'chat_reactions_mixin.dart';
part 'chat_selection_mixin.dart';
part 'chat_presence_action_mixin.dart';

class ChatDetailsCubit extends Cubit<ChatDetailsState>
    with
        ChatReactionsMixin,
        ChatSelectionMixin,
        ChatPresenceActionMixin,
        WidgetsBindingObserver,
        SafeEmitMixin<ChatDetailsState> {
  @override
  final ChatServices _chatServices;
  @override
  final ChatsCubit? chatsCubit;
  @override
  final ChatPresenceService _presenceService;
  final MediaCacheRepository _mediaCacheRepository;
  final ChatPermissionService _chatPermissionService;
  final AudioCompressionService _audioCompressionService;
  final OutgoingMessageCoordinator _outgoing;
  final String receiverName;
  final String? senderImageUrl;

  static final _snapshotCache = MessagesSnapshotCache<MessageModel>(
    toCacheJson: (m) => m.toCacheJson(),
    fromJson: MessageModel.fromJson,
  );

  // Single mutation boundary for `cachedMessages`. Every event source
  // (optimistic send, API ack, Realtime/disk snapshot, reactions) goes
  // through this instead of assigning `cachedMessages` directly. See
  // `message_reconciler.dart` for why.
  //
  // Merge precedence: the incoming representation (Realtime row / API ack)
  // is treated as the source of truth for content, EXCEPT `reactions` /
  static final _reconciler = MessageReconciler<MessageModel>(
    idOf: (m) => m.id,
    clientMessageIdOf: (m) => m.clientMessageId,
    createdAtOf: (m) => m.createdAt,
    merge:
        (existing, incoming) => incoming.copyWith(
          reactions: incoming.reactions,
          reactionsCreatedAt:
              incoming.reactionsCreatedAt ?? existing.reactionsCreatedAt,
        ),
  );

  final ValueNotifier<ChatPermissionResult> chatPermission = ValueNotifier(
    const ChatPermissionResult(permission: ChatPermission.allowed),
  );

  final ValueNotifier<ChatBlockStatus> blockStatus = ValueNotifier(
    const ChatBlockStatus(),
  );
  StreamSubscription<ChatBlockStatus>? _blockStatusSubscription;

  final ValueNotifier<bool> muteStatus = ValueNotifier(false);
  StreamSubscription<bool>? _muteStatusSubscription;
  final _chatMuteService = ChatMuteService();

  final ValueNotifier<MessageModel?> replyToMessage =
      ValueNotifier<MessageModel?>(null);

  StreamSubscription? _messageSubscription;
  bool _hasReceivedFirstStreamEvent = false;
  // Correlation keys (see `correlationKeyFor`) that should survive one more
  // snapshot cycle even if the incoming snapshot doesn't contain them yet:
  // messages just loaded from disk (not yet confronted with a live
  // snapshot) and messages currently SENDING (optimistic, not yet
  // acknowledged by the API). This replaces the old
  // `id.startsWith('temp_')` check, which stops working now that a
  // message's id is a real UUID (the CID) from the moment it's created.
  Set<String> _protectedKeys = {};
  bool get hasConfirmedInitialLoad => _hasReceivedFirstStreamEvent;
  bool _hasHydratedFromDisk = false;
  @override
  String? _activeReceiverId;
  final Set<String> _canceledOutgoingCids = {};

  @override
  List<MessageModel> cachedMessages = [];
  @override
  String? _messagesSnapshotKey;

  /// Resolved through an injectable provider rather than read straight off
  /// the `SupabaseProvider` singleton.
  ///
  /// Every production call site (`app_router.dart`, two places) omits the
  /// parameter and behaves exactly as before. Tests supply a fixed id, which
  /// is what makes this Cubit testable at all — the same seam `HomeCubit`
  /// already uses.
  @override
  final String currentUserId;

  final String currentUserName;

  final Map<String, GlobalKey<ChatBubbleState>> bubbleKeys = {};

  late final ChatSearchController<MessageModel> searchController =
      ChatSearchController<MessageModel>(
        getMessages: () => cachedMessages,
        getSearchableText:
            (m) => (m.caption?.isNotEmpty == true ? m.caption! : m.text),
        getId: (m) => m.id,
      );

  ChatDetailsCubit(
    this._chatServices,
    this.receiverName,
    this._mediaCacheRepository, {
    this.chatsCubit,
    this.senderImageUrl,
    this.currentUserName = 'Someone',
    ChatPermissionService? chatPermissionService,
    AudioCompressionService? audioCompressionService,
    OutgoingMessageCoordinator? outgoingCoordinator,
    String Function()? currentUserIdProvider,
    required ChatPresenceService presenceService,
  }) : _presenceService = presenceService,
       currentUserId = (currentUserIdProvider ?? (() => SupabaseProvider.id))(),
       _chatPermissionService =
           chatPermissionService ?? ChatPermissionService(),
       _audioCompressionService =
           audioCompressionService ?? AudioCompressionService(),
       _outgoing = outgoingCoordinator ?? OutgoingMessageCoordinator.instance,
       super(ChatDetailsInitial()) {
    WidgetsBinding.instance.addObserver(this);
    _outgoing.addListener(_onOutgoingChanged);
  }

  String? _outgoingVisualSignature;
  void _onOutgoingChanged() {
    if (isClosed || _activeReceiverId == null) return;
    final conversationId = ChatHelper.buildConversationId(
      currentUserId,
      _activeReceiverId!,
    );
    final ops = _outgoing.forConversation<MessageModel>(
      currentUserId,
      'single',
      conversationId,
    );
    final progressIds = <String>{};
    for (final op in ops) {
      final cid = op.payload.key.cid;
      if ((op.phase == OutgoingPhase.preparing ||
              op.phase == OutgoingPhase.uploading) &&
          (op.payload.imageFile != null ||
              op.payload.videoFile != null ||
              op.payload.voiceFile != null ||
              op.payload.documentFile != null)) {
        progressIds.add(cid);
        uploadProgressMap[cid] = op.progress ?? 0;
        progressNotifierFor(cid).value = op.progress ?? 0;
      }
    }
    for (final cid in uploadProgressMap.keys.toList()) {
      if (!progressIds.contains(cid)) {
        uploadProgressMap.remove(cid);
        _disposeProgressNotifier(cid);
      }
    }
    final signature = ops
        .map(
          (o) =>
              '${o.payload.key.cid}:${o.phase}:${o.confirmed == null ? '' : 'confirmed'}',
        )
        .join('|');
    if (ops.isEmpty && _outgoingVisualSignature == null) {
      _outgoingVisualSignature = '';
      return;
    }
    if (signature == _outgoingVisualSignature) return;
    _outgoingVisualSignature = signature;
    final activeCids = ops.map((o) => o.payload.key.cid).toSet();
    final clearedAt = ChatClearStore.instance.clearedAtFor(_activeReceiverId!);
    cachedMessages =
        cachedMessages
            .where(
              (m) =>
                  (clearedAt == null || m.createdAt.isAfter(clearedAt)) &&
                  (m.clientMessageId == null ||
                      m.id != m.clientMessageId ||
                      activeCids.contains(m.clientMessageId)),
            )
            .toList();
    for (final op in ops) {
      final message = op.confirmed ?? op.payload.optimistic;
      cachedMessages = _reconciler.applyPointEvent(cachedMessages, message);
      _protectedKeys.add(
        correlationKeyFor(
          id: op.payload.key.cid,
          clientMessageId: op.payload.key.cid,
        ),
      );
    }
    _registerBubbleKeys(cachedMessages);
    emit(MessagesSuccessLoaded(messages: cachedMessages));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasBackgrounded =
        _lastLifecycleState == AppLifecycleState.paused ||
        _lastLifecycleState == AppLifecycleState.inactive ||
        _lastLifecycleState == AppLifecycleState.hidden;
    _lastLifecycleState = state;

    if (state == AppLifecycleState.resumed &&
        wasBackgrounded &&
        _activeReceiverId != null) {
      getMessagesStream(receiverId: _activeReceiverId!);
      watchReceiverAction(_activeReceiverId!);
    }
  }

  Future<void> resolveChatPermission(String receiverId) async {
    try {
      chatPermission.value = await _chatPermissionService.resolve(
        currentUserId: currentUserId,
        otherUserId: receiverId,
      );
    } catch (e) {
      debugPrint('resolveChatPermission error: $e');
    }
  }

  void watchBlockStatus(String receiverId) {
    final cached = ChatBlockStatusCache.instance.read(receiverId);
    if (cached != null) {
      blockStatus.value = cached;
    }

    _blockStatusSubscription?.cancel();
    _blockStatusSubscription = _chatServices
        .watchBlockStatus(currentUserId: currentUserId, otherUserId: receiverId)
        .listen((status) {
          blockStatus.value = status;
        }, onError: (e) => debugPrint('watchBlockStatus error: $e'));
  }

  Future<void> toggleBlock({
    required String receiverId,
    required String otherUserName,
  }) async {
    try {
      if (blockStatus.value.blockedByMe) {
        await _chatServices.unblockUser(
          blockerId: currentUserId,
          blockedId: receiverId,
        );
      } else {
        await _chatServices.blockUser(
          blockerId: currentUserId,
          blockedId: receiverId,
        );
      }

      blockStatus.value = blockStatus.value.copyWith(
        blockedByMe: !blockStatus.value.blockedByMe,
        isLoaded: true,
      );
      unawaited(
        ChatBlockStatusCache.instance.write(receiverId, blockStatus.value),
      );
    } catch (e) {
      debugPrint('toggleBlock error: $e');
    }
  }

  void watchMuteStatus(String receiverId) {
    final cached = ChatMuteStatusCache.instance.read(receiverId);
    if (cached != null) {
      muteStatus.value = cached;
    }

    _muteStatusSubscription?.cancel();
    _muteStatusSubscription = _chatMuteService
        .watchMuted(peerId: receiverId)
        .listen((muted) {
          muteStatus.value = muted;
          unawaited(ChatMuteStatusCache.instance.write(receiverId, muted));
        }, onError: (e) => debugPrint('watchMuteStatus error: $e'));
  }

  Future<void> toggleMute({required String receiverId}) async {
    final newValue = !muteStatus.value;
    muteStatus.value = newValue;
    unawaited(ChatMuteStatusCache.instance.write(receiverId, newValue));
    try {
      await _chatMuteService.setMuted(peerId: receiverId, muted: newValue);
    } catch (e) {
      muteStatus.value = !newValue;
      unawaited(ChatMuteStatusCache.instance.write(receiverId, !newValue));
      AppToast.error(SupabaseErrorMapper.toUserMessage(e));
    }
  }

  Future<void> _ensureAllowedToSend(String receiverId) async {
    final current = chatPermission.value;
    switch (current.permission) {
      case ChatPermission.allowed:
        return;
      case ChatPermission.needsRequest:
        try {
          final requestId = await _chatPermissionService.createRequest(
            senderId: currentUserId,
            receiverId: receiverId,
          );
          chatPermission.value = ChatPermissionResult(
            permission: ChatPermission.allowed,
            messageRequestId: requestId,
          );
        } catch (e) {
          debugPrint('createRequest error: $e');
        }
        return;
      case ChatPermission.awaitingMyResponse:
        final requestId = current.messageRequestId;
        if (requestId != null) {
          try {
            await _chatPermissionService.acceptRequest(requestId);
          } catch (e) {
            debugPrint('acceptRequest error: $e');
          }
        }
        chatPermission.value = ChatPermissionResult(
          permission: ChatPermission.allowed,
          messageRequestId: requestId,
        );
        return;
    }
  }

  Future<void> declineMessageRequest() async {
    final requestId = chatPermission.value.messageRequestId;
    if (requestId == null) return;
    try {
      await _chatPermissionService.declineRequest(requestId);
    } catch (e) {
      debugPrint('declineRequest error: $e');
    }
  }

  @override
  final ValueNotifier<bool> isAtBottomNotifier = ValueNotifier<bool>(true);
  bool get isUserAtBottom => isAtBottomNotifier.value;

  List<MessageModel> _pendingMessagesSnapshot = [];
  final ValueNotifier<int> pendingNewCountNotifier = ValueNotifier<int>(0);
  bool get hasPendingMessages => pendingNewCountNotifier.value > 0;
  void setUserAtBottom(bool isAtBottom) {
    isAtBottomNotifier.value = isAtBottom;
  }

  int _messagesStreamEpoch = 0;
  AppLifecycleState? _lastLifecycleState;

  void getMessagesStream({required String receiverId}) {
    final bool isSwitchingPeer =
        _activeReceiverId != null && _activeReceiverId != receiverId;
    if (isSwitchingPeer) {
      cachedMessages = [];
      _hasHydratedFromDisk = false;
    }
    _activeReceiverId = receiverId;
    _outgoingVisualSignature = null;
    _onOutgoingChanged();
    final int myEpoch = ++_messagesStreamEpoch;
    _messageSubscription?.cancel();
    _hasReceivedFirstStreamEvent = false;
    _protectedKeys = {};

    final conversationId = ChatHelper.buildConversationId(
      currentUserId,
      receiverId,
    );
    _messagesSnapshotKey = 'chat_messages_snapshot_$conversationId';

    if (!_hasHydratedFromDisk) {
      _hasHydratedFromDisk = true;
      final clearedAt = ChatClearStore.instance.clearedAtFor(receiverId);
      final diskMessages =
          _readMessagesSnapshot(_messagesSnapshotKey!)
              .where((m) => clearedAt == null || m.createdAt.isAfter(clearedAt))
              .toList();
      if (diskMessages.isNotEmpty) {
        for (var m in diskMessages) {
          if (m.reactions.isNotEmpty) {
            _reactionsCache[m.id] = Map<String, String>.from(m.reactions);
          }
        }

        final enrichedDiskMessages =
            diskMessages.map((m) {
              final reactions = _reactionsCache[m.id] ?? m.reactions;
              return m.copyWith(reactions: reactions);
            }).toList();

        final dedupedDiskMessages = _reconciler.dedupe(enrichedDiskMessages);

        cachedMessages = _overlayOutgoing(dedupedDiskMessages, conversationId);
        _registerBubbleKeys(dedupedDiskMessages);
        emit(MessagesSuccessLoaded(messages: dedupedDiskMessages));
      }
    }

    _protectedKeys =
        _outgoing
            .forConversation<MessageModel>(
              currentUserId,
              'single',
              conversationId,
            )
            .map(
              (o) => correlationKeyFor(
                id: o.payload.key.cid,
                clientMessageId: o.payload.key.cid,
              ),
            )
            .toSet();
    _protectedKeys.addAll(
      cachedMessages
          .map(
            (m) =>
                correlationKeyFor(id: m.id, clientMessageId: m.clientMessageId),
          )
          .toSet(),
    );

    _listenReactions(conversationId);

    _messageSubscription = _chatServices
        .getMessagesStream(senderId: currentUserId, receiverId: receiverId)
        .listen(
          (rawMessages) {
            if (myEpoch != _messagesStreamEpoch) return;

            final clearedAt = ChatClearStore.instance.clearedAtFor(receiverId);
            final messages =
                clearedAt == null
                    ? rawMessages
                    : rawMessages
                        .where((m) => m.createdAt.isAfter(clearedAt))
                        .toList();

            final enriched =
                messages.map((m) {
                  final reactions = _reactionsCache[m.id] ?? {};
                  return m.copyWith(reactions: reactions);
                }).toList();

            final reconciliation = _reconciler.applySnapshot(
              cachedMessages,
              snapshot: enriched,
              protectedKeys: _protectedKeys,
            );
            _protectedKeys = reconciliation.stillUnconfirmed;
            for (final m in enriched) {
              final cid = m.clientMessageId;
              if (cid == null) continue;
              _outgoing.confirmFromSource(
                OutgoingKey(currentUserId, 'single', conversationId, cid),
                m,
              );
            }

            final resolved = _overlayOutgoing(
              reconciliation.messages,
              conversationId,
            );
            _hasReceivedFirstStreamEvent = true;

            final existingIds = cachedMessages.map((m) => m.id).toSet();
            final newIds = resolved
                .map((m) => m.id)
                .toSet()
                .difference(existingIds);

            final bool hasOwnNewMessage = resolved.any(
              (m) => newIds.contains(m.id) && m.senderId == currentUserId,
            );
            final int otherNewCount =
                resolved
                    .where(
                      (m) =>
                          newIds.contains(m.id) && m.senderId != currentUserId,
                    )
                    .length;

            if (!isAtBottomNotifier.value &&
                otherNewCount > 0 &&
                !hasOwnNewMessage) {
              _pendingMessagesSnapshot = resolved;
              pendingNewCountNotifier.value = otherNewCount;
              unawaited(_handoffConfirmed(conversationId, enriched, resolved));
              return;
            }

            _registerBubbleKeys(resolved);

            cachedMessages = resolved;
            _pendingMessagesSnapshot = [];
            pendingNewCountNotifier.value = 0;
            emit(MessagesSuccessLoaded(messages: resolved));

            unawaited(_handoffConfirmed(conversationId, enriched, resolved));

            final latestServerTime =
                resolved.isNotEmpty ? resolved.first.createdAt : null;
            final hasUnreadIncoming = resolved.any(
              (m) => m.senderId == receiverId && !m.isRead,
            );
            if (isAtBottomNotifier.value) {
              if (hasUnreadIncoming ||
                  !SettingsRepository.instance.readReceipts) {
                unawaited(
                  markAsRead(
                    senderId: receiverId,
                    upToServerTime: latestServerTime,
                  ),
                );
              } else {
                chatsCubit?.resetChatUnreadCount(
                  receiverId,
                  upToServerTime: latestServerTime,
                );
              }
            }
            syncLatestChatPreview(receiverId);
          },
          onError: (e) {
            debugPrint('Messages stream error: $e');
          },
        );
  }

  void flushPendingMessages() {
    if (_pendingMessagesSnapshot.isEmpty) return;
    final conversationId = ChatHelper.buildConversationId(
      currentUserId,
      _activeReceiverId!,
    );
    cachedMessages = _overlayOutgoing(
      _pendingMessagesSnapshot
          .where((m) => !_canceledOutgoingCids.contains(m.clientMessageId))
          .toList(),
      conversationId,
    );
    _registerBubbleKeys(cachedMessages);
    _pendingMessagesSnapshot = [];
    pendingNewCountNotifier.value = 0;
    emit(MessagesSuccessLoaded(messages: cachedMessages));
    if (_activeReceiverId != null) {
      unawaited(markAsRead(senderId: _activeReceiverId!));
      syncLatestChatPreview(_activeReceiverId!);
    }
  }

  // Keyed by stable logical identity (clientMessageId when present, else
  // server id — see correlationKeyFor), NOT by the mutable `id` field.
  // `bubbleKeys` isn't currently wired into any ChatBubble's `key:` (it's
  // unused scaffolding as of this codebase snapshot), but keeping its
  // bookkeeping on the stable identity now avoids silently reintroducing
  // the same widget-remount-on-reconciliation bug this whole fix is about
  // the moment it does get wired up.
  void _registerBubbleKeys(List<MessageModel> messages) {
    final currentKeys =
        messages
            .map(
              (m) => correlationKeyFor(
                id: m.id,
                clientMessageId: m.clientMessageId,
              ),
            )
            .toSet();
    bubbleKeys.removeWhere((key, _) => !currentKeys.contains(key));
    for (final msg in messages) {
      final key = correlationKeyFor(
        id: msg.id,
        clientMessageId: msg.clientMessageId,
      );
      bubbleKeys.putIfAbsent(key, () => GlobalKey<ChatBubbleState>());
    }
  }

  List<MessageModel> _overlayOutgoing(
    List<MessageModel> source,
    String conversationId,
  ) {
    final clearedAt =
        _activeReceiverId == null
            ? null
            : ChatClearStore.instance.clearedAtFor(_activeReceiverId!);
    var result =
        source
            .where((m) => clearedAt == null || m.createdAt.isAfter(clearedAt))
            .toList();
    for (final op in _outgoing.forConversation<MessageModel>(
      currentUserId,
      'single',
      conversationId,
    )) {
      if (clearedAt != null &&
          !op.payload.optimistic.createdAt.isAfter(clearedAt)) {
        continue;
      }
      final message = op.confirmed ?? op.payload.optimistic;
      result = _reconciler.applyPointEvent(result, message);
    }
    return result;
  }

  Future<void> _handoffConfirmed(
    String conversationId,
    List<MessageModel> source,
    List<MessageModel> visible,
  ) async {
    await _snapshotCache.persistAndWait(
      'chat_messages_snapshot_$conversationId',
      visible
          .where((m) => m.clientMessageId == null || m.id != m.clientMessageId)
          .toList(),
    );
    for (final m in source) {
      final cid = m.clientMessageId;
      if (cid != null) {
        _outgoing.releaseDelivered(
          OutgoingKey(currentUserId, 'single', conversationId, cid),
        );
      }
    }
  }

  @override
  void _persistMessagesSnapshot(String key, List<MessageModel> messages) {
    _snapshotCache.persist(
      key,
      messages
          .where((m) => m.clientMessageId == null || m.id != m.clientMessageId)
          .toList(),
    );
  }

  List<MessageModel> _readMessagesSnapshot(String key) {
    return _snapshotCache.read(key);
  }

  String _buildChatListPreviewText({
    required String messageType,
    required String text,
    String? fileName,
    String? caption,
  }) {
    if (messageType == 'file' || messageType == 'document') {
      return (fileName != null && fileName.trim().isNotEmpty)
          ? fileName.trim()
          : text;
    }
    if (text.isNotEmpty) return text;
    return caption ?? '';
  }

  @override
  void syncLatestChatPreview(String receiverId) {
    final parent = chatsCubit;
    if (parent == null) return;
    if (cachedMessages.isEmpty) {
      unawaited(parent.getChats(isRefresh: true, silent: true));
      return;
    }

    final latest = cachedMessages.first;
    final existingChat = parent.cachedChats.firstWhereOrNull(
      (c) => c.id == receiverId,
    );
    final hasNewerReactionPreview =
        existingChat != null &&
        existingChat.lastMessageType == 'message_react' &&
        existingChat.lastMessageTime != null &&
        existingChat.lastMessageTime!.isAfter(latest.createdAt);

    if (hasNewerReactionPreview) return;

    parent.updateChatLastMessagePreview(
      otherUserId: receiverId,
      lastMessage: _buildChatListPreviewText(
        messageType: latest.messageType,
        text: latest.text,
        fileName: latest.fileName,
        caption: latest.caption,
      ),
      lastMessageType: latest.messageType,
      lastMessageTime: latest.createdAt,
      lastMessageIsMe: latest.senderId == currentUserId,
      lastMessageIsRead: latest.isRead,
      unreadCount: isAtBottomNotifier.value ? 0 : null,
    );
  }

  void onChatOpened(String receiverId) {
    chatsCubit?.setActiveChatPeerId(receiverId);
    unawaited(markAsRead(senderId: receiverId));
  }

  void onChatClosed(String receiverId) {
    unawaited(markAsRead(senderId: receiverId));
    chatsCubit?.setActiveChatPeerId(null);
  }

  Future<void> markAsRead({
    required String senderId,
    DateTime? upToServerTime,
  }) async {
    final effectiveServerTime =
        upToServerTime ??
        (cachedMessages.isNotEmpty ? cachedMessages.first.createdAt : null);

    chatsCubit?.resetChatUnreadCount(
      senderId,
      upToServerTime: effectiveServerTime,
    );

    chatsCubit?.beginMarkPeerRead(
      senderId,
      upToServerTime: effectiveServerTime,
    );
    try {
      if (SettingsRepository.instance.readReceipts) {
        await _chatServices.markMessagesAsRead(
          senderId: senderId,
          currentUserId: currentUserId,
        );
      }
    } catch (e) {
      debugPrint('error updating read receipts: $e');
      if (!isClosed) {
        emit(MessagesError(SupabaseErrorMapper.toUserMessage(e)));
      }
    }
    try {
      await _chatServices.markChatSeen(senderId);
    } catch (e) {
      debugPrint('error recording chat read cursor: $e');
    } finally {
      chatsCubit?.endMarkPeerRead(senderId);
    }
  }

  final Map<String, double> uploadProgressMap = {};
  final Map<String, ValueNotifier<double>> uploadProgressNotifiers = {};

  ValueNotifier<double> progressNotifierFor(String messageId) {
    return uploadProgressNotifiers.putIfAbsent(
      messageId,
      () => ValueNotifier<double>(0),
    );
  }

  void _disposeProgressNotifier(String messageId) {
    uploadProgressNotifiers.remove(messageId)?.dispose();
  }

  Future<void> sendMessage({
    required String receiverId,
    required String messageText,
    String messageType = 'text',
    File? imageFile,
    File? videoFile,
    File? voiceFile,
    int? durationSeconds,
    File? documentFile,
    String? fileName,
    int? fileSizeBytes,
    String? remoteImageUrl,
    String? caption,
    MessageModel? replyTo,
    String? forwardedFromUserId,
    String? forwardedFromUserName,
    String? forwardedFromUserAvatar,
  }) async {
    if (blockStatus.value.isBlocked) return;

    if (messageText.trim().isEmpty &&
        imageFile == null &&
        videoFile == null &&
        voiceFile == null &&
        documentFile == null &&
        remoteImageUrl == null) {
      return;
    }
    await _ensureAllowedToSend(receiverId);
    if (isClosed) return;

    // The CID is generated once, here, and used as both the optimistic
    // message's `id` (until the server id is known) and its permanent
    // `clientMessageId` (sent to the server, kept forever). This replaces
    // the old `'temp_${DateTime.now().millisecondsSinceEpoch}'` scheme,
    // which could collide between two messages sent within the same
    // millisecond.
    final tempId = const Uuid().v4();
    final optimisticMessage = MessageModel(
      id: tempId,
      clientMessageId: tempId,
      senderId: currentUserId,
      receiverId: receiverId,
      text: messageText,
      messageType: messageType,
      createdAt: DateTime.now(),
      isRead: false,
      imageUrl: remoteImageUrl ?? imageFile?.path,
      videoUrl: videoFile?.path,
      voiceUrl: voiceFile?.path,
      durationSeconds: durationSeconds,
      caption: caption,
      fileName: fileName,
      fileUrl: documentFile?.path,
      fileSizeBytes: fileSizeBytes,
      replyToMessageId: replyTo?.id,
      replyToText:
          (replyTo?.text != null && replyTo!.text.isNotEmpty)
              ? replyTo.text
              : replyTo?.caption,
      replyToMessageType: replyTo?.messageType,
      replyToSenderId: replyTo?.senderId,
      replyToMediaUrl: MessageModel.replyMediaUrlFrom(replyTo),
      forwardedFromUserId: forwardedFromUserId,
      forwardedFromUserName: forwardedFromUserName,
      forwardedFromUserAvatar: forwardedFromUserAvatar,
      replyToStoryId: replyTo?.replyToStoryId,
      replyToStoryAuthorId: replyTo?.replyToStoryAuthorId,
      replyToStoryType: replyTo?.replyToStoryType,
      replyToStoryMediaUrl: replyTo?.replyToStoryMediaUrl,
      replyToStoryText: replyTo?.replyToStoryText,
      replyToStoryBgColor: replyTo?.replyToStoryBgColor,
      replyToStoryDurationSeconds: replyTo?.replyToStoryDurationSeconds,
    );

    _outgoing.enqueue(
      OutgoingPayload<MessageModel>(
        key: OutgoingKey(
          currentUserId,
          'single',
          ChatHelper.buildConversationId(currentUserId, receiverId),
          tempId,
        ),
        optimistic: optimisticMessage,
        text: messageText,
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
        reply: replyTo,
        forwardedFromUserId: forwardedFromUserId,
        forwardedFromUserName: forwardedFromUserName,
        forwardedFromUserAvatar: forwardedFromUserAvatar,
        receiverId: receiverId,
        senderName: effectiveCurrentUserName,
        senderAvatar: effectiveSenderImageUrl,
      ),
      SingleOutgoingAdapter(
        _chatServices,
        _mediaCacheRepository,
        _audioCompressionService,
      ),
    );
    cachedMessages = _reconciler.applyOptimistic(
      cachedMessages,
      optimisticMessage,
    );
    _protectedKeys.add(correlationKeyFor(id: tempId, clientMessageId: tempId));
    emit(MessagesSending(messages: cachedMessages));
    chatsCubit?.updateChatLastMessagePreview(
      otherUserId: receiverId,
      lastMessage: _buildChatListPreviewText(
        messageType: messageType,
        text: messageText,
        fileName: fileName,
        caption: caption,
      ),
      lastMessageType: messageType,
      lastMessageTime: optimisticMessage.createdAt,
      lastMessageIsMe: true,
      lastMessageIsRead: false,
      unreadCount: 0,
    );
  }

  Future<void> editMessage({
    required String messageId,
    required String newText,
  }) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;

    final target = cachedMessages.firstWhereOrNull((m) => m.id == messageId);
    if (target == null) return;

    final isCaptionEdit =
        target.messageType == 'image' || target.messageType == 'video';

    cachedMessages = _reconciler.applyFieldUpdate(cachedMessages, (m) {
      if (m.id != messageId) return m;
      return isCaptionEdit
          ? m.copyWith(caption: trimmed, isEdited: true)
          : m.copyWith(text: trimmed, isEdited: true);
    });
    emit(MessagesSuccessLoaded(messages: cachedMessages));
    if (_activeReceiverId != null) {
      syncLatestChatPreview(_activeReceiverId!);
    }

    try {
      await _chatServices.editMessage(
        messageId: messageId,
        newText: trimmed,
        isCaptionEdit: isCaptionEdit,
      );
    } catch (e) {
      debugPrint('Error editing message: $e');
    }
  }

  String _resolvedCurrentUserName = '';
  String _resolvedSenderImageUrl = '';

  String get effectiveCurrentUserName =>
      _resolvedCurrentUserName.isNotEmpty
          ? _resolvedCurrentUserName
          : currentUserName;

  String? get effectiveSenderImageUrl =>
      _resolvedSenderImageUrl.isNotEmpty
          ? _resolvedSenderImageUrl
          : senderImageUrl;

  Future<void> loadCurrentUserInfo() async {
    try {
      final info = await _chatServices.getCurrentUserInfo(currentUserId);
      _resolvedCurrentUserName = info['name'] ?? currentUserName;
      _resolvedSenderImageUrl = info['imageUrl'] ?? senderImageUrl ?? '';
    } catch (e) {
      debugPrint('[ChatDetailsCubit] failed to load current user info: $e');
    }
  }

  @override
  void cancelUpload(String tempId) {
    final receiverId = _activeReceiverId;
    if (receiverId == null) return;
    final key = OutgoingKey(
      currentUserId,
      'single',
      ChatHelper.buildConversationId(currentUserId, receiverId),
      tempId,
    );
    final committing =
        _outgoing.find<MessageModel>(key)?.phase == OutgoingPhase.committing;
    _outgoing.cancel(key);
    if (committing) return;
    _canceledOutgoingCids.add(tempId);
    cachedMessages = _reconciler.applyRemoval(
      cachedMessages,
      id: tempId,
      clientMessageId: tempId,
    );
    _protectedKeys.remove(
      correlationKeyFor(id: tempId, clientMessageId: tempId),
    );
    if (!isClosed) emit(MessagesSuccessLoaded(messages: cachedMessages));
  }

  OutgoingPhase? outgoingPhaseFor(String cid) {
    final peer = _activeReceiverId;
    if (peer == null) return null;
    return _outgoing
        .find<MessageModel>(
          OutgoingKey(
            currentUserId,
            'single',
            ChatHelper.buildConversationId(currentUserId, peer),
            cid,
          ),
        )
        ?.phase;
  }

  void retryMessage(String cid) {
    final peer = _activeReceiverId;
    if (peer == null) return;
    _outgoing.retry(
      OutgoingKey(
        currentUserId,
        'single',
        ChatHelper.buildConversationId(currentUserId, peer),
        cid,
      ),
    );
  }

  void discardConfirmedOutgoing(String cid) {
    final peer = _activeReceiverId;
    if (peer == null) return;
    _outgoing.discardConfirmed(
      OutgoingKey(
        currentUserId,
        'single',
        ChatHelper.buildConversationId(currentUserId, peer),
        cid,
      ),
    );
  }

  void setReplyMessage(MessageModel message) {
    replyToMessage.value = message;
  }

  void cancelReply() {
    replyToMessage.value = null;
  }

  int? findMessageIndex(String messageId) {
    final index = cachedMessages.indexWhere((m) => m.id == messageId);
    return index == -1 ? null : index;
  }

  final ValueNotifier<String?> highlightedMessageId = ValueNotifier(null);

  Future<void> scrollToMessage({
    required String messageId,
    required ItemScrollController itemScrollController,
  }) async {
    final index = cachedMessages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    await itemScrollController.scrollTo(
      index: index,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
      alignment: 0.3,
    );

    highlightedMessageId.value = messageId;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!isClosed) highlightedMessageId.value = null;
    });
  }

  Future<void> deleteMessage({
    required String messageId,
    required String receiverId,
  }) async {
    if (outgoingPhaseFor(messageId) != null) {
      cancelUpload(messageId);
      return;
    }
    final target = cachedMessages.firstWhereOrNull((m) => m.id == messageId);
    final cid = target?.clientMessageId;
    if (cid != null) discardConfirmedOutgoing(cid);
    try {
      await _chatServices.deleteMessage(messageId: messageId);
      unawaited(chatsCubit?.getChats(isRefresh: true, silent: true));
    } catch (e) {
      debugPrint('error deleting message: $e');
      emit(MessagesError(SupabaseErrorMapper.toUserMessage(e)));
    }
  }

  @override
  Future<void> close() async {
    _outgoing.removeListener(_onOutgoingChanged);
    WidgetsBinding.instance.removeObserver(this);
    _blockStatusSubscription?.cancel();
    _muteStatusSubscription?.cancel();
    _messageSubscription?.cancel();
    await super.close();
    chatPermission.dispose();
    blockStatus.dispose();
    muteStatus.dispose();
    replyToMessage.dispose();
    highlightedMessageId.dispose();
    searchController.dispose();
    for (final notifier in uploadProgressNotifiers.values) {
      notifier.dispose();
    }
    isAtBottomNotifier.dispose();
    pendingNewCountNotifier.dispose();
  }
}
