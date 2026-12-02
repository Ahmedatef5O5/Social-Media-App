import 'package:flutter/material.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';
import '../models/groupe_message_model.dart';

class GroupSystemEventTextBuilder {
  static String build({
    required BuildContext context,
    required GroupMessageModel message,
    required String currentUserId,
  }) => buildFromData(
    context: context,
    data: message.systemEventData,
    currentUserId: currentUserId,
    fallbackText: message.text,
  );

  static String buildFromData({
    required BuildContext context,
    required Map<String, dynamic>? data,
    required String currentUserId,
    required String fallbackText,
  }) {
    if (data == null) return fallbackText;

    final l = context.l10n;
    final type = data['type'] as String?;
    final actorId = data['actor_id'] as String?;
    final actorName = (data['actor_name'] as String?)?.trim();
    final actor =
        actorName == null || actorName.isEmpty ? l.someone : actorName;
    final self = actorId == currentUserId;
    final targetId = data['target_id'] as String?;
    final targetName = (data['target_name'] as String?)?.trim();
    final target =
        targetId == currentUserId
            ? l.you
            : (targetName == null || targetName.isEmpty
                ? l.someone
                : targetName);
    final value = (data['value'] as String?) ?? '';

    switch (type) {
      case 'member_added':
        return self ? l.eventMemberAddedSelf(target) : l.added(actor, target);
      case 'member_removed':
        return self
            ? l.eventMemberRemovedSelf(target)
            : l.removed(actor, target);
      case 'member_left':
        return self ? l.eventMemberLeftSelf : l.leftTheGroup(actor);
      case 'member_joined_via_invite':
        return self
            ? l.eventMemberJoinedInviteSelf
            : l.eventMemberJoinedInvite(actor);
      case 'group_name_changed':
        return self
            ? l.eventGroupNameChangedSelf(value)
            : l.eventGroupNameChanged(actor, value);
      case 'group_title_changed':
        return self
            ? l.eventGroupTitleChangedSelf(value)
            : l.eventGroupTitleChanged(actor, value);
      case 'group_title_removed':
        return self
            ? l.eventGroupTitleRemovedSelf
            : l.eventGroupTitleRemoved(actor);
      case 'group_avatar_changed':
        return self
            ? l.eventGroupAvatarChangedSelf
            : l.eventGroupAvatarChanged(actor);
      case 'group_avatar_removed':
        return self
            ? l.eventGroupAvatarRemovedSelf
            : l.eventGroupAvatarRemoved(actor);
      case 'group_admin_promoted':
        return self
            ? l.eventAdminPromotedSelf(target)
            : l.eventAdminPromoted(actor, target);
      case 'group_admin_demoted':
        return self
            ? l.eventAdminDemotedSelf(target)
            : l.eventAdminDemoted(actor, target);
      case 'group_who_can_post_changed':
        final policy = switch (value) {
          'all' => l.allMembers,
          'admins_only' => l.adminsOnly,
          'owner_only' => l.eventOnlyOwner,
          _ => value,
        };
        return self
            ? l.eventWhoCanPostChangedSelf(policy)
            : l.eventWhoCanPostChanged(actor, policy);
      default:
        return fallbackText;
    }
  }
}
