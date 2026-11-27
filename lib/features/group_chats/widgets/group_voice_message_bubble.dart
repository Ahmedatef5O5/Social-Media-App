import '../../single_chats/widgets/voice_message_bubble_widget.dart';

class GroupVoiceMessageBubbleWidget extends VoiceMessageBubbleWidget {
  const GroupVoiceMessageBubbleWidget({
    super.key,
    required super.voiceUrl,
    super.playbackKey,
    super.messageId,
    required super.isMe,
    required super.timestamp,
    super.isRead,
    super.isUploading = false,
    super.initialDurationSeconds,
  });

  static Future<void> clearCache() => VoiceMessageBubbleWidget.clearCache();
}
