import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../supabase/supabase_provider.dart';
import '../mentions/models/mention_ref.dart';

enum OutgoingPhase {
  preparing,
  uploading,
  committing,
  confirmed,
  failed,
  outcomeUnknown,
  canceled,
}

@immutable
class OutgoingKey {
  const OutgoingKey(this.accountId, this.kind, this.conversationId, this.cid);
  final String accountId;
  final String kind;
  final String conversationId;
  final String cid;

  @override
  bool operator ==(Object other) =>
      other is OutgoingKey &&
      other.accountId == accountId &&
      other.kind == kind &&
      other.conversationId == conversationId &&
      other.cid == cid;

  @override
  int get hashCode => Object.hash(accountId, kind, conversationId, cid);
}

@immutable
class OutgoingPayload<T> {
  OutgoingPayload({
    required this.key,
    required this.optimistic,
    required this.text,
    required this.messageType,
    this.imageFile,
    this.videoFile,
    this.voiceFile,
    this.documentFile,
    this.remoteImageUrl,
    this.fileName,
    this.fileSizeBytes,
    this.caption,
    this.durationSeconds,
    this.reply,
    List<MentionRef> mentions = const [],
    this.forwardedFromUserId,
    this.forwardedFromUserName,
    this.forwardedFromUserAvatar,
    this.groupName,
    this.groupImageUrl,
    this.senderName,
    this.senderAvatar,
    this.receiverId,
    List<String> groupMemberIds = const [],
  }) : mentions = List.unmodifiable(mentions),
       groupMemberIds = List.unmodifiable(groupMemberIds);
  final OutgoingKey key;
  final T optimistic;
  final String text;
  final String messageType;
  final File? imageFile, videoFile, voiceFile, documentFile;
  final String? remoteImageUrl, fileName, caption;
  final int? fileSizeBytes, durationSeconds;
  final T? reply;
  final List<MentionRef> mentions;
  final String? forwardedFromUserId,
      forwardedFromUserName,
      forwardedFromUserAvatar;
  final String? groupName, groupImageUrl, senderName, senderAvatar, receiverId;
  final List<String> groupMemberIds;
}

class UploadedAssets {
  String? imageUrl, videoUrl, voiceUrl, fileUrl;
  String? imagePublicId, videoPublicId, voicePublicId, filePublicId;
}

abstract class OutgoingAdapter<T> {
  Future<void> prepareAndUpload(
    OutgoingPayload<T> payload,
    UploadedAssets assets,
    CancelToken cancelToken,
    void Function(double) onProgress,
    void Function() checkActive,
  );

  Future<T> commit(OutgoingPayload<T> payload, UploadedAssets assets);
  bool isDefiniteRejection(Object error);
  Future<void> afterCommit(OutgoingPayload<T> payload, T confirmed);
}

abstract class OutgoingCancellationCleanup<T> {
  Future<void> afterCanceled(OutgoingPayload<T> payload);
}

class OutgoingOperation<T> {
  OutgoingOperation(this.payload, this.adapter);
  final OutgoingPayload<T> payload;
  final OutgoingAdapter<T> adapter;
  final UploadedAssets assets = UploadedAssets();
  final CancelToken cancelToken = CancelToken();
  OutgoingPhase phase = OutgoingPhase.preparing;
  double? progress;
  T? confirmed;
  Object? error;
  bool running = false;
  bool persistedInSource = false;
  DateTime? completedAt;
}

/// Lives for the account session. Screens only subscribe to its notifications.
class OutgoingMessageCoordinator extends ChangeNotifier {
  OutgoingMessageCoordinator({required String? Function() accountId})
    : _accountId = accountId;

  static final instance = OutgoingMessageCoordinator(
    accountId: () => SupabaseProvider.idOrNull,
  );
  final String? Function() _accountId;
  final Map<OutgoingKey, OutgoingOperation<dynamic>> _operations = {};
  int _generation = 0;
  String? _boundAccountId;

  void bindAccount(String? accountId) {
    if (_boundAccountId == accountId) return;
    endSession();
    _boundAccountId = accountId;
  }

  List<OutgoingOperation<T>> forConversation<T>(
    String accountId,
    String kind,
    String conversationId,
  ) => _operations.values
      .where(
        (op) =>
            op.payload.key.accountId == accountId &&
            op.payload.key.kind == kind &&
            op.payload.key.conversationId == conversationId &&
            op.phase != OutgoingPhase.canceled,
      )
      .cast<OutgoingOperation<T>>()
      .toList(growable: false);

  OutgoingOperation<T>? find<T>(OutgoingKey key) =>
      _operations[key] as OutgoingOperation<T>?;

  OutgoingOperation<T> enqueue<T>(
    OutgoingPayload<T> payload,
    OutgoingAdapter<T> adapter,
  ) {
    final existing = find<T>(payload.key);
    if (existing != null) return existing;
    if (_accountId() != payload.key.accountId) {
      throw StateError('Account changed before send');
    }
    if (_boundAccountId != payload.key.accountId) {
      bindAccount(payload.key.accountId);
    }
    final op = OutgoingOperation(payload, adapter);
    _operations[payload.key] = op;
    notifyListeners();
    unawaited(_run(op));
    return op;
  }

