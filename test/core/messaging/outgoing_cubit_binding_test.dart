import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:social_media_app/core/audio/voice_recorder/services/audio_compression_service.dart';
import 'package:social_media_app/core/cache/repository/media_cache_repository.dart';
import 'package:social_media_app/core/messaging/outgoing_message_coordinator.dart';
import 'package:social_media_app/core/presence/models/chat_action_type.dart';
import 'package:social_media_app/features/group_chats/cubits/group_details_cubit/group_details_cubit.dart';
import 'package:social_media_app/features/group_chats/cubits/group_list_cubit/group_list_cubit.dart';
import 'package:social_media_app/features/group_chats/models/group_model.dart';
import 'package:social_media_app/features/group_chats/models/groupe_message_model.dart';
import 'package:social_media_app/features/group_chats/services/group_chat_services.dart';
import 'package:social_media_app/features/single_chats/cubits/chat_details_cubit/chat_details_cubit.dart';
import 'package:social_media_app/features/single_chats/models/message_model.dart';
import 'package:social_media_app/features/single_chats/services/chat_presence_service.dart';
import 'package:social_media_app/features/single_chats/services/chat_permission_service.dart';
import 'package:social_media_app/features/single_chats/services/chat_services.dart';

class MockChatServices extends Mock implements ChatServices {}

class MockGroupServices extends Mock implements GroupChatServices {}

class MockGroupList extends Mock implements GroupListCubit {}

class MockMediaCache extends Mock implements MediaCacheRepository {}

class MockCompression extends Mock implements AudioCompressionService {}

class MockPresence extends Mock implements ChatPresenceService {}

class MockPermission extends Mock implements ChatPermissionService {}

class HoldingAdapter<T> implements OutgoingAdapter<T> {
  final gate = Completer<void>();
  final ack = Completer<T>();
  void Function(double)? progress;
  int uploads = 0;
  int commits = 0;

  @override
  Future<void> prepareAndUpload(
    OutgoingPayload<T> payload,
    UploadedAssets assets,
    CancelToken token,
    void Function(double) onProgress,
    void Function() checkActive,
  ) async {
    uploads++;
    progress = onProgress;
    await gate.future;
    checkActive();
  }

  @override
  Future<T> commit(OutgoingPayload<T> payload, UploadedAssets assets) {
    commits++;
    return ack.future;
  }

  @override
  bool isDefiniteRejection(Object error) => false;

  @override
  Future<void> afterCommit(OutgoingPayload<T> payload, T confirmed) async {}
}

Future<void> settle() async {
  await Future<void>.value();
  await Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(ChatActionType.none));

  test('single cubit B reattaches to A upload and an empty snapshot', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'me');
    final services = MockChatServices();
    final stream = StreamController<List<MessageModel>>.broadcast();
    final reactions = StreamController<List<Map<String, dynamic>>>.broadcast();
    when(
      () => services.getMessagesStream(
        senderId: any(named: 'senderId'),
        receiverId: any(named: 'receiverId'),
      ),
    ).thenAnswer((_) => stream.stream);
    when(
      () => services.getMessageReactionsStream(any()),
    ).thenAnswer((_) => reactions.stream);
    ChatDetailsCubit create() => ChatDetailsCubit(
      services,
      'Peer',
      MockMediaCache(),
      presenceService: MockPresence(),
      chatPermissionService: MockPermission(),
      audioCompressionService: MockCompression(),
      currentUserIdProvider: () => 'me',
      outgoingCoordinator: coordinator,
    );
    final a = create()..getMessagesStream(receiverId: 'peer');
    final adapter = HoldingAdapter<MessageModel>();
    final optimistic = MessageModel(
      id: 'cid',
      clientMessageId: 'cid',
      senderId: 'me',
      receiverId: 'peer',
      text: '',
      messageType: 'image',
      createdAt: DateTime.utc(2026),
      imageUrl: '/local/photo.jpg',
    );
    coordinator.enqueue(
      OutgoingPayload<MessageModel>(
        key: const OutgoingKey('me', 'single', 'me_peer', 'cid'),
        optimistic: optimistic,
        text: '',
        messageType: 'image',
        imageFile: File('/local/photo.jpg'),
      ),
      adapter,
    );
    adapter.progress!(0.4);
    await a.close();
    final b = create()..getMessagesStream(receiverId: 'peer');
    expect(b.cachedMessages.single.clientMessageId, 'cid');
    expect(b.uploadProgressMap['cid'], 0.4);
    stream.add([]);
    await settle();
    expect(b.cachedMessages.single.id, 'cid');
    expect(adapter.uploads, 1);
    adapter.gate.complete();
    await settle();
    adapter.ack.complete(optimistic.copyWith(id: 'server'));
    await settle();
    expect(b.cachedMessages.single.id, 'server');
    await b.close();
    await stream.close();
    await reactions.close();
  });

  test('group cubit B attaches before any server snapshot', () async {
    final coordinator = OutgoingMessageCoordinator(accountId: () => 'me');
    final services = MockGroupServices();
    when(
      () => services.setGroupAction(
        any(),
        any(),
        isMember: any(named: 'isMember'),
      ),
    ).thenAnswer((_) async {});
    final list = MockGroupList();
    final group = GroupModel(
      id: 'g',
      name: 'Group',
      createdBy: 'me',
      createdAt: DateTime.utc(2026),
    );
    GroupDetailsCubit create() => GroupDetailsCubit(
      services,
      group,
      list,
      MockMediaCache(),
      audioCompressionService: MockCompression(),
      outgoingCoordinator: coordinator,
      currentUserIdProvider: () => 'me',
    );
    final a = create();
    final adapter = HoldingAdapter<GroupMessageModel>();
    final optimistic = GroupMessageModel(
      id: 'cid',
      clientMessageId: 'cid',
      groupId: 'g',
      senderId: 'me',
      senderName: 'Me',
      text: '',
      messageType: 'voice',
      createdAt: DateTime.utc(2026),
      voiceUrl: '/local/voice.wav',
    );
    coordinator.enqueue(
      OutgoingPayload<GroupMessageModel>(
        key: const OutgoingKey('me', 'group', 'g', 'cid'),
        optimistic: optimistic,
        text: '',
        messageType: 'voice',
        voiceFile: File('/local/voice.wav'),
      ),
      adapter,
    );
    adapter.progress!(0.6);
    expect(a.cachedMessages.single.id, 'cid');
    a.isMember = false;
    await a.close();
    final b = create();
    expect(b.cachedMessages.single.voiceUrl, '/local/voice.wav');
    expect(b.uploadProgressMap['cid'], 0.6);
    expect(adapter.uploads, 1);
    adapter.gate.complete();
    await settle();
    adapter.ack.complete(optimistic.copyWith(id: 'server'));
    await settle();
    expect(b.cachedMessages.single.id, 'server');
    b.isMember = false;
    await b.close();
  });
}
