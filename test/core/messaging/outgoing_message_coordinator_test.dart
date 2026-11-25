import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_media_app/core/messaging/outgoing_message_coordinator.dart';

class ControlledAdapter implements OutgoingAdapter<String> {
  final uploadGate = Completer<void>();
  final commitGate = Completer<String>();
  void Function(double)? progress;
  int uploads = 0;
  int commits = 0;
  int sideEffects = 0;
  bool reject = false;

  @override
  Future<void> prepareAndUpload(
    OutgoingPayload<String> payload,
    UploadedAssets assets,
    CancelToken cancelToken,
    void Function(double) onProgress,
    void Function() checkActive,
  ) async {
    uploads++;
    progress = onProgress;
    await uploadGate.future;
    checkActive();
    assets.imageUrl ??= 'https://uploaded';
  }

  @override
  Future<String> commit(
    OutgoingPayload<String> payload,
    UploadedAssets assets,
  ) {
    commits++;
    expect(assets.imageUrl, 'https://uploaded');
    return commitGate.future;
  }

  @override
  bool isDefiniteRejection(Object error) => reject;

  @override
  Future<void> afterCommit(
    OutgoingPayload<String> payload,
    String confirmed,
  ) async {
    sideEffects++;
  }
}

class RetryAdapter implements OutgoingAdapter<String> {
  final attempts = <Completer<String>>[
    Completer<String>(),
    Completer<String>(),
  ];
  int uploads = 0;
  int commits = 0;
  final cids = <String>[];

  @override
  Future<void> prepareAndUpload(
    OutgoingPayload<String> payload,
    UploadedAssets assets,
    CancelToken token,
    void Function(double) onProgress,
    void Function() checkActive,
  ) async {
    if (assets.imageUrl == null) {
      uploads++;
      assets.imageUrl = 'https://uploaded';
      assets.imagePublicId = 'public-id';
    }
  }

  @override
  Future<String> commit(
    OutgoingPayload<String> payload,
    UploadedAssets assets,
  ) {
    expect(assets.imagePublicId, 'public-id');
    cids.add(payload.key.cid);
    return attempts[commits++].future;
  }

  @override
  bool isDefiniteRejection(Object error) => false;

  @override
  Future<void> afterCommit(
    OutgoingPayload<String> payload,
    String confirmed,
  ) async {
    throw StateError('notification failed');
  }
}

class CleanupAdapter extends ControlledAdapter
    implements OutgoingCancellationCleanup<String> {
  int cleanups = 0;
  @override
  Future<void> afterCanceled(OutgoingPayload<String> payload) async {
    cleanups++;
  }
}

OutgoingPayload<String> payload(
  String account,
  String kind,
  String chat,
  String cid,
) => OutgoingPayload<String>(
  key: OutgoingKey(account, kind, chat, cid),
  optimistic: cid,
  text: 'caption',
  messageType: 'image',
  caption: 'caption',
  fileName: 'photo.jpg',
);

Future<void> settle() async {
  await Future<void>.value();
  await Future<void>.value();
}