  void _check<T>(OutgoingOperation<T> op, int generation) {
    if (_generation != generation ||
        _accountId() != op.payload.key.accountId ||
        op.phase == OutgoingPhase.canceled) {
      throw const _OperationStopped();
    }
  }

  Future<void> _run<T>(OutgoingOperation<T> op) async {
    if (op.running) return;
    op.running = true;
    final generation = _generation;
    try {
      _check(op, generation);
      op.phase = OutgoingPhase.preparing;
      notifyListeners();
      await op.adapter.prepareAndUpload(op.payload, op.assets, op.cancelToken, (
        progress,
      ) {
        if (op.phase == OutgoingPhase.canceled ||
            op.phase == OutgoingPhase.confirmed ||
            generation != _generation) {
          return;
        }
        op.phase = OutgoingPhase.uploading;
        op.progress = progress;
        notifyListeners();
      }, () => _check(op, generation));
      _check(op, generation);
      op.phase = OutgoingPhase.committing;
      op.progress = null;
      notifyListeners();
      final confirmed = await op.adapter.commit(op.payload, op.assets);
      if (generation != _generation) return;
      op.confirmed = confirmed;
      op.phase = OutgoingPhase.confirmed;
      op.completedAt = DateTime.now();
      notifyListeners();
      try {
        await op.adapter.afterCommit(op.payload, confirmed);
      } catch (error) {
        debugPrint('Post-commit side effect failed: $error');
      }
    } on _OperationStopped {
      // Explicit cancel and session reset already published their state.
    } catch (error) {
      if (generation != _generation ||
          op.phase == OutgoingPhase.canceled ||
          op.phase == OutgoingPhase.confirmed) {
        return;
      }
      op.error = error;
      op.progress = null;
      op.phase =
          op.phase == OutgoingPhase.committing &&
                  !op.adapter.isDefiniteRejection(error)
              ? OutgoingPhase.outcomeUnknown
              : OutgoingPhase.failed;
      op.completedAt = DateTime.now();
      notifyListeners();
    } finally {
      op.running = false;
      if (op.phase == OutgoingPhase.canceled || generation != _generation) {
        final adapter = op.adapter;
        if (adapter is OutgoingCancellationCleanup<T>) {
          try {
            await (adapter as OutgoingCancellationCleanup<T>).afterCanceled(
              op.payload,
            );
          } catch (error) {
            debugPrint('Canceled upload cleanup failed: $error');
          }
        }
      }
      if (op.persistedInSource) releaseDelivered(op.payload.key);
    }
  }

  void confirmFromSource<T>(OutgoingKey key, T message) {
    final op = find<T>(key);
    if (op == null || op.phase == OutgoingPhase.canceled) return;
    op.confirmed = message;
    op.phase = OutgoingPhase.confirmed;
    op.progress = null;
    op.completedAt ??= DateTime.now();
    notifyListeners();
  }

  /// Called only after a confirmed row has entered the persisted list.
  void releaseDelivered(OutgoingKey key) {
    final op = _operations[key];
    if (op?.phase == OutgoingPhase.confirmed) {
      op!.persistedInSource = true;
    }
    if (op?.phase != OutgoingPhase.confirmed ||
        op?.persistedInSource != true ||
        op?.running == true) {
      return;
    }
    _operations.remove(key);
    notifyListeners();
  }

  void discardConfirmed(OutgoingKey key) {
    if (_operations[key]?.phase != OutgoingPhase.confirmed) return;
    _operations.remove(key);
    notifyListeners();
  }

  void retry(OutgoingKey key) {
    final op = _operations[key];
    if (op == null ||
        op.running ||
        (op.phase != OutgoingPhase.failed &&
            op.phase != OutgoingPhase.outcomeUnknown)) {
      return;
    }
    op.error = null;
    unawaited(_run(op));
  }

  void cancel(OutgoingKey key) {
    final op = _operations[key];
    if (op == null ||
        op.phase == OutgoingPhase.confirmed ||
        op.phase == OutgoingPhase.canceled) {
      return;
    }
    if (op.phase == OutgoingPhase.committing) {
      op.phase = OutgoingPhase.outcomeUnknown;
      op.error = StateError('Server commit already started');
    } else {
      op.phase = OutgoingPhase.canceled;
      op.cancelToken.cancel('User canceled upload');
      _operations.remove(key);
      if (!op.running) unawaited(_cleanupCanceled(op));
    }
    notifyListeners();
  }

  void endSession() {
    _generation++;
    _boundAccountId = null;
    for (final op in _operations.values) {
      if (op.phase != OutgoingPhase.committing) {
        op.cancelToken.cancel('Session ended');
      }
      if (!op.running) unawaited(_cleanupCanceled(op));
    }
    _operations.clear();
    notifyListeners();
  }

  Future<void> _cleanupCanceled(OutgoingOperation<dynamic> op) async {
    final adapter = op.adapter;
    if (adapter is! OutgoingCancellationCleanup) return;
    try {
      await (adapter as OutgoingCancellationCleanup).afterCanceled(op.payload);
    } catch (error) {
      debugPrint('Canceled upload cleanup failed: $error');
    }
  }
}

class _OperationStopped implements Exception {
  const _OperationStopped();
}
