import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gap/gap.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:social_media_app/core/mentions/widgets/mention_rich_text.dart';
import 'package:social_media_app/core/router/app_routes.dart';
import '../../../core/attachment/widgets/file_message_bubble.dart';
import '../../../core/helpers/chat_helper.dart';
import '../../../core/helpers/link_color_helper.dart';
import '../../../core/link/widgets/message_link_preview.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../../core/toast/app_toast.dart';
import '../../gifs/widgets/gif_message_bubble.dart';
import '../../single_chats/widgets/image_message_widget.dart';
import '../../single_chats/widgets/video_message_widget.dart';
import '../../stickers/widgets/sticker_message_bubble.dart';
import '../cubits/group_details_cubit/group_details_cubit.dart';
import '../models/groupe_message_model.dart';
import 'group_message_reply_preview.dart';
import 'group_time_row.dart';
import 'group_voice_message_bubble.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';

const double _kVoiceBubbleContentWidth = 220;
const int _uncollapsedMaxLines = 1000;

class GroupRegularMessageContent extends StatelessWidget {
  final GroupMessageModel message;
  final bool isMe;
  final bool isUploading;
  final double? uploadProgress;
  final Color textColor;
  final Color primary;
  final ItemScrollController itemScrollController;

  const GroupRegularMessageContent({
    super.key,
    required this.message,
    required this.isMe,
    required this.isUploading,
    this.uploadProgress,
    required this.textColor,
    required this.primary,
    required this.itemScrollController,
  });

  @override
  Widget build(BuildContext context) {
    final isImage = message.messageType == 'image';
    final isVideo = message.messageType == 'video';
    final isGif = message.messageType == 'gif';
    final isSticker = message.messageType == 'sticker';
    final isVoice = message.messageType == 'voice';
    final isFile = message.messageType == 'file';
    final currentUserId = SupabaseProvider.id;
    final displayText =
        (message.messageType == 'text' ||
                message.messageType == GroupMessageModel.systemEventType)
            ? (message.caption ?? message.text)
            : (message.caption ?? '');
    final timeWidget = GroupTimeRow(message: message, isMe: isMe);

    final hasReactions = message.reactions.isNotEmpty;
    final bubbleMaxWidth = MediaQuery.of(context).size.width * 0.75;
    double minBubbleWidth = 0;
    if (hasReactions) {
      final uniqueEmojis = message.reactions.values.toSet().length;
      minBubbleWidth = (uniqueEmojis * 36.0) + 24.0;
      minBubbleWidth = minBubbleWidth.clamp(0.0, bubbleMaxWidth);
    }

    return IntrinsicWidth(
      child: Container(
        constraints: BoxConstraints(minWidth: minBubbleWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.replyToMessageId != null)
              GestureDetector(
                onTap: () {
                  final cubit = context.read<GroupDetailsCubit>();
                  if (itemScrollController.isAttached) {
                    cubit.scrollToMessage(
                      messageId: message.replyToMessageId!,
                      itemScrollController: itemScrollController,
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: GroupReplyBubblePreview(
                    message: message,
                    isMe: isMe,
                    currentUserId: currentUserId,
                  ),
                ),
              ),

            if (!isMe)
              Builder(
                builder: (context) {
                  final nameDirection = ChatHelper.getTextDirection(
                    message.senderName,
                  );
                  final isMedia = isVideo || isImage || isGif || isSticker;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: 4,
                      left: isMedia ? 8 : 4,
                      right: isMedia ? 8 : 4,
                    ),
                    child: Align(
                      alignment:
                          nameDirection == TextDirection.rtl
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                      child: Text(
                        message.senderName,
                        textDirection: nameDirection,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  );
                },
              ),

            if (isImage)
              SizedBox(
                width: 305,
                height: 320,
                child:
                    message.imageUrl != null
                        ? ImageMessageWidget(
                          imageUrl: message.imageUrl!,
                          caption: message.caption,
                          isMe: isMe,
                          fileSizeBytes: message.fileSizeBytes,
                        )
                        : const SizedBox.shrink(),
              ),

            if (isVideo)
              SizedBox(
                height: 200,
                width: 280,
                child:
                    message.videoUrl != null
                        ? VideoMessageWidget(
                          videoUrl: message.videoUrl!,
                          caption: message.caption,
                          isMe: isMe,
                          fileSizeBytes: message.fileSizeBytes,
                          durationSeconds: message.durationSeconds,
                        )
                        : const SizedBox.shrink(),
              ),
            if (isGif)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 200,
                      height: 200,
                      child:
                          message.imageUrl != null
                              ? GifMessageBubble(
                                url: message.imageUrl!,
                                isMe: isMe,
                              )
                              : const SizedBox.shrink(),
                    ),
                  ),
                  const Gap(2.8),
                  Align(
                    alignment:
                        isMe ? Alignment.centerRight : Alignment.centerLeft,
                    child: _buildMediaTimeOverlay(context),
                  ),
                ],
              ),

            if (isSticker)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 150,
                      height: 150,
                      child:
                          message.imageUrl != null
                              ? StickerMessageBubble(
                                url: message.imageUrl!,
                                instanceId: 'group-${message.id}',
                              )
                              : const SizedBox.shrink(),
                    ),
                  ),
                  const Gap(2.8),
                  Align(
                    alignment:
                        isMe ? Alignment.centerRight : Alignment.centerLeft,
                    child: _buildMediaTimeOverlay(context),
                  ),
                ],
              ),
            if (isVoice)
              SizedBox(
                width: _kVoiceBubbleContentWidth,
                child: GroupVoiceMessageBubbleWidget(
                  playbackKey: message.clientMessageId ?? message.id,
                  messageId: message.id,
                  voiceUrl: message.voiceUrl ?? '',
                  isMe: isMe,
                  timestamp: message.createdAt,
                  isUploading: isUploading,
                  initialDurationSeconds: message.durationSeconds,
                ),
              ),
            if (isFile && (message.fileUrl != null || isUploading))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child:
                    isUploading
                        ? ValueListenableBuilder<double>(
                          valueListenable: context
                              .read<GroupDetailsCubit>()
                              .progressNotifierFor(message.id),
                          builder: (context, progress, _) {
                            return FileMessageBubble(
                              fileUrl: message.fileUrl ?? '',
                              fileName: message.fileName,
                              fileSizeBytes: message.fileSizeBytes,
                              isMe: isMe,

                              isUploading: isUploading,
                              uploadProgress: progress,
                              onCancelTap:
                                  () => context
                                      .read<GroupDetailsCubit>()
                                      .cancelUpload(message.id),
                            );
                          },
                        )
                        : FileMessageBubble(
                          fileUrl: message.fileUrl ?? '',
                          fileName: message.fileName,
                          fileSizeBytes: message.fileSizeBytes,
                          isMe: isMe,
                          isUploading: false,
                          uploadProgress: null,
                        ),
              ),
            if (displayText.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(
                  top: (isImage || isVideo || isGif || isSticker) ? 8 : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (message.messageType == 'text')
                      MessageLinkPreview(
                        text: displayText,
                        isMe: isMe,
                        textWidget: _MentionRichText(
                          displayText: displayText,
                          textColor: textColor,
                          isMe: isMe,
                          primary: primary,
                          bubbleMaxWidth: bubbleMaxWidth,
                          message: message,
                          collapsedMaxLines: 7,
                        ),
                      )
                    else
                      _MentionRichText(
                        displayText: displayText,
                        textColor: textColor,
                        isMe: isMe,
                        primary: primary,
                        bubbleMaxWidth: bubbleMaxWidth,
                        message: message,
                        collapsedMaxLines: 4,
                      ),
                    Align(alignment: Alignment.bottomRight, child: timeWidget),
                  ],
                ),
              ),

            if (displayText.isEmpty && (isImage || isVideo || isFile))
              Align(alignment: Alignment.bottomRight, child: timeWidget),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaTimeOverlay(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.32),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(10),
          topRight: const Radius.circular(10),
          bottomLeft: isMe ? const Radius.circular(10) : Radius.zero,
          bottomRight: isMe ? Radius.zero : const Radius.circular(10),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          brightness: Brightness.dark,
          colorScheme: Theme.of(
            context,
          ).colorScheme.copyWith(onSurface: Colors.white),
        ),
        child: GroupTimeRow(message: message, isMe: isMe),
      ),
    );
  }
}