void main() {
  test(
    'one operation survives listener changes and keeps current progress',
    () async {
      var account = 'a';
      final coordinator = OutgoingMessageCoordinator(accountId: () => account);
      final adapter = ControlledAdapter();
      final request = payload(account, 'single', 'chat', 'cid');
      final op = coordinator.enqueue(request, adapter);
      var notifications = 0;
      void listener() => notifications++;
      coordinator.addListener(listener);
      adapter.progress!(0.42);
      coordinator.removeListener(listener);
      expect(coordinator.enqueue(request, adapter), same(op));
      expect(adapter.uploads, 1);
      expect(
        coordinator
            .forConversation<String>('a', 'single', 'chat')
            .single
            .progress,
        0.42,
      );
      expect(notifications, 1);
      adapter.uploadGate.complete();
      await settle();
      expect(op.phase, OutgoingPhase.committing);
      adapter.commitGate.complete('server');
      await settle();
      expect(op.confirmed, 'server');
      expect(adapter.commits, 1);
      expect(adapter.sideEffects, 1);
    },
  );

  test('realtime before ACK wins over a late commit error', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
    final adapter = ControlledAdapter();
    final request = payload('a', 'group', 'g', 'cid');
    final op = coordinator.enqueue(request, adapter);
    adapter.uploadGate.complete();
    await settle();
    coordinator.confirmFromSource(request.key, 'server');
    adapter.commitGate.completeError(StateError('late failure'));
    await settle();
    expect(op.phase, OutgoingPhase.confirmed);
    expect(op.confirmed, 'server');
  });

  test(
    'confirmed operation stays until the source snapshot is persisted',
    () async {
      final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
      final adapter = ControlledAdapter();
      final request = payload('a', 'single', 'chat', 'cid');
      coordinator.enqueue(request, adapter);
      adapter.uploadGate.complete();
      await settle();
      adapter.commitGate.complete('ack');
      await settle();
      coordinator.confirmFromSource(request.key, 'server');
      expect(coordinator.find<String>(request.key)?.confirmed, 'server');
      coordinator.releaseDelivered(request.key);
      expect(coordinator.find<String>(request.key), isNull);
    },
  );

  test(
    'cancel during upload blocks commit and account reset isolates work',
    () async {
      var account = 'a';
      final coordinator = OutgoingMessageCoordinator(accountId: () => account);
      final adapter = ControlledAdapter();
      final request = payload('a', 'single', 'chat', 'cid');
      coordinator.enqueue(request, adapter);
      coordinator.cancel(request.key);
      adapter.uploadGate.complete();
      await settle();
      expect(adapter.commits, 0);
      expect(
        coordinator.forConversation<String>('a', 'single', 'chat'),
        isEmpty,
      );

      final oldAdapter = ControlledAdapter();
      final old = payload('a', 'group', 'g', 'old');
      coordinator.enqueue(old, oldAdapter);
      coordinator.endSession();
      account = 'b';
      oldAdapter.uploadGate.complete();
      await settle();
      expect(oldAdapter.commits, 0);
      expect(coordinator.forConversation<String>('b', 'group', 'g'), isEmpty);
    },
  );

  test(
    'commit cancel stays uncertain until ACK; different chats stay separate',
    () async {
      final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
      final first = ControlledAdapter();
      final second = ControlledAdapter();
      final one = payload('a', 'single', 'one', 'one');
      final two = payload('a', 'group', 'two', 'two');
      final op = coordinator.enqueue(one, first);
      coordinator.enqueue(two, second);
      first.uploadGate.complete();
      await settle();
      coordinator.cancel(one.key);
      expect(op.phase, OutgoingPhase.outcomeUnknown);
      first.commitGate.complete('server');
      await settle();
      expect(op.phase, OutgoingPhase.confirmed);
      expect(
        coordinator
            .forConversation<String>('a', 'group', 'two')
            .single
            .payload
            .key,
        two.key,
      );
      second.uploadGate.complete();
      second.commitGate.complete('other-server');
      await settle();
    },
  );

  test(
    'unknown outcome retries with the same CID and uploaded asset',
    () async {
      final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
      final adapter = RetryAdapter();
      final request = payload('a', 'single', 'chat', 'cid');
      final op = coordinator.enqueue(request, adapter);
      await settle();
      adapter.attempts.first.completeError(StateError('connection lost'));
      await settle();
      expect(op.phase, OutgoingPhase.outcomeUnknown);
      coordinator.retry(request.key);
      await settle();
      expect(adapter.uploads, 1);
      expect(adapter.cids, ['cid', 'cid']);
      adapter.attempts.last.complete('server');
      await settle();
      expect(op.phase, OutgoingPhase.confirmed);
      expect(op.confirmed, 'server');
    },
  );

  test('definite permission rejection becomes failed', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
    final adapter = ControlledAdapter()..reject = true;
    final op = coordinator.enqueue(payload('a', 'group', 'g', 'cid'), adapter);
    adapter.uploadGate.complete();
    await settle();
    adapter.commitGate.completeError(StateError('permission denied'));
    await settle();
    expect(op.phase, OutgoingPhase.failed);
    expect(op.progress, isNull);
  });

  test('cancel cleanup waits until the running upload exits', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
    final adapter = CleanupAdapter();
    final request = payload('a', 'single', 'chat', 'cid');
    coordinator.enqueue(request, adapter);
    coordinator.cancel(request.key);
    expect(adapter.cleanups, 0);
    adapter.uploadGate.complete();
    await settle();
    expect(adapter.cleanups, 1);
    expect(adapter.commits, 0);
  });

  test('confirmed operation can be discarded after a local delete', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'a');
    final adapter = ControlledAdapter();
    final request = payload('a', 'single', 'chat', 'cid');
    final op = coordinator.enqueue(request, adapter);
    adapter.uploadGate.complete();
    await settle();
    adapter.commitGate.complete('server');
    await settle();
    expect(op.phase, OutgoingPhase.confirmed);
    coordinator.discardConfirmed(request.key);
    expect(coordinator.forConversation<String>('a', 'single', 'chat'), isEmpty);
    coordinator.confirmFromSource(request.key, 'late-realtime');
    expect(coordinator.forConversation<String>('a', 'single', 'chat'), isEmpty);
  });
}
