part of 'group_details_cubit.dart';

mixin GroupMessagesStreamMixin on Cubit<GroupDetailsState> {
  GroupChatServices get _services;
  GroupModel get group;
  GroupListCubit get groupListCubit;
  List<GroupMessageModel> get cachedMessages;
  set cachedMessages(List<GroupMessageModel> value);
  ValueNotifier<bool> get isAtBottomNotifier;
  Map<String, List<MentionRef>> get _mentionsCache;
  Map<String, Map<String, String>> get _reactionsCache;
  bool _isFirstLoad = true;
  bool _hasReceivedFirstStreamEvent = false;
  GroupPresenceSnapshot _presence = GroupPresenceSnapshot.empty;
  final ValueNotifier<GroupPresenceSnapshot> presenceNotifier = ValueNotifier(
    GroupPresenceSnapshot.empty,
  );
  final ValueNotifier<GroupPresenceSnapshot> listVisiblePresenceNotifier =
      ValueNotifier(GroupPresenceSnapshot.empty);

  List<GroupMessageModel> _pendingMessagesSnapshot = [];
  final ValueNotifier<int> pendingNewCountNotifier = ValueNotifier<int>(0);
  bool get hasPendingMessages => pendingNewCountNotifier.value > 0;

  Timer? _recordingHeartbeat;
  bool _isRecordingActionActive = false;
  String? get _messagesSnapshotKey;
  String get currentUserId;
  bool get isMember;
  set isMember(bool value);
  GroupWhoCanSend get whoCanSend;
  set whoCanSend(GroupWhoCanSend value);
  GroupMemberRole? get myRole;
  set myRole(GroupMemberRole? value);
  bool get canSendMessages;
  void _handleSendPermissionChange();

  void _emitLoaded({bool force = false});
  Future<void> markRead();

  StreamSubscription? _messagesSubscription;
  StreamSubscription? _readReceiptsSubscription;
  StreamSubscription? _typingSubscription;
  StreamSubscription? _membershipSubscription;
  StreamSubscription? _policySubscription;
  Timer? _typingDebounce;

  /// Live `groups` row: the owner flipping who_can_send locks / unlocks the
  /// input bar and call buttons on every open device.
  void _listenGroupPolicy() {
    _policySubscription?.cancel();
    _policySubscription = SupabaseProvider.client
        .from(SupabaseConstants.groups)
        .stream(primaryKey: ['id'])
        .eq(GroupColumns.id, group.id)
        .listen(
          (rows) {
            if (rows.isEmpty) return;
            final row = rows.first;
            final nextSend = GroupWhoCanSend.fromDb(
              row[GroupColumns.whoCanSend] as String?,
            );
            if (nextSend == whoCanSend) return;
            whoCanSend = nextSend;
            groupListCubit.applyGroupPolicyInState(
              groupId: group.id,
              whoCanSend: nextSend,
              whoCanPost: GroupWhoCanPost.fromDb(
                row[GroupColumns.whoCanPost] as String?,
              ),
              privacy: GroupPrivacy.fromDb(
                row[GroupColumns.privacy] as String?,
              ),
            );
            _handleSendPermissionChange();
            _emitLoaded(force: true);
          },
          onError: (error) {
            debugPrint('[GroupPolicyStream] transient disconnect: $error');
          },
        );
  }

  void _listenMembership() {
    _membershipSubscription?.cancel();
    _membershipSubscription = SupabaseProvider.client
        .from(SupabaseConstants.groupMembers)
        .stream(primaryKey: ['id'])
        .eq(GroupMemberColumns.groupId, group.id)
        .listen(
          (data) {
            final myRow = data.firstWhere(
              (row) => row[GroupMemberColumns.userId] == currentUserId,
              orElse: () => <String, dynamic>{},
            );

            final bool newIsMember =
                myRow.isNotEmpty &&
                myRow[GroupMemberColumns.membershipStatus] == 'active';

            final lastStateIsMember =
                state is GroupDetailsLoaded
                    ? (state as GroupDetailsLoaded).isMember
                    : null;

            // Promote / demote while the chat is open.
            final newRole =
                myRow.isEmpty
                    ? null
                    : GroupModel.roleFromDb(
                      myRow[GroupMemberColumns.role] as String?,
                    );
            final roleChanged =
                newIsMember && newRole != null && newRole != myRole;
            if (roleChanged) {
              myRole = newRole;
              GroupRoleResolver.invalidate(group.id);
              groupListCubit.applyMyRoleInState(group.id, newRole);
            }

            if (lastStateIsMember == newIsMember) {
              if (roleChanged) {
                _handleSendPermissionChange();
                _emitLoaded(force: true);
              }
              return;
            }

            isMember = newIsMember;
            _emitLoaded(force: true);

            groupListCubit.updateGroupMembership(group.id, newIsMember);

            if (!newIsMember) {
              _messagesSubscription?.cancel();
              _messagesSubscription = null;
              _readReceiptsSubscription?.cancel();
              _readReceiptsSubscription = null;
              _typingSubscription?.cancel();
              _typingSubscription = null;
            } else {
              _listenMessages();
              _listenReadReceipts();
              _listenPresence();
            }
          },
          onError: (error) {
            debugPrint('[GroupMembershipStream] transient disconnect: $error');
          },
        );
  }

  void _listenMessages() {
    _messagesSubscription?.cancel();
    if (!isMember) return;

    _hasReceivedFirstStreamEvent = false;
    final int myEpoch = ++(this as GroupDetailsCubit)._messagesEpoch;
    (this as GroupDetailsCubit)._protectedKeys =
        cachedMessages
            .map(
              (m) => correlationKeyFor(
                id: m.id,
                clientMessageId: m.clientMessageId,
              ),
            )
            .toSet();

    _messagesSubscription = _services
        .getGroupMessagesStream(group.id)
        .listen(
          (messages) {
            if (myEpoch != (this as GroupDetailsCubit)._messagesEpoch) return;

            final clearedAt = GroupChatClearStore.instance.clearedAtFor(
              group.id,
            );

            final visibleMessages =
                clearedAt == null
                    ? messages
                    : messages
                        .where((m) => m.createdAt.isAfter(clearedAt))
                        .toList();

            final existingById = {for (final c in cachedMessages) c.id: c};
            final enriched =
                visibleMessages.map((msg) {
                  final existing = existingById[msg.id];
                  final mentions =
                      _mentionsCache[msg.id] ??
                      existing?.mentions ??
                      const <MentionRef>[];
                  final reactions =
                      _reactionsCache[msg.id] ?? existing?.reactions ?? {};
                  return msg.copyWith(mentions: mentions, reactions: reactions);
                }).toList();

            final bool isFirstEventThisTime = !_hasReceivedFirstStreamEvent;

            final reconciliation = GroupDetailsCubit._reconciler.applySnapshot(
              cachedMessages,
              snapshot: enriched,
              protectedKeys: (this as GroupDetailsCubit)._protectedKeys,
            );
            (this as GroupDetailsCubit)._protectedKeys =
                reconciliation.stillUnconfirmed;
            for (final message in enriched) {
              final cid = message.clientMessageId;
              if (cid != null) {
                (this as GroupDetailsCubit)._outgoing.confirmFromSource(
                  OutgoingKey(currentUserId, 'group', group.id, cid),
                  message,
                );
              }
            }

            final List<GroupMessageModel> resolved = (this as GroupDetailsCubit)
                ._overlayOutgoing(reconciliation.messages);
            _hasReceivedFirstStreamEvent = true;

            if (!isFirstEventThisTime) {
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
                            newIds.contains(m.id) &&
                            m.senderId != currentUserId,
                      )
                      .length;

              if (!isAtBottomNotifier.value &&
                  otherNewCount > 0 &&
                  !hasOwnNewMessage) {
                _pendingMessagesSnapshot = resolved;
                pendingNewCountNotifier.value = otherNewCount;
                if (_messagesSnapshotKey != null) {
                  unawaited(
                    (this as GroupDetailsCubit)._handoffConfirmed(
                      currentUserId,
                      enriched,
                      resolved,
                    ),
                  );
                }
                _checkRemovalAndUpdatePreview(resolved, visibleMessages);
                return;
              }
            }
            cachedMessages = resolved;
            _pendingMessagesSnapshot = [];
            pendingNewCountNotifier.value = 0;
            _isFirstLoad = false;
            _emitLoaded();
            unawaited(
              (this as GroupDetailsCubit)._handoffConfirmed(
                currentUserId,
                enriched,
                resolved,
              ),
            );

            markRead();
            _checkRemovalAndUpdatePreview(resolved, visibleMessages);
          },
          onError: (error) {
            debugPrint('[GroupMessagesStream] transient disconnect: $error');
          },
        );
  }

  void _checkRemovalAndUpdatePreview(
    List<GroupMessageModel> resolved,
    List<GroupMessageModel> visibleMessages,
  ) {
    bool amIRemoved = false;
    for (final msg in visibleMessages) {
      if (msg.isSystemEvent) {
        final type = msg.systemEventData?['type'];
        final targetId = msg.targetId ?? msg.systemEventData?['target_id'];
        if (targetId == currentUserId && type == 'member_removed') {
          amIRemoved = true;
          break;
        }
      }
    }
    if (amIRemoved) {
      groupListCubit.updateGroupMembership(group.id, false);
    }

    if (resolved.isNotEmpty) {
      final latest = resolved.first;
      final existingGroup =
          groupListCubit.cached.where((g) => g.id == group.id).firstOrNull;
      final hasNewerReactionPreview =
          existingGroup != null &&
          existingGroup.lastMessageType == 'message_react' &&
          existingGroup.lastMessageAt != null &&
          existingGroup.lastMessageAt!.isAfter(latest.createdAt);

      if (!hasNewerReactionPreview) {
        final previewMessage =
            (latest.messageType == 'file' || latest.messageType == 'document')
                ? (latest.fileName ?? latest.text)
                : (latest.text.isNotEmpty
                    ? latest.text
                    : (latest.caption ?? ''));
        groupListCubit.updateGroupLastMessage(
          groupId: group.id,
          message: previewMessage,
          messageId: latest.id,
          messageType: latest.messageType,
          createdAt: latest.createdAt,
          lastMessageSenderId: latest.senderId,
          lastMessageSenderName: latest.senderName,
          lastMessageTargetId: latest.targetId,
          lastMessageTargetName: latest.targetName,
        );
      }
    }
  }

  void _listenReadReceipts() {
    _readReceiptsSubscription?.cancel();
    if (!isMember) return;
    _readReceiptsSubscription = _services
        .getReadReceiptsStream(group.id)
        .listen(
          (receipts) {
            if (receipts.isEmpty) return;

            final receiptMap = <String, Set<String>>{};
            for (final r in receipts) {
              final id = r['id'] as String?;
              final readByRaw = r['read_by'];
              if (id == null) continue;
              Set<String> readBySet = {};
              if (readByRaw is List) {
                readBySet = readByRaw.map((e) => e.toString()).toSet();
              }
              receiptMap[id] = readBySet;
            }

            bool changed = false;
            cachedMessages = GroupDetailsCubit._reconciler.applyFieldUpdate(
              cachedMessages,
              (msg) {
                final newReadBy = receiptMap[msg.id];
                if (newReadBy != null && newReadBy != msg.readBy) {
                  changed = true;
                  return msg.copyWith(readBy: newReadBy);
                }
                return msg;
              },
            );

            if (changed) _emitLoaded();
          },
          onError: (error) {
            debugPrint(
              '[GroupReadReceiptsStream] transient disconnect: $error',
            );
          },
        );
  }

  void _listenPresence() {
    _typingSubscription?.cancel();
    if (!isMember) return;
    _typingSubscription = _services
        .watchGroupPresence(group.id)
        .listen(
          (snapshot) {
            _presence = snapshot;
            presenceNotifier.value = snapshot;
            _recomputeListVisiblePresence();
          },
          onError: (error) {
            debugPrint('[GroupPresenceStream] transient disconnect: $error');
          },
        );
  }

  void flushPendingMessages() {
    if (_pendingMessagesSnapshot.isEmpty) return;
    cachedMessages = (this as GroupDetailsCubit)._overlayOutgoing(
      _pendingMessagesSnapshot
          .where(
            (m) =>
                !(this as GroupDetailsCubit)._canceledOutgoingCids.contains(
                  m.clientMessageId,
                ),
          )
          .toList(),
    );
    _pendingMessagesSnapshot = [];
    pendingNewCountNotifier.value = 0;
    _emitLoaded();
    markRead();
  }

  void _recomputeListVisiblePresence() {
    listVisiblePresenceNotifier.value =
        isAtBottomNotifier.value
            ? presenceNotifier.value
            : GroupPresenceSnapshot.empty;
  }

  void onTyping() {
    if (!isMember) return;
    _services.setGroupAction(
      group.id,
      ChatActionType.typing,
      isMember: isMember,
    );
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(seconds: 3), () {
      _services.setGroupAction(
        group.id,
        ChatActionType.none,
        isMember: isMember,
      );
    });
  }

  void startRecordingAction() {
    if (!isMember) return;
    _isRecordingActionActive = true;
    _services.setGroupAction(
      group.id,
      ChatActionType.recording,
      isMember: isMember,
    );
    _recordingHeartbeat?.cancel();
    _recordingHeartbeat = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!_isRecordingActionActive) {
        timer.cancel();
        return;
      }
      _services.setGroupAction(
        group.id,
        ChatActionType.recording,
        isMember: isMember,
      );
    });
  }

  void pauseRecordingAction() {
    _recordingHeartbeat?.cancel();
    _services.setGroupAction(group.id, ChatActionType.none, isMember: isMember);
  }

  void resumeRecordingAction() => startRecordingAction();

  void stopRecordingAction() {
    _isRecordingActionActive = false;
    _recordingHeartbeat?.cancel();

    _services.setGroupAction(group.id, ChatActionType.none, isMember: isMember);

    Future.delayed(const Duration(milliseconds: 1000), () {
      if (!isClosed) {
        _services.setGroupAction(
          group.id,
          ChatActionType.none,
          isMember: isMember,
        );
      }
    });
  }

  void cancelRecordingAction() => stopRecordingAction();

  @override
  Future<void> close() {
    stopRecordingAction();
    _messagesSubscription?.cancel();
    _readReceiptsSubscription?.cancel();
    _typingSubscription?.cancel();
    _membershipSubscription?.cancel();
    _policySubscription?.cancel();
    _typingDebounce?.cancel();
    isAtBottomNotifier.removeListener(_recomputeListVisiblePresence);
    presenceNotifier.dispose();
    listVisiblePresenceNotifier.dispose();
    pendingNewCountNotifier.dispose();
    return super.close();
  }
}
