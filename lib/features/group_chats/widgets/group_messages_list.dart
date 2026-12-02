import '../../../core/cache/repository/media_cache_repository.dart';
import '../../../core/chat_shared/controllers/voice_listen_store.dart';
import '../../../core/chat_shared/controllers/voice_playback_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gap/gap.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:social_media_app/features/group_chats/models/group_presence_entry.dart';
import '../../../core/constants/app_images.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../single_chats/widgets/chat_loading_skeleton.dart';
import '../../single_chats/widgets/empty_placeholder_state.dart';
import '../cubits/group_details_cubit/group_details_cubit.dart';
import 'group_message_item_builder.dart';
import 'group_presence_bubble_row.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';

class GroupMessagesList extends StatefulWidget {
  final ItemScrollController scrollController;
  final ItemPositionsListener positionsListener;
  final ValueNotifier<bool> showScrollButtonNotifier;
  final VoidCallback scrollToBottom;
  final bool Function() isAtBottom;

  const GroupMessagesList({
    super.key,
    required this.scrollController,
    required this.positionsListener,
    required this.showScrollButtonNotifier,
    required this.scrollToBottom,
    required this.isAtBottom,
  });

  @override
  State<GroupMessagesList> createState() => _GroupMessagesListState();
}

class _GroupMessagesListState extends State<GroupMessagesList> {
  static String? _lastPlayedMessageId;
  late final String _voiceScope;

  @override
  void initState() {
    super.initState();
    _voiceScope =
        'group:${SupabaseProvider.id}:${context.read<GroupDetailsCubit>().group.id}';
    VoiceListenStore.instance.init(SupabaseProvider.id);
  }

  @override
  void dispose() {
    VoicePlaybackController.instance.clearSequence(_voiceScope);
    super.dispose();
  }

  int _lastMessageCount = 0;
  bool _wasSyncConfirmed = false;

  Future<void> _playNotificationSound() =>
      VoicePlaybackController.instance.messageTone();

  void _handleNewMessages(BuildContext context, GroupDetailsState state) {
    if (state is! GroupDetailsLoaded || state.messages.isEmpty) return;

    final messages = state.messages;
    final currentUserId = SupabaseProvider.id;
    final cubit = context.read<GroupDetailsCubit>();

    final bool isNewMessage = messages.length > _lastMessageCount;
    final int previousCount = _lastMessageCount;
    _lastMessageCount = messages.length;

    final bool isSyncConfirmedNow = cubit.hasConfirmedInitialLoad;
    final bool justCrossedSyncBaseline =
        isSyncConfirmedNow && !_wasSyncConfirmed;
    _wasSyncConfirmed = isSyncConfirmedNow;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!isSyncConfirmedNow || justCrossedSyncBaseline) return;
      if (!isNewMessage || previousCount == 0) return;

      final lastMsg = messages.first;

      if (lastMsg.senderId == currentUserId) {
        widget.scrollToBottom();
        return;
      }