class _MentionRichText extends StatelessWidget {
  const _MentionRichText({
    required this.displayText,
    required this.textColor,
    required this.isMe,
    required this.primary,
    required this.bubbleMaxWidth,
    required this.message,
    required this.collapsedMaxLines,
  });

  final String displayText;
  final Color textColor;
  final bool isMe;
  final Color primary;
  final double bubbleMaxWidth;
  final GroupMessageModel message;
  final int collapsedMaxLines;

  @override
  Widget build(BuildContext context) {
    final searchController = context.read<GroupDetailsCubit>().searchController;

    return ValueListenableBuilder<String>(
      valueListenable: searchController.query,
      builder: (context, query, _) {
        return MentionRichText(
          text: displayText,
          style: TextStyle(color: textColor, fontSize: 15, height: 1.3),
          mentionColor: isMe ? Colors.white : primary,
          linkColor: LinkColorHelper.forBubble(isMe ? primary : Colors.grey),
          maxTextWidth: bubbleMaxWidth,
          mentions: message.mentions,
          highlightQuery: query,
          collapsedMaxLines:
              query.isNotEmpty ? _uncollapsedMaxLines : collapsedMaxLines,
          onMentionTap: (userId, name) {
            final currentUserId = SupabaseProvider.idOrNull;

            if (userId == 'all') {
              final isMe = message.senderId == currentUserId;
              if (isMe) {
                AppToast.info(context.l10n.youMentionedAllGroup);
              } else {
                final senderName =
                    message.senderName.trim().isNotEmpty
                        ? message.senderName.trim()
                        : context.l10n.someone;
                AppToast.info(
                  context.l10n.mentionedAllGroupMembers(senderName),
                );
              }
              return;
            }

            if (userId == currentUserId) {
              if (message.senderId == currentUserId) {
                AppToast.info(context.l10n.youMentionedYourselfIn2);
              } else {
                final senderName =
                    message.senderName.trim().isNotEmpty
                        ? message.senderName.trim()
                        : context.l10n.someone;
                AppToast.info(context.l10n.mentionedYouInThis2(senderName));
              }
            } else {
              Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(AppRoutes.profileViewRoute, arguments: userId);
            }
          },
        );
      },
    );
  }
}
