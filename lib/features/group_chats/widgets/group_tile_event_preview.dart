import 'package:flutter/material.dart';
import 'package:social_media_app/core/localization/l10n_extension.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../../core/utilities/supabase_constants.dart';
import '../helpers/group_system_event_text_builder.dart';
import '../models/group_model.dart';

class GroupTileEventPreview extends StatefulWidget {
  final GroupModel group;
  final String currentUserId;
  final TextStyle style;

  const GroupTileEventPreview({
    super.key,
    required this.group,
    required this.currentUserId,
    required this.style,
  });

  @override
  State<GroupTileEventPreview> createState() => _GroupTileEventPreviewState();
}

class _GroupTileEventPreviewState extends State<GroupTileEventPreview> {
  late Future<Map<String, dynamic>?> _eventData;

  @override
  void initState() {
    super.initState();
    _eventData = _loadEventData();
  }

  @override
  void didUpdateWidget(covariant GroupTileEventPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group.id != widget.group.id ||
        oldWidget.group.lastMessageAt != widget.group.lastMessageAt ||
        oldWidget.group.lastMessage != widget.group.lastMessage) {
      _eventData = _loadEventData();
    }
  }

  Future<Map<String, dynamic>?> _loadEventData() async {
    final row =
        await SupabaseProvider.client
            .from(SupabaseConstants.groupMessages)
            .select('system_event_data')
            .eq('group_id', widget.group.id)
            .eq('message_type', 'system_event')
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
    return row?['system_event_data'] as Map<String, dynamic>?;
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = context.l10n.groupActivityPreview;
    return FutureBuilder<Map<String, dynamic>?>(
      future: _eventData,
      builder: (context, snapshot) {
        final text =
            snapshot.hasData
                ? GroupSystemEventTextBuilder.buildFromData(
                  context: context,
                  data: snapshot.data,
                  currentUserId: widget.currentUserId,
                  fallbackText: placeholder,
                )
                : placeholder;
        return Text(
          text,
          style: widget.style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: Directionality.of(context),
        );
      },
    );
  }
}
