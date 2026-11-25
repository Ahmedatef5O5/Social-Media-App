import '../../../core/chat_shared/controllers/voice_playback_controller.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:social_media_app/core/chat_shared/widgets/chat_search_app_bar.dart';
import 'package:social_media_app/core/themes/background_theme_widget.dart';
import 'package:social_media_app/features/chat_forwarding/models/forward_target_selection.dart';
import 'package:social_media_app/features/chat_forwarding/models/forwardable_message.dart';
import 'package:social_media_app/features/chat_forwarding/services/forward_service.dart';
import 'package:social_media_app/features/chat_forwarding/views/forward_target_picker_view.dart';
import 'package:social_media_app/features/single_chats/cubits/chat_details_cubit/chat_details_cubit.dart';
import 'package:social_media_app/features/single_chats/models/chat_block_status.dart';
import 'package:social_media_app/features/single_chats/models/chat_user_model.dart';
import 'package:social_media_app/features/single_chats/models/message_model.dart';
import 'package:social_media_app/features/single_chats/services/chat_services.dart';
import 'package:social_media_app/features/single_chats/widgets/messages_list_view.dart';
import 'package:social_media_app/features/single_chats/widgets/receiver_details_header_section.dart';
import '../../../core/chat_shared/views/message_info_view.dart';
import '../../../core/chat_shared/widgets/message_selection_header_bar.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/active_screen_tracker.dart';
import '../../../core/share_intent/models/incoming_share_payload.dart';
import '../../../core/themes/app_colors.dart';
import '../../../core/toast/app_toast.dart';
import '../../ai_chat/views/ai_chat_view.dart';
import '../../group_chats/cubits/group_list_cubit/group_list_cubit.dart';
import '../cubits/chats_cubit/chats_cubit.dart';
import '../helpers/blocked_single_chat_bar_widget.dart';
import '../services/chat_permission_service.dart';
import '../widgets/deleted_account_chat_bar.dart';
import '../widgets/text_input_area_section.dart';
import 'media_preview_screen.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';

class ChatDetailsView extends StatefulWidget {
  final ChatUserModel receiverUser;
  final IncomingSharePayload? incomingShare;

  const ChatDetailsView({
    super.key,
    required this.receiverUser,
    this.incomingShare,
  });

  @override
  State<ChatDetailsView> createState() => _ChatDetailsViewState();
}

