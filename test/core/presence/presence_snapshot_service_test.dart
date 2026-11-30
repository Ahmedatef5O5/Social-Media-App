import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:social_media_app/core/presence/services/presence_snapshot_service.dart';

void main() {
  test(
    'uses authoritative RPC, deduplicates and batches requested users',
    () async {
      final batches = <List<dynamic>>[];
      final client = SupabaseClient(
        'https://presence.test',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_presence_snapshot');
          final ids = (jsonDecode(request.body) as Map)['p_user_ids'] as List;
          batches.add(ids);
          return http.Response(
            jsonEncode([
              for (final id in ids)
                {
                  'user_id': id,
                  'is_online': true,
                  'last_seen': '1970-01-01T00:00:00Z',
                  'updated_at': '1970-01-01T00:00:00Z',
                  'server_now': '1970-01-01T00:00:00Z',
                  'online_for_ms': 90000,
                },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final ids = List.generate(101, (i) => 'user-$i');
      final rows = await PresenceSnapshotService(
        client,
      ).fetch([...ids, ids.first]);
      expect(batches.map((b) => b.length), [100, 1]);
      expect(rows.length, 101);
      expect(rows.every((row) => row.isEffectivelyOnline), isTrue);
      await client.dispose();
    },
  );

  test(
    'missing RPC fails explicitly instead of trusting raw is_online',
    () async {
      final client = SupabaseClient(
        'https://presence.test',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'Function not found'}),
            404,
            request: request,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      await expectLater(
        PresenceSnapshotService(client).fetch(['peer']),
        throwsA(isA<PostgrestException>()),
      );
      await client.dispose();
    },
  );
}
