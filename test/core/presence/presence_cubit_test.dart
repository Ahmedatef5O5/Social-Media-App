import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:social_media_app/core/presence/cubits/presence_cubit/presence_cubit.dart';
import 'package:social_media_app/core/presence/models/presence_info.dart';
import 'package:social_media_app/core/presence/services/presence_snapshot_service.dart';

class _Client extends Mock implements SupabaseClient {}

class _Auth extends Mock implements GoTrueClient {}

class _Channel extends Mock implements RealtimeChannel {}

class _Snapshots extends Mock implements PresenceSnapshotService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerFallbackValue(PostgresChangeEvent.all);

  test(
    'expires visible status without a realtime event; refreshes on resume',
    () {
      fakeAsync((async) {
        final client = _Client();
        final auth = _Auth();
        final channel = _Channel();
        final snapshots = _Snapshots();
        final authEvents = StreamController<AuthState>.broadcast();
        when(() => client.auth).thenReturn(auth);
        when(() => auth.currentUser).thenReturn(
          User(
            id: 'viewer',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01',
          ),
        );
        when(() => auth.onAuthStateChange).thenAnswer((_) => authEvents.stream);
        when(() => client.channel(any())).thenReturn(channel);
        when(() => channel.topic).thenReturn('realtime:presence_test');
        when(
          () => channel.onPostgresChanges(
            event: any(named: 'event'),
            schema: any(named: 'schema'),
            table: any(named: 'table'),
            filter: any(named: 'filter'),
            callback: any(named: 'callback'),
          ),
        ).thenReturn(channel);
        when(() => channel.subscribe(any())).thenReturn(channel);
        when(() => client.removeChannel(channel)).thenAnswer((_) async => 'ok');
        var calls = 0;
        when(() => snapshots.fetch(any())).thenAnswer((_) async {
          calls++;
          final started = async.elapsed;
          return [
            PresenceInfo.fromMap({
              'user_id': 'peer',
              'is_online': true,
              'last_seen': '2100-01-01T00:00:00Z',
              'updated_at': '2100-01-01T00:00:00Z',
              'server_now': '2100-01-01T00:01:28Z',
              'online_for_ms': 2000,
            }, elapsed: () => async.elapsed - started),
          ];
        });
        final cubit = PresenceCubit(client: client, snapshots: snapshots);
        final values = <bool>[];
        final sub = cubit.stream.listen(
          (_) => values.add(cubit.isOnline('peer')),
        );
        cubit.watch('peer');
        async.elapse(const Duration(milliseconds: 1500));
        expect(cubit.isOnline('peer'), isTrue);
        async.elapse(const Duration(seconds: 3));
        expect(cubit.isOnline('peer'), isFalse);
        expect(values, containsAllInOrder([true, false]));

        cubit.didChangeAppLifecycleState(AppLifecycleState.paused);
        final beforeResume = calls;
        cubit.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(cubit.state, isEmpty);
        async.elapse(const Duration(milliseconds: 1500));
        expect(calls, greaterThan(beforeResume));
        expect(cubit.isOnline('peer'), isTrue);
        unawaited(sub.cancel());
        unawaited(cubit.close());
        unawaited(authEvents.close());
        async.flushMicrotasks();
        expect(async.periodicTimerCount, 0);
      });
    },
  );
}
