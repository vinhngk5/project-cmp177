import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/features/chat/models/chat_models.dart';
import 'package:campus_exchange/features/chat/providers/chat_provider.dart';
import 'package:campus_exchange/features/chat/screens/chat_room_screen.dart';
import 'package:campus_exchange/features/chat/screens/conversation_list_screen.dart';
import 'package:campus_exchange/features/chat/services/chat_repository.dart';
import 'package:campus_exchange/features/chat/services/chat_socket_service.dart';
import 'package:campus_exchange/features/shell/badge_provider.dart';
import 'package:campus_exchange/features/transactions/models/transaction_models.dart';
import 'package:campus_exchange/features/transactions/screens/create_review_screen.dart';
import 'package:campus_exchange/features/transactions/screens/pending_reviews_screen.dart';
import 'package:campus_exchange/features/transactions/services/transaction_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _jsonResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
    },
  );
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this.onAdd, this.onClose);

  final void Function(dynamic data) onAdd;
  final Future<dynamic> Function(int? code, String? reason) onClose;
  final Completer<void> _done = Completer<void>();

  @override
  void add(dynamic data) => onAdd(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      onAdd(item);
    }
  }

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    if (!_done.isCompleted) {
      _done.complete();
    }
    return onClose(closeCode, closeReason);
  }

  @override
  Future<dynamic> get done => _done.future;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel();

  final StreamController<dynamic> incoming =
      StreamController<dynamic>.broadcast();
  final List<Map<String, dynamic>> sentEvents = <Map<String, dynamic>>[];

  int? _closeCode;
  String? _closeReason;
  late final _FakeWebSocketSink _sink = _FakeWebSocketSink(
    (data) {
      if (data is String) {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          sentEvents.add(Map<String, dynamic>.from(decoded));
        }
      }
    },
    (code, reason) async {
      _closeCode = code;
      _closeReason = reason;
      if (!incoming.isClosed) {
        await incoming.close();
      }
    },
  );

  void emitServerEvent(Map<String, dynamic> event) {
    incoming.add(jsonEncode(event));
  }

  Future<void> closeFromServer({int? code, String? reason}) async {
    _closeCode = code;
    _closeReason = reason;
    if (!incoming.isClosed) {
      await incoming.close();
    }
  }

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready async {}

  @override
  WebSocketSink get sink => _sink;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapTestApp(
  Widget home, {
  Size surfaceSize = const Size(360, 640),
  double textScaleFactor = 1.0,
  List<InheritedProvider<dynamic>> providers =
      const <InheritedProvider<dynamic>>[],
}) {
  final widget = MaterialApp(
    theme: AppTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        textScaler: TextScaler.linear(textScaleFactor),
      ),
      child: home,
    ),
  );
  if (providers.isEmpty) return widget;
  return MultiProvider(providers: providers, child: widget);
}