class _ChatDetailsViewState extends State<ChatDetailsView>
    with WidgetsBindingObserver, RouteAware {
  late final TextEditingController _messageController;
  late final ChatDetailsCubit _chatCubit;

  MessageModel? _replyTo;

  final ValueNotifier<bool> _showScrollButtonNotifier = ValueNotifier(false);

  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();

  late final String _receiverId;

  MessageModel? _editingMessage;

  final TextEditingController _searchTextController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _receiverId = widget.receiverUser.id;
    _messageController = TextEditingController();

    WidgetsBinding.instance.addObserver(this);
    ActiveScreenTracker.setActiveChatReceiver(_receiverId);
    NotificationService.instance.cancelNotificationsForSender(_receiverId);

    _itemPositionsListener.itemPositions.addListener(_scrollListener);

    _chatCubit = context.read<ChatDetailsCubit>();
    _chatCubit.onChatOpened(_receiverId);
    _chatCubit.resolveChatPermission(_receiverId);
    _chatCubit.watchMuteStatus(_receiverId);
    _chatCubit.watchBlockStatus(_receiverId);
    _chatCubit.getMessagesStream(receiverId: _receiverId);
    _chatCubit.watchReceiverAction(_receiverId);
    _chatCubit.searchController.currentIndex.addListener(_onSearchMatchChanged);
    _chatCubit.searchController.isActive.addListener(_onSearchActiveChanged);
    if (widget.incomingShare != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyIncomingShare(widget.incomingShare!);
      });
    }
  }

  void _applyIncomingShare(IncomingSharePayload payload) {
    switch (payload.kind) {
      case IncomingShareKind.text:
        _messageController.text = payload.text ?? '';
        break;

      case IncomingShareKind.image:
      case IncomingShareKind.video:
        final file = File(payload.files.first.path);
        final type =
            payload.kind == IncomingShareKind.image ? 'image' : 'video';

        Navigator.of(context).push(
          MaterialPageRoute(
            builder:
                (_) => BlocProvider.value(
                  value: _chatCubit,
                  child: MediaPreviewScreen(
                    file: file,
                    type: type,
                    onSend:
                        (caption, sendFile, durationSeconds) =>
                            _chatCubit.sendMessage(
                              receiverId: _receiverId,
                              messageText: '',
                              messageType: type,
                              imageFile: type == 'image' ? sendFile : null,
                              videoFile: type == 'video' ? sendFile : null,
                              fileSizeBytes: sendFile.lengthSync(),
                              durationSeconds:
                                  type == 'video' ? durationSeconds : null,
                              caption: caption,
                            ),
                  ),
                ),
          ),
        );
        break;

      case IncomingShareKind.document:
        final file = File(payload.files.first.path);

        _chatCubit.sendMessage(
          receiverId: _receiverId,
          messageText: '',
          messageType: 'file',
          documentFile: file,
          fileName: file.path.split('/').last,
          fileSizeBytes: file.lengthSync(),
        );

        AppToast.success(context.l10n.fileSent);
        break;

      case IncomingShareKind.unsupported:
        break;
    }
  }

  void _onSearchMatchChanged() {
    final id = _chatCubit.searchController.currentMatchId;
    if (id == null || !_itemScrollController.isAttached) return;
    _chatCubit.scrollToMessage(
      messageId: id,
      itemScrollController: _itemScrollController,
    );
  }

  void _onSearchActiveChanged() {
    if (!_chatCubit.searchController.isActive.value) {
      _searchTextController.clear();
    }
  }

  void _exitSearch() {
    _chatCubit.searchController.deactivate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPop() {
    if (!_chatCubit.isClosed) {
      _chatCubit.onChatClosed(_receiverId);
    } else {
      _chatCubit.chatsCubit?.setActiveChatPeerId(null);
    }
  }

  @override
  void didPopNext() {
    if (_isAtBottom() && !_chatCubit.isClosed) {
      _chatCubit.markAsRead(senderId: _receiverId);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || _chatCubit.isClosed) return;
    if (state == AppLifecycleState.resumed) {
      if (_isAtBottom()) {
        _chatCubit.markAsRead(senderId: _receiverId);
      }
    }
  }

  int? _lastMinIndex;
  double? _lastLeadingEdge;
  // ignore: unused_field
  bool _isCurrentlyAtBottom = true;

  static const double _bottomEdgeTolerance = 0.05;

  bool _computeIsAtBottom(Iterable<ItemPosition> positions) {
    if (positions.isEmpty) return true;
    final minPosition = positions.reduce((a, b) => a.index < b.index ? a : b);
    return minPosition.index == 0 &&
        minPosition.itemLeadingEdge >= -_bottomEdgeTolerance;
  }

  void _scrollListener() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) return;

    final minPosition = positions.reduce((a, b) => a.index < b.index ? a : b);
    final int minIndex = minPosition.index;
    final double leadingEdge = minPosition.itemLeadingEdge;

    final bool isAtBottom = _computeIsAtBottom(positions);

    if (isAtBottom) {
      _isCurrentlyAtBottom = true;
      _showScrollButtonNotifier.value = false;
      if (!_chatCubit.isClosed) {
        _chatCubit.setUserAtBottom(true);
        _chatCubit.flushPendingMessages();
        _chatCubit.markAsRead(senderId: _receiverId);
      }
      _lastMinIndex = minIndex;
      _lastLeadingEdge = leadingEdge;
      return;
    }

    _isCurrentlyAtBottom = false;
    if (!_chatCubit.isClosed) {
      _chatCubit.setUserAtBottom(false);
    }

    if (_lastMinIndex == null || _lastLeadingEdge == null) {
      _lastMinIndex = minIndex;
      _lastLeadingEdge = leadingEdge;
      return;
    }

    bool goingTowardNewer = false;
    bool goingTowardOlder = false;

    if (minIndex < _lastMinIndex!) {
      goingTowardNewer = true;
    } else if (minIndex > _lastMinIndex!) {
      goingTowardOlder = true;
    } else {
      if (leadingEdge > _lastLeadingEdge! + 0.01) {
        goingTowardNewer = true;
      } else if (leadingEdge < _lastLeadingEdge! - 0.01) {
        goingTowardOlder = true;
      }
    }

    if (goingTowardNewer) {
      _showScrollButtonNotifier.value = true;
    } else if (goingTowardOlder) {
      if (_chatCubit.pendingNewCountNotifier.value == 0) {
        _showScrollButtonNotifier.value = false;
      }
    }

    _lastMinIndex = minIndex;
    _lastLeadingEdge = leadingEdge;
  }

  bool _isAtBottom() =>
      _computeIsAtBottom(_itemPositionsListener.itemPositions.value);

  void _scrollToBottom() {
    if (_itemScrollController.isAttached) {
      _itemScrollController
          .scrollTo(
            index: 0,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (mounted) {
              _chatCubit.flushPendingMessages();
              _showScrollButtonNotifier.value = false;
              _lastMinIndex = 0;
              _lastLeadingEdge = null;
              _isCurrentlyAtBottom = true;
            }
          });
    }
  }

  @override
  void dispose() {
    VoicePlaybackController.instance.clearCache();
    _itemPositionsListener.itemPositions.removeListener(_scrollListener);
    WidgetsBinding.instance.removeObserver(this);
    routeObserver.unsubscribe(this);

    ActiveScreenTracker.setActiveChatReceiver(null);
    _chatCubit.chatsCubit?.setActiveChatPeerId(null);
    _messageController.dispose();
    _showScrollButtonNotifier.dispose();
    if (!_chatCubit.isClosed) {
      _chatCubit.clearSelection();
      _chatCubit.searchController.currentIndex.removeListener(
        _onSearchMatchChanged,
      );
      _chatCubit.searchController.isActive.removeListener(
        _onSearchActiveChanged,
      );
    }
    _searchTextController.dispose();
    _searchFocusNode.dispose();

    super.dispose();
  }

  bool _canCopySelectedMessage(List<MessageModel> selected) =>
      selected.length == 1 && selected.first.messageType == 'text';

  Future<void> _copySelectedMessage(List<MessageModel> selected) async {
    if (selected.length != 1) return;
    await Clipboard.setData(ClipboardData(text: selected.first.text));
    if (mounted) AppToast.success(context.l10n.copiedToClipboard);
    _chatCubit.clearSelection();
  }

  void _showBulkDeleteMenu(BuildContext context, ChatDetailsCubit cubit) {
    final canDeleteForEveryone = cubit.canDeleteSelectedForEveryone;
    final count = cubit.selectedMessageIds.value.length;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder:
          (ctx) => Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),

            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.l10n.deleteNMessages(count),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(context.l10n.deleteForMe),
                    onTap: () {
                      Navigator.pop(ctx);
                      cubit.deleteSelectedForMe();
                    },
                  ),
                  if (canDeleteForEveryone)
                    ListTile(
                      leading: const Icon(Icons.delete_outline),
                      title: Text(
                        context.l10n.deleteForEveryone,
                        style: Theme.of(
                          context,
                        ).textTheme.titleMedium!.copyWith(color: Colors.red),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        cubit.deleteSelectedForEveryone();
                      },
                    ),
                ],
              ),
            ),
          ),
    );
  }

  void _showComingSoon(BuildContext context, String feature) {
    AppToast.info(context.l10n.isComingSoon(feature));
  }

  void _openMessageInfo(BuildContext context) {
    final selected = _chatCubit.selectedMessages;
    if (selected.length != 1) return;
    final message = selected.first;
    _chatCubit.clearSelection();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => MessageInfoView(
              args: MessageInfoArgs.fromSingleChat(
                message: message,
                receiverUser: widget.receiverUser,
                currentUserId: _chatCubit.currentUserId,
                currentUserName: _chatCubit.currentUserName,
                currentUserAvatar: _chatCubit.senderImageUrl,
              ),
            ),
      ),
    );
  }

  Future<void> _openForwardPicker(
    BuildContext context, {
    required int messageCount,
  }) async {
    final result = await Navigator.of(context).push<ForwardTargetSelection>(
      MaterialPageRoute(
        builder: (_) => ForwardTargetPickerView(messageCount: messageCount),
      ),
    );
    if (result == null || result.isEmpty) return;

    final selectedMessages = _chatCubit.selectedMessages;
    final currentUserId = _chatCubit.currentUserId;
    _chatCubit.clearSelection();

    if (result.toAi) {
      if (selectedMessages.length == 1) {
        final msg = selectedMessages.first;

        if (msg.messageType == 'image' && (msg.imageUrl?.isNotEmpty ?? false)) {
          if (context.mounted) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder:
                    (_) => AiChatView(
                      initialDraftImageRemoteUrl: msg.imageUrl,
                      initialDraftImageCaption: msg.caption,
                    ),
              ),
            );
          }
          return;
        }

        if (msg.messageType == 'file' && (msg.fileUrl?.isNotEmpty ?? false)) {
          if (context.mounted) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder:
                    (_) => AiChatView(
                      initialDraftFileRemoteUrl: msg.fileUrl,
                      initialDraftFileName: msg.fileName,
                      initialDraftFileCaption: msg.caption,
                    ),
              ),
            );
          }
          return;
        }
      }

      final draftText = selectedMessages
          .map((m) => m.text.trim())
          .where((t) => t.isNotEmpty)
          .join('\n\n');

      if (draftText.isEmpty) {
        if (context.mounted) {
          AppToast.info(context.l10n.syncraCantReadMedia);
        }
        return;
      }
      if (context.mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AiChatView(initialDraftText: draftText),
          ),
        );
      }
      return;
    }

    String currentUserName = context.l10n.you;
    String? currentUserAvatar;
    try {
      final currentUserInfo = await ChatServices().getCurrentUserInfo(
        currentUserId,
      );
      currentUserName = currentUserInfo['name'] ?? 'You';
      currentUserAvatar = currentUserInfo['imageUrl'];
    } catch (_) {
      // Falls back to 'You' / no avatar — see fix note above.
    }

    final forwardableMessages =
        selectedMessages
            .map(
              (m) => ForwardableMessage.fromSingleChatMessage(
                m,
                currentUserId: currentUserId,
                currentUserName: currentUserName,
                currentUserAvatar: currentUserAvatar,
                otherUserName: widget.receiverUser.name,
                otherUserAvatar: widget.receiverUser.imageUrl,
              ),
            )
            .toList();

    try {
      await ForwardService().forwardMessages(
        messages: forwardableMessages,
        targets: result,
        currentUserId: currentUserId,
      );
      if (context.mounted) {
        AppToast.info(context.l10n.forwardedToChatS(result.length));
        Future.delayed(const Duration(milliseconds: 400), () {
          if (context.mounted) {
            context.read<ChatsCubit>().getChats(isRefresh: true);
            context.read<GroupListCubit>().loadGroups(isRefresh: true);
          }
        });
      }
    } catch (e) {
      if (context.mounted) AppToast.info(context.l10n.failedToForwardTry);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundThemeWidget(
      child: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: AppColors.transparent,
          body: Column(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _chatCubit.searchController.isActive,
                builder: (context, isSearching, _) {
                  if (isSearching) {
                    return ValueListenableBuilder<List<String>>(
                      valueListenable: _chatCubit.searchController.matchIds,
                      builder: (context, matches, __) {
                        return ChatSearchAppBar(
                          controller: _searchTextController,
                          focusNode: _searchFocusNode,
                          onChanged:
                              (q) => _chatCubit.searchController.updateQuery(q),
                          counterTextNotifier:
                              _chatCubit.searchController.counterTextNotifier,
                          hasMatches: matches.isNotEmpty,
                          onPrevious:
                              () => _chatCubit.searchController.previousMatch(),
                          onNext: () => _chatCubit.searchController.nextMatch(),
                          onClose: _exitSearch,
                        );
                      },
                    );
                  }

                  return ValueListenableBuilder<Set<String>>(
                    valueListenable: _chatCubit.selectedMessageIds,
                    builder: (context, selectedIds, _) {
                      if (selectedIds.isEmpty) {
                        return ReceiverDetailsHeaderSection(
                          receiverUser: widget.receiverUser,
                          itemScrollController: _itemScrollController,
                        );
                      }
                      return ValueListenableBuilder<bool>(
                        valueListenable:
                            _chatCubit.starController.isSelectedStarred,
                        builder: (context, isStarred, __) {
                          return MessageSelectionHeaderBar(
                            selectedCount: selectedIds.length,
                            onCancel: _chatCubit.clearSelection,
                            showStar: selectedIds.length == 1,
                            isStarred: isStarred,
                            onStarToggle: _chatCubit.toggleStarSelected,
                            onInfoTap: () => _openMessageInfo(context),
                            onForwardTap:
                                () => _openForwardPicker(
                                  context,
                                  messageCount: selectedIds.length,
                                ),
                            showCopy: _canCopySelectedMessage(
                              _chatCubit.selectedMessages,
                            ),
                            onCopyTap:
                                () => _copySelectedMessage(
                                  _chatCubit.selectedMessages,
                                ),
                            onDeleteTap:
                                () => _showBulkDeleteMenu(context, _chatCubit),
                          );
                        },
                      );
                    },
                  );
                },
              ),
              Expanded(
                child: MessagesListView(
                  receiverUser: widget.receiverUser,
                  itemScrollController: _itemScrollController,
                  itemPositionsListener: _itemPositionsListener,
                  onReply: (msg) {
                    if (mounted) {
                      setState(() {
                        _replyTo = msg;
                        if (_editingMessage != null) {
                          _editingMessage = null;
                          _messageController.clear();
                        }
                      });
                      if (_chatCubit.searchController.isActive.value) {
                        _exitSearch();
                      }
                    }
                  },
                  onEdit: (msg) {
                    setState(() {
                      _editingMessage = msg;
                      _replyTo = null;
                      _messageController.text = msg.caption ?? msg.text;
                      _messageController.selection = TextSelection.collapsed(
                        offset: _messageController.text.length,
                      );
                    });
                  },
                  showScrollButtonNotifier: _showScrollButtonNotifier,
                  scrollToBottom: _scrollToBottom,
                ),
              ),

              if (widget.receiverUser.isDeleted)
                const DeletedAccountChatBar()
              else
                ValueListenableBuilder<ChatBlockStatus>(
                  valueListenable: _chatCubit.blockStatus,
                  builder: (context, status, _) {
                    if (status.isBlocked) {
                      return BlockedSingleChatBarWidget(
                        widget: widget,
                        chatCubit: _chatCubit,
                        receiverId: _receiverId,
                        context: context,
                        status: status,
                      );
                    }
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ValueListenableBuilder<ChatPermissionResult>(
                          valueListenable: _chatCubit.chatPermission,
                          builder: (context, result, _) {
                            if (result.permission == ChatPermission.allowed) {
                              return const SizedBox.shrink();
                            }
                            final isAwaitingMe =
                                result.permission ==
                                ChatPermission.awaitingMyResponse;
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              color:
                                  Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isAwaitingMe
                                        ? context.l10n.sentYouAMessage(
                                          widget.receiverUser,
                                        )
                                        : context.l10n.youAreNotFriends,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  if (isAwaitingMe) ...[
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: () async {
                                          await _chatCubit
                                              .declineMessageRequest();
                                          if (context.mounted) {
                                            Navigator.of(context).pop();
                                          }
                                        },
                                        child: Text(context.l10n.decline),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                        TextInputAreaSection(
                          receiverUser: widget.receiverUser,
                          messageController: _messageController,
                          replyTo: _replyTo,
                          editingMessage: _editingMessage,
                          onCancelReply: () {
                            if (mounted) setState(() => _replyTo = null);
                          },
                          onEditCancelled: () {
                            if (mounted) {
                              setState(() => _editingMessage = null);
                              _messageController.clear();
                            }
                          },
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