      if (_lastPlayedMessageId != lastMsg.id) {
        _lastPlayedMessageId = lastMsg.id;
        _playNotificationSound();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<GroupDetailsCubit>();

    return Column(
      children: [
        Expanded(
          child: BlocConsumer<GroupDetailsCubit, GroupDetailsState>(
            listener: _handleNewMessages,
            buildWhen:
                (prev, curr) =>
                    curr is GroupDetailsLoaded ||
                    curr is GroupDetailsLoading ||
                    curr is GroupDetailsInitial ||
                    curr is GroupDetailsError,
            builder: (context, state) {
              final cubit = context.read<GroupDetailsCubit>();
              final bool hasCachedData = cubit.cachedMessages.isNotEmpty;

              if (state is GroupDetailsLoading ||
                  state is GroupDetailsInitial) {
                return const ChatLoadingSkeleton();
              }
              if (state is GroupDetailsError) {
                return Center(child: Text(state.message));
              }
              if ((state is GroupDetailsLoading ||
                      state is GroupDetailsInitial) &&
                  !hasCachedData) {
                return const ChatLoadingSkeleton();
              }

              final messages =
                  state is GroupDetailsLoaded
                      ? state.messages
                      : cubit.cachedMessages;

              final isMember =
                  state is GroupDetailsLoaded ? state.isMember : cubit.isMember;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                VoicePlaybackController.instance.configureSequence(
                  scope: _voiceScope,
                  newestFirst: [
                    for (final m in messages)
                      VoiceQueueItem(
                        m.clientMessageId ?? m.id,
                        m.id,
                        m.messageType == 'voice' ? (m.voiceUrl ?? '') : '',
                      ),
                  ],
                  cache: context.read<MediaCacheRepository>(),
                  mayAdvance:
                      () =>
                          mounted &&
                          ModalRoute.of(context)?.isCurrent == true &&
                          WidgetsBinding.instance.lifecycleState ==
                              AppLifecycleState.resumed,
                  onVoiceStarted: (id) {
                    VoiceListenStore.instance.markHeard(id);
                  },
                );
              });

              if (messages.isEmpty) {
                if (!cubit.hasConfirmedInitialLoad) {
                  return const ChatLoadingSkeleton();
                }
                return _groupEmptyState(context);
              }

              return Stack(
                children: [
                  NotificationListener<ScrollStartNotification>(
                    onNotification: (_) {
                      VoicePlaybackController.instance.cancelSequence();
                      return false;
                    },
                    child: ScrollablePositionedList.separated(
                      reverse: true,
                      itemScrollController: widget.scrollController,
                      itemPositionsListener: widget.positionsListener,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      itemCount: messages.length,
                      itemBuilder:
                          (_, index) => GroupMessageItemBuilder(
                            index: index,
                            messages: messages,
                            itemScrollController: widget.scrollController,
                            isMember: isMember,
                          ),
                      separatorBuilder: (_, __) => const Gap(4),
                    ),
                  ),
                  Positioned(
                    bottom: 10,
                    left: 14,
                    child: _ScrollToBottomButton(
                      showNotifier: widget.showScrollButtonNotifier,
                      countNotifier: cubit.pendingNewCountNotifier,
                      onTap: widget.scrollToBottom,
                    ),
                  ),
                ],
              );
            },
          ),
        ),

        ValueListenableBuilder<GroupPresenceSnapshot>(
          valueListenable: cubit.listVisiblePresenceNotifier,
          builder: (context, presence, _) {
            if (presence.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: GroupPresenceBubbleRow(snapshot: presence),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _groupEmptyState(BuildContext context) {
    return EmptyPlaceholderState(
      img: AppImages.blueSmileFaceLot,
      imgHeight: MediaQuery.of(context).size.height * 0.2,
      title: context.l10n.noMessagesYet,
      style: Theme.of(context).textTheme.titleMedium!.copyWith(
        color: Theme.of(context).primaryColor,
        fontWeight: FontWeight.w600,
        fontSize: 18,
      ),
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  final ValueNotifier<bool> showNotifier;
  final ValueNotifier<int> countNotifier;
  final VoidCallback onTap;

  const _ScrollToBottomButton({
    required this.showNotifier,
    required this.countNotifier,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;

    return ValueListenableBuilder<bool>(
      valueListenable: showNotifier,
      builder: (context, showButton, _) {
        return ValueListenableBuilder<int>(
          valueListenable: countNotifier,
          builder: (context, count, _) {
            final visible = showButton || count > 0;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child:
                  visible
                      ? GestureDetector(
                        key: const ValueKey('btn'),
                        onTap: onTap,
                        child: ValueListenableBuilder<int>(
                          valueListenable: countNotifier,
                          builder: (context, count, _) {
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Material(
                                  elevation: 4,
                                  shape: const CircleBorder(),
                                  color: primary,
                                  child: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      color: Colors.white,
                                      size: 22,
                                    ),
                                  ),
                                ),
                                if (count > 0)
                                  Positioned(
                                    top: -6,
                                    left: -4,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                        minHeight: 18,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.red,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Text(
                                        count > 99 ? '99+' : '$count',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      )
                      : const SizedBox.shrink(key: ValueKey('empty')),
            );
          },
        );
      },
    );
  }
}