ApiClient _makeApiClient(
  Future<ResponseBody> Function(RequestOptions options) handler, {
  TokenStorage? tokenStorage,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test.local/api/v1'))
    ..httpClientAdapter = _FakeAdapter(handler);
  return ApiClient(
    dio: dio,
    refreshDio: dio,
    tokenStorage: tokenStorage ?? TokenStorage(),
    baseUrl: 'http://test.local/api/v1',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      TokenStorage.accessTokenKey: 'tok-valid',
      TokenStorage.refreshTokenKey: 'ref-valid',
    });
  });

  group('Models parsing', () {
    test('ConversationSummary backward-compatible defaults and full fields', () {
      final minimal = ConversationSummary.fromJson(<String, dynamic>{
        'id': 'c1',
        'product_id': 'p1',
        'product_title': 'Sách cũ',
        'other_participant': <String, dynamic>{
          'id': 'u2',
          'display_name': 'Lan',
        },
        'last_message': null,
        'unread_count': 2,
      });
      expect(minimal.productCoverImageUrl, isNull);
      expect(minimal.productPriceVnd, 0);
      expect(minimal.productStatus, 'AVAILABLE');
      expect(minimal.buyerId, isNull);
      expect(minimal.sellerId, isNull);

      final full = ConversationSummary.fromJson(<String, dynamic>{
        'id': 'c2',
        'product_id': 'p2',
        'product_title': 'Bàn học gỗ',
        'other_participant': <String, dynamic>{
          'id': 'u3',
          'display_name': 'Minh',
        },
        'last_message': <String, dynamic>{
          'text': 'Còn không bạn?',
          'created_at': '2026-12-25T07:00:00Z',
        },
        'unread_count': 1,
        'product_cover_image_url': '/api/v1/files/f1/content',
        'product_price_vnd': 150000,
        'product_status': 'SOLD',
        'buyer_id': 'b1',
        'seller_id': 's1',
      });
      expect(full.productCoverImageUrl, '/api/v1/files/f1/content');
      expect(full.productPriceVnd, 150000);
      expect(full.isProductSold, isTrue);
      expect(full.isBuyer('b1'), isTrue);
      expect(full.isSeller('s1'), isTrue);
    });

    test('Transaction models parse cleanly', () {
      final conf = PurchaseConfirmationItem.fromJson(<String, dynamic>{
        'id': 'cf1',
        'product_id': 'p1',
        'product_title': 'Đèn bàn LED',
        'conversation_id': 'c1',
        'buyer_id': 'b1',
        'buyer_display_name': 'An',
        'seller_id': 's1',
        'seller_display_name': 'Bình',
        'status': 'COMPLETED',
        'has_review': true,
        'created_at': '2026-12-25T06:00:00Z',
        'decided_at': '2026-12-25T06:30:00Z',
      });
      expect(conf.isCompleted, isTrue);
      expect(conf.hasReview, isTrue);
      expect(conf.decidedAt, isNotNull);

      final pending = PendingReviewItem.fromJson(<String, dynamic>{
        'confirmation_id': 'cf2',
        'product_id': 'p2',
        'product_title': 'Casio fx-580',
        'seller': <String, dynamic>{'id': 's2', 'display_name': 'Hùng'},
        'completed_at': '2026-12-25T05:00:00Z',
        'can_review': true,
      });
      expect(pending.seller.displayName, 'Hùng');
      expect(pending.canReview, isTrue);
    });
  });

  group('ChatSocketService', () {
    test('sends heartbeat ping, replies pong, tracks outbox and ack', () async {
      final channels = <_FakeWebSocketChannel>[];
      final service = ChatSocketService(
        tokenStorage: TokenStorage(),
        heartbeatInterval: const Duration(milliseconds: 60),
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(service.dispose);

      await service.connect();
      expect(service.isConnected, isTrue);
      expect(channels, hasLength(1));
      final ch = channels.first;

      final dispatched = service.sendMessage(
        conversationId: 'conv-1',
        clientMessageId: 'cli-1',
        text: '  Xin chào  ',
      );
      expect(dispatched, isTrue);
      expect(service.pendingClientMessageIds, contains('cli-1'));
      expect(ch.sentEvents.last['event'], 'message.send');
      expect(ch.sentEvents.last['data']['text'], 'Xin chào');

      ch.emitServerEvent(<String, dynamic>{'event': 'ping', 'data': {}});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ch.sentEvents.any((e) => e['event'] == 'pong'), isTrue);

      final received = <WsEvent>[];
      final sub = service.events.listen(received.add);
      addTearDown(sub.cancel);

      ch.emitServerEvent(<String, dynamic>{
        'event': 'message.ack',
        'data': <String, dynamic>{
          'client_message_id': 'cli-1',
          'message_id': 'msg-1',
          'status': 'SENT',
          'created_at': '2026-12-25T07:00:00Z',
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.pendingClientMessageIds, isEmpty);
      expect(received.single.event, 'message.ack');

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(ch.sentEvents.any((e) => e['event'] == 'ping'), isTrue);
    });

    test('computes exponential backoff and stops on 4401 / 4403', () async {
      final service = ChatSocketService(
        tokenStorage: TokenStorage(),
        baseReconnectDelay: const Duration(seconds: 1),
        maxReconnectDelay: const Duration(seconds: 30),
        channelFactory: ({required uri, accessToken}) =>
            _FakeWebSocketChannel(),
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(service.dispose);

      expect(service.computeReconnectDelay(0), const Duration(seconds: 1));
      expect(service.computeReconnectDelay(1), const Duration(seconds: 2));
      expect(service.computeReconnectDelay(2), const Duration(seconds: 4));
      expect(service.computeReconnectDelay(5), const Duration(seconds: 30));
      expect(service.computeReconnectDelay(10), const Duration(seconds: 30));

      var authFailedCalled = false;
      final channels4401 = <_FakeWebSocketChannel>[];
      final s4401 = ChatSocketService(
        tokenStorage: TokenStorage(),
        baseReconnectDelay: const Duration(milliseconds: 30),
        onAuthFailed: () => authFailedCalled = true,
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels4401.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(s4401.dispose);
      await s4401.connect();
      await channels4401.first.closeFromServer(code: 4401);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(authFailedCalled, isTrue);
      expect(s4401.state, ChatSocketState.authFailed);
      expect(channels4401, hasLength(1));

      var bannedCalled = false;
      final channels4403 = <_FakeWebSocketChannel>[];
      final s4403 = ChatSocketService(
        tokenStorage: TokenStorage(),
        baseReconnectDelay: const Duration(milliseconds: 30),
        onBanned: () => bannedCalled = true,
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels4403.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(s4403.dispose);
      await s4403.connect();
      await channels4403.first.closeFromServer(code: 4403);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(bannedCalled, isTrue);
      expect(s4403.state, ChatSocketState.banned);
      expect(channels4403, hasLength(1));
    });

    test('concurrent connect opens single channel and disconnect(clearOutbox: true) clears outbox', () async {
      final channels = <_FakeWebSocketChannel>[];
      final service = ChatSocketService(
        tokenStorage: TokenStorage(),
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(service.dispose);

      // Concurrent connect() before token read finishes must only open 1 channel
      await Future.wait(<Future<void>>[
        service.connect(),
        service.connect(),
      ]);
      expect(channels, hasLength(1));
      expect(service.isConnected, isTrue);

      // Queue message while connected, then clear on logout disconnect
      service.sendMessage(
        conversationId: 'conv-1',
        clientMessageId: 'cli-old-user',
        text: 'Tin của người dùng A',
      );
      expect(service.pendingClientMessageIds, contains('cli-old-user'));

      await service.disconnect(clearOutbox: true);
      expect(service.pendingClientMessageIds, isEmpty);

      // Reconnect must NOT flush User A's cleared message
      await service.connect();
      expect(channels, hasLength(2));
      expect(channels.last.sentEvents, isEmpty);
    });
  });

  group('ChatProvider & BadgeProvider sync', () {
    test('loads unread count, updates on message.new and clears on read', () async {
      final channels = <_FakeWebSocketChannel>[];
      final socket = ChatSocketService(
        tokenStorage: TokenStorage(),
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(socket.dispose);
      await socket.connect();

      final apiClient = _makeApiClient((options) async {
        if (options.path.endsWith('/conversations')) {
          return _jsonResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'c1',
                'product_id': 'p1',
                'product_title': 'Giáo trình Giải tích',
                'other_participant': <String, dynamic>{
                  'id': 'u2',
                  'display_name': 'Hải',
                },
                'last_message': <String, dynamic>{
                  'text': 'Sách còn không?',
                  'created_at': '2026-12-25T07:00:00Z',
                },
                'unread_count': 2,
                'product_price_vnd': 45000,
                'product_status': 'AVAILABLE',
                'buyer_id': 'u2',
                'seller_id': 'u1',
              },
            ],
            'meta': <String, dynamic>{
              'page': 1,
              'page_size': 20,
              'total_items': 1,
              'total_pages': 1,
              'has_more': false,
            },
          });
        }
        return _jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'conversation_id': 'c1',
            'unread_count': 0,
            'last_read_at': '2026-12-25T07:05:00Z',
          },
        });
      });

      final badge = BadgeProvider();
      final provider = ChatProvider(
        repository: ChatRepository(apiClient: apiClient),
        socketService: socket,
        badgeProvider: badge,
      );
      addTearDown(provider.dispose);
      addTearDown(badge.dispose);

      await provider.loadConversations();
      expect(provider.totalUnreadCount, 2);
      expect(badge.unreadChatCount, 2);

      channels.first.emitServerEvent(<String, dynamic>{
        'event': 'message.new',
        'data': <String, dynamic>{
          'conversation_id': 'c1',
          'message': <String, dynamic>{
            'id': 'm-new',
            'sender_id': 'u2',
            'type': 'TEXT',
            'text': 'Mình lấy chiều nay nhé',
            'created_at': '2026-12-25T07:02:00Z',
          },
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(badge.unreadChatCount, 3);
      expect(provider.conversations.first.lastMessage?.text, 'Mình lấy chiều nay nhé');

      await provider.markConversationRead('c1');
      expect(badge.unreadChatCount, 0);
      expect(provider.conversations.first.unreadCount, 0);
    });

    test('syncWithUser clears outbox on logout and user switch', () async {
      final channels = <_FakeWebSocketChannel>[];
      final socket = ChatSocketService(
        tokenStorage: TokenStorage(),
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(socket.dispose);

      final apiClient = _makeApiClient((options) async {
        return _jsonResponse(<String, dynamic>{
          'data': const <Map<String, dynamic>>[],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 0,
            'total_pages': 1,
            'has_more': false,
          },
        });
      });

      final provider = ChatProvider(
        repository: ChatRepository(apiClient: apiClient),
        socketService: socket,
      );
      addTearDown(provider.dispose);

      provider.syncWithUser('user-A');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      socket.sendMessage(
        conversationId: 'c-A',
        clientMessageId: 'cli-A',
        text: 'Tin riêng của A',
      );
      expect(socket.pendingClientMessageIds, contains('cli-A'));

      provider.syncWithUser('user-B');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(socket.pendingClientMessageIds, isEmpty);
      expect(channels.last.sentEvents, isEmpty);
    });
  });

  group('ConversationListScreen', () {
    testWidgets('renders items and no overflow at 360x640 textScaler 2.0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final apiClient = _makeApiClient((options) async {
        return _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'c1',
              'product_id': 'p1',
              'product_title': 'Bàn phím cơ cũ còn rất mới dùng tốt cho sinh viên IT',
              'other_participant': <String, dynamic>{
                'id': 'u2',
                'display_name': 'Nguyễn Minh Khôi',
              },
              'last_message': <String, dynamic>{
                'text': 'Chiều nay gặp ở cổng KTX khu A nha bạn!',
                'created_at': DateTime.now().toUtc().toIso8601String(),
              },
              'unread_count': 4,
              'product_price_vnd': 320000,
              'product_status': 'AVAILABLE',
              'buyer_id': 'u1',
              'seller_id': 'u2',
            },
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 1,
            'total_pages': 1,
            'has_more': false,
          },
        });
      });

      final provider = ChatProvider(
        repository: ChatRepository(apiClient: apiClient),
      );
      addTearDown(provider.dispose);

      await tester.pumpWidget(
        _wrapTestApp(
          const ConversationListScreen(autoLoad: true),
          textScaleFactor: 2.0,
          providers: <InheritedProvider<dynamic>>[
            ChangeNotifierProvider<ChatProvider>.value(value: provider),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nguyễn Minh Khôi'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('ChatRoomScreen', () {
    testWidgets(
      'buyer flow: safety banner, quick reply fills only, request confirmation, send/ack',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final channels = <_FakeWebSocketChannel>[];
        final socket = ChatSocketService(
          tokenStorage: TokenStorage(),
          channelFactory: ({required uri, accessToken}) {
            final ch = _FakeWebSocketChannel();
            channels.add(ch);
            return ch;
          },
          wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
        );
        addTearDown(socket.dispose);
        await socket.connect();

        var hasPending = false;
        final apiClient = _makeApiClient((options) async {
          if (options.path.contains('/messages')) {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'm1',
                  'conversation_id': 'c1',
                  'sender_id': 'seller-1',
                  'type': 'TEXT',
                  'text': 'Chào bạn, món này vẫn còn nhé.',
                  'client_message_id': 'sc-1',
                  'created_at': '2026-12-25T06:50:00Z',
                  'read_at': null,
                },
              ],
              'meta': <String, dynamic>{
                'next_cursor': null,
                'has_more': false,
              },
            });
          }
          if (options.path.contains('/purchase-confirmations') &&
              options.method == 'POST') {
            hasPending = true;
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'cf-1',
                'product_id': 'p1',
                'conversation_id': 'c1',
                'buyer_id': 'buyer-1',
                'seller_id': 'seller-1',
                'status': 'PENDING',
                'created_at': '2026-12-25T07:00:00Z',
              },
            }, statusCode: 201);
          }
          if (options.path.contains('/me/purchase-confirmations')) {
            return _jsonResponse(<String, dynamic>{
              'data': hasPending
                  ? <Map<String, dynamic>>[
                      <String, dynamic>{
                        'id': 'cf-1',
                        'product_id': 'p1',
                        'product_title': 'Tai nghe Sony cũ',
                        'conversation_id': 'c1',
                        'buyer_id': 'buyer-1',
                        'buyer_display_name': 'An',
                        'seller_id': 'seller-1',
                        'seller_display_name': 'Bình',
                        'status': 'PENDING',
                        'has_review': false,
                        'created_at': '2026-12-25T07:00:00Z',
                        'decided_at': null,
                      },
                    ]
                  : const <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': hasPending ? 1 : 0,
                'total_pages': 1,
                'has_more': false,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'conversation_id': 'c1',
              'unread_count': 0,
              'last_read_at': '2026-12-25T07:00:00Z',
            },
          });
        });

        final conv = ConversationSummary(
          id: 'c1',
          productId: 'p1',
          productTitle: 'Tai nghe Sony cũ',
          otherParticipant: const ChatParticipantSummary(
            id: 'seller-1',
            displayName: 'Bình',
          ),
          productPriceVnd: 250000,
          productStatus: 'AVAILABLE',
          buyerId: 'buyer-1',
          sellerId: 'seller-1',
        );

        await tester.pumpWidget(
          _wrapTestApp(
            ChatRoomScreen(
              conversationId: 'c1',
              initialConversation: conv,
              chatRepository: ChatRepository(apiClient: apiClient),
              transactionRepository: TransactionRepository(
                apiClient: apiClient,
              ),
              socketService: socket,
              currentUserId: 'buyer-1',
            ),
            textScaleFactor: 1.5,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tôi đã mua món này'), findsOneWidget);
        expect(find.text('Chào bạn, món này vẫn còn nhé.'), findsOneWidget);
        expect(find.text('Món này còn không bạn?'), findsOneWidget);

        // Chạm chip gợi ý nhanh chỉ điền vào ô nhập, không tự gửi
        await tester.tap(find.text('Món này còn không bạn?'));
        await tester.pump();
        expect(channels.first.sentEvents, isEmpty);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller?.text,
          'Món này còn không bạn?',
        );

        // Gửi tin nhắn -> optimistic sending -> ack thành sent
        await tester.tap(find.byTooltip('Gửi tin nhắn'));
        await tester.pump();
        expect(channels.first.sentEvents, hasLength(1));
        final sentClientId =
            channels.first.sentEvents.first['data']['client_message_id']
                as String;
        channels.first.emitServerEvent(<String, dynamic>{
          'event': 'message.ack',
          'data': <String, dynamic>{
            'client_message_id': sentClientId,
            'message_id': 'm-sent',
            'status': 'SENT',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        });
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);

        // Bấm nút yêu cầu xác nhận giao dịch -> chờ người bán xác nhận
        await tester.tap(find.text('Tôi đã mua món này'));
        await tester.pumpAndSettle();
        expect(find.text('Đang chờ người bán xác nhận'), findsOneWidget);

        // Đóng banner mẹo an toàn
        await tester.tap(find.byTooltip('Đóng mẹo an toàn'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Đóng mẹo an toàn'), findsNothing);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'seller flow: confirm/reject buttons, handles 409 and reconnect banner',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final channels = <_FakeWebSocketChannel>[];
        final socket = ChatSocketService(
          tokenStorage: TokenStorage(),
          baseReconnectDelay: const Duration(seconds: 10),
          channelFactory: ({required uri, accessToken}) {
            final ch = _FakeWebSocketChannel();
            channels.add(ch);
            return ch;
          },
          wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
        );
        addTearDown(socket.dispose);
        await socket.connect();

        var confirmCalls = 0;
        final apiClient = _makeApiClient((options) async {
          if (options.path.contains('/messages')) {
            return _jsonResponse(<String, dynamic>{
              'data': const <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'next_cursor': null,
                'has_more': false,
              },
            });
          }
          if (options.path.contains('/decision')) {
            confirmCalls++;
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'TRANSACTION_STATE_INVALID',
                'message': 'Đã được xử lý trước đó.',
              },
            }, statusCode: 409);
          }
          if (options.path.contains('/me/purchase-confirmations')) {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'cf-1',
                  'product_id': 'p1',
                  'product_title': 'Bàn học gấp',
                  'conversation_id': 'c1',
                  'buyer_id': 'buyer-1',
                  'buyer_display_name': 'An',
                  'seller_id': 'seller-1',
                  'seller_display_name': 'Bình',
                  'status': 'PENDING',
                  'has_review': false,
                  'created_at': '2026-12-25T07:00:00Z',
                  'decided_at': null,
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
                'total_pages': 1,
                'has_more': false,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'conversation_id': 'c1',
              'unread_count': 0,
              'last_read_at': '2026-12-25T07:00:00Z',
            },
          });
        });

        final conv = ConversationSummary(
          id: 'c1',
          productId: 'p1',
          productTitle: 'Bàn học gấp',
          otherParticipant: const ChatParticipantSummary(
            id: 'buyer-1',
            displayName: 'An',
          ),
          productPriceVnd: 120000,
          productStatus: 'AVAILABLE',
          buyerId: 'buyer-1',
          sellerId: 'seller-1',
        );

        await tester.pumpWidget(
          _wrapTestApp(
            ChatRoomScreen(
              conversationId: 'c1',
              initialConversation: conv,
              chatRepository: ChatRepository(apiClient: apiClient),
              transactionRepository: TransactionRepository(
                apiClient: apiClient,
              ),
              socketService: socket,
              currentUserId: 'seller-1',
            ),
            textScaleFactor: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Xác nhận đã bán'), findsOneWidget);
        expect(find.text('Từ chối'), findsOneWidget);
        expect(find.text('Món này vẫn còn bạn nhé.'), findsOneWidget);

        await channels.first.closeFromServer();
        await tester.pump();
        expect(find.text('Đang kết nối lại...'), findsWidgets);

        await tester.tap(find.text('Xác nhận đã bán'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(confirmCalls, 1);
        expect(
          find.text('Trạng thái giao dịch đã thay đổi trước đó. Đang cập nhật lại.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FIFO error marks oldest sending message failed and 409 PRODUCT_NOT_AVAILABLE marks sold',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final channels = <_FakeWebSocketChannel>[];
        final socket = ChatSocketService(
          tokenStorage: TokenStorage(),
          baseReconnectDelay: const Duration(seconds: 10),
          channelFactory: ({required uri, accessToken}) {
            final ch = _FakeWebSocketChannel();
            channels.add(ch);
            return ch;
          },
          wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
        );
        addTearDown(socket.dispose);
        await socket.connect();

        final apiClient = _makeApiClient((options) async {
          if (options.path.contains('/messages')) {
            return _jsonResponse(<String, dynamic>{
              'data': const <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'next_cursor': null,
                'has_more': false,
              },
            });
          }
          if (options.path.contains('/purchase-confirmations') &&
              options.method == 'POST') {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'PRODUCT_NOT_AVAILABLE',
                'message': 'Sản phẩm đã được bán cho người khác.',
              },
            }, statusCode: 409);
          }
          if (options.path.contains('/me/purchase-confirmations')) {
            return _jsonResponse(<String, dynamic>{
              'data': const <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 0,
                'total_pages': 1,
                'has_more': false,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'conversation_id': 'c1',
              'unread_count': 0,
              'last_read_at': '2026-12-25T07:00:00Z',
            },
          });
        });

        final conv = ConversationSummary(
          id: 'c1',
          productId: 'p1',
          productTitle: 'Chuột Logitech cũ',
          otherParticipant: const ChatParticipantSummary(
            id: 'seller-1',
            displayName: 'Bình',
          ),
          productPriceVnd: 180000,
          productStatus: 'AVAILABLE',
          buyerId: 'buyer-1',
          sellerId: 'seller-1',
        );

        await tester.pumpWidget(
          _wrapTestApp(
            ChatRoomScreen(
              conversationId: 'c1',
              initialConversation: conv,
              chatRepository: ChatRepository(apiClient: apiClient),
              transactionRepository: TransactionRepository(
                apiClient: apiClient,
              ),
              socketService: socket,
              currentUserId: 'buyer-1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Gửi 2 tin nhắn liên tiếp
        await tester.enterText(find.byType(TextField), 'Tin thứ nhất');
        await tester.tap(find.byTooltip('Gửi tin nhắn'));
        await tester.pump(const Duration(milliseconds: 5));
        await tester.enterText(find.byType(TextField), 'Tin thứ hai');
        await tester.tap(find.byTooltip('Gửi tin nhắn'));
        await tester.pump();

        final firstClientId =
            channels.first.sentEvents[0]['data']['client_message_id'] as String;
        final secondClientId =
            channels.first.sentEvents[1]['data']['client_message_id'] as String;

        // Server trả lỗi không thể retry -> phải đánh dấu Tin thứ nhất (FIFO) bị lỗi
        channels.first.emitServerEvent(<String, dynamic>{
          'event': 'error',
          'data': <String, dynamic>{
            'code': 'CHAT_INVALID_REQUEST',
            'message': 'Không thể gửi tin nhắn này.',
            'retryable': false,
          },
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(socket.pendingClientMessageIds, isNot(contains(firstClientId)));
        expect(socket.pendingClientMessageIds, contains(secondClientId));
        expect(find.text('Lỗi · Chạm gửi lại'), findsOneWidget);

        // Bấm Tôi đã mua món này gặp 409 PRODUCT_NOT_AVAILABLE -> chuyển sang Sản phẩm đã bán
        await tester.tap(find.text('Tôi đã mua món này'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Sản phẩm đã bán'), findsOneWidget);
        expect(find.text('Tôi đã mua món này'), findsNothing);
      },
    );

    testWidgets('reconnect banner hidden when disconnected, visible when reconnecting', (
      tester,
    ) async {
      final channels = <_FakeWebSocketChannel>[];
      final socket = ChatSocketService(
        tokenStorage: TokenStorage(),
        baseReconnectDelay: const Duration(seconds: 10),
        channelFactory: ({required uri, accessToken}) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
        wsUrlBuilder: ({token}) => 'ws://test.local/api/v1/ws/chat',
      );
      addTearDown(socket.dispose);

      // Mở khi đang disconnected (chưa từng kết nối) -> không hiện banner Đang kết nối lại...
      await tester.pumpWidget(
        _wrapTestApp(
          ChatRoomScreen(
            conversationId: 'c1',
            socketService: socket,
            currentUserId: 'buyer-1',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Đang kết nối lại...'), findsNothing);

      await tester.pump(const Duration(milliseconds: 50));
      expect(channels, hasLength(1));

      await channels.first.closeFromServer();
      await tester.pump();
      expect(find.text('Đang kết nối lại...'), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('CreateReviewScreen & PendingReviewsScreen', () {
    testWidgets(
      'CreateReviewScreen toggles tags, updates counter, submits and fits 360x640 at 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Map<String, dynamic>? submittedBody;
        var submitted = false;
        final apiClient = _makeApiClient((options) async {
          submittedBody = Map<String, dynamic>.from(options.data as Map);
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'id': 'r1',
              'confirmation_id': 'cf-1',
              'seller_id': 's1',
              'buyer_id': 'b1',
              'rating': submittedBody!['rating'],
              'comment': submittedBody!['comment'],
              'created_at': '2026-12-25T07:10:00Z',
            },
          }, statusCode: 201);
        });

        await tester.pumpWidget(
          _wrapTestApp(
            CreateReviewScreen(
              confirmationId: 'cf-1',
              args: const CreateReviewArgs(
                confirmationId: 'cf-1',
                productTitle: 'Đèn học chống cận',
                sellerName: 'Chị Thảo',
              ),
              repository: TransactionRepository(apiClient: apiClient),
              onSubmitted: () => submitted = true,
            ),
            textScaleFactor: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Giao dịch đã được hai bên xác nhận hoàn tất'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Đúng mô tả'));
        await tester.pump();
        expect(find.text('0/500'), findsOneWidget);

        await tester.tap(find.text('Đúng mô tả'));
        await tester.pump();
        expect(find.text('10/500'), findsOneWidget);

        // Xóa thủ công text -> chip Đúng mô tả phải tự bỏ chọn
        await tester.enterText(find.byType(TextField), '');
        await tester.pump();
        expect(find.text('0/500'), findsOneWidget);
        expect(
          tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Đúng mô tả')).selected,
          isFalse,
        );

        await tester.tap(find.text('Đúng mô tả'));
        await tester.pump();
        expect(find.text('10/500'), findsOneWidget);

        await tester.ensureVisible(find.bySemanticsLabel('Chọn 4 sao'));
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Chọn 4 sao'));
        await tester.pump();

        await tester.ensureVisible(find.text('Gửi đánh giá'));
        await tester.tap(find.text('Gửi đánh giá'));
        await tester.pumpAndSettle();

        expect(submitted, isTrue);
        expect(submittedBody?['rating'], 4);
        expect(submittedBody?['comment'], 'Đúng mô tả');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('PendingReviewsScreen renders list and no overflow at 2.0x', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final apiClient = _makeApiClient((options) async {
        return _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{
              'confirmation_id': 'cf-1',
              'product_id': 'p1',
              'product_title': 'Giáo trình Kinh tế vi mô bản mới',
              'seller': <String, dynamic>{'id': 's1', 'display_name': 'Tuấn'},
              'completed_at': DateTime.now().toUtc().toIso8601String(),
              'can_review': true,
            },
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 1,
            'total_pages': 1,
            'has_more': false,
          },
        });
      });

      await tester.pumpWidget(
        _wrapTestApp(
          PendingReviewsScreen(
            repository: TransactionRepository(apiClient: apiClient),
          ),
          textScaleFactor: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Giáo trình Kinh tế vi mô bản mới'), findsOneWidget);
      expect(find.text('Đánh giá 5 sao'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
