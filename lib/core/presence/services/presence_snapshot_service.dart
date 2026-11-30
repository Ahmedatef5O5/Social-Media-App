import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/presence_info.dart';

class PresenceSnapshotService {
  const PresenceSnapshotService(this.client);
  final SupabaseClient client;

  Future<List<PresenceInfo>> fetch(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final result = <PresenceInfo>[];
    final unique = ids.toSet().toList(growable: false);
    for (var start = 0; start < unique.length; start += 100) {
      final end = (start + 100).clamp(0, unique.length);
      final clock = Stopwatch()..start();
      final rows = await client
          .rpc(
            'get_presence_snapshot',
            params: {'p_user_ids': unique.sublist(start, end)},
          )
          .timeout(const Duration(seconds: 15));
      for (final row in rows as List) {
        result.add(
          PresenceInfo.fromMap(
            Map<String, dynamic>.from(row as Map),
            elapsed: () => clock.elapsed,
          ),
        );
      }
    }
    return result;
  }
}
