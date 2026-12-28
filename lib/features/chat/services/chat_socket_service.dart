import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/token_storage.dart';
import '../models/chat_models.dart';
import 'socket_connector_stub.dart'
    if (dart.library.io) 'socket_connector_io.dart'
    if (dart.library.js_interop) 'socket_connector_web.dart';

/// Hàm tạo kênh WebSocket phục vụ kết nối thật và kiểm thử.
typedef ChatWebSocketFactory =
    WebSocketChannel Function({
      required Uri uri,
      String? accessToken,
    });

/// Trạng thái kết nối của kênh trò chuyện thời gian thực.
enum ChatSocketState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  authFailed,
  banned,
}

/// Quản lý kết nối WebSocket `/api/v1/ws/chat`, heartbeat, outbox và tự kết nối lại.
class ChatSocketService extends ChangeNotifier {
  ChatSocketService({
    required this._tokenStorage,
    ChatWebSocketFactory? channelFactory,
    String Function({String? token})? wsUrlBuilder,
    this.heartbeatInterval = const Duration(seconds: 25),
    this.baseReconnectDelay = const Duration(seconds: 1),
    this.maxReconnectDelay = const Duration(seconds: 30),
    this.onAuthFailed,
    this.onBanned,
  }) : _channelFactory = channelFactory ?? connectChatWebSocket,
       _wsUrlBuilder =
           wsUrlBuilder ??
           (({String? token}) => AppConfig.resolveWsUrl(token: token));

  static const int closeCodeUnauthorized = 4401;
  static const int closeCodeBanned = 4403;

  final TokenStorage _tokenStorage;
  final ChatWebSocketFactory _channelFactory;
  final String Function({String? token}) _wsUrlBuilder;
  final Duration heartbeatInterval;
  final Duration baseReconnectDelay;
  final Duration maxReconnectDelay;
  final VoidCallback? onAuthFailed;
  final VoidCallback? onBanned;

  final StreamController<WsEvent> _eventController =
      StreamController<WsEvent>.broadcast();
  final Map<String, Map<String, dynamic>> _outbox =
      <String, Map<String, dynamic>>{};
  final Random _random = Random();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  ChatSocketState _state = ChatSocketState.disconnected;
  int _reconnectAttempt = 0;
  int _connectionGeneration = 0;
  int? _lastCloseCode;
  String? _lastErrorMessage;
  bool _manualDisconnect = true;
  bool _isStartingConnect = false;
  bool _disposed = false;

  Stream<WsEvent> get events => _eventController.stream;
  ChatSocketState get state => _state;
  bool get isConnected => _state == ChatSocketState.connected;
  bool get isReconnecting => _state == ChatSocketState.reconnecting;
  bool get isConnecting => _state == ChatSocketState.connecting;
  int? get lastCloseCode => _lastCloseCode;
  String? get lastErrorMessage => _lastErrorMessage;
  int get reconnectAttempt => _reconnectAttempt;
  Set<String> get pendingClientMessageIds => Set<String>.unmodifiable(_outbox.keys);

  /// Sinh mã `client_message_id` ngắn gọn, duy nhất trong phạm vi thiết bị (tối đa 64 ký tự).
  String generateClientMessageId() {
    final timestamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final randA = _random.nextInt(0x7fffffff).toRadixString(36);
    final randB = _random.nextInt(0x7fffffff).toRadixString(36);
    return 'm-$timestamp-$randA-$randB';
  }

  /// Mở kết nối WebSocket nếu chưa mở hoặc đang đóng.
  Future<void> connect({bool resetBackoff = true}) async {
    if (_disposed) return;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    if (resetBackoff) {
      _reconnectAttempt = 0;
    }

    if (_state == ChatSocketState.connected ||
        _state == ChatSocketState.connecting ||
        _isStartingConnect) {
      return;
    }

    _isStartingConnect = true;
    final generation = ++_connectionGeneration;
    final String? accessToken;
    try {
      accessToken = await _tokenStorage.getAccessToken();
    } finally {
      _isStartingConnect = false;
    }
    if (_disposed || _manualDisconnect || generation != _connectionGeneration) {
      return;
    }
    if (accessToken == null || accessToken.trim().isEmpty) {
      _setState(ChatSocketState.disconnected);
      return;
    }

    _lastErrorMessage = null;
    _setState(
      _reconnectAttempt > 0
          ? ChatSocketState.reconnecting
          : ChatSocketState.connecting,
    );

    WebSocketChannel channel;
    try {
      final uri = Uri.parse(_wsUrlBuilder(token: accessToken));
      channel = _channelFactory(uri: uri, accessToken: accessToken);
      await channel.ready;
    } catch (_) {
      if (_disposed || _manualDisconnect || generation != _connectionGeneration) {
        return;
      }
      _lastErrorMessage = 'Không thể kết nối kênh tin nhắn.';
      _scheduleReconnect();
      return;
    }

    if (_disposed || _manualDisconnect || generation != _connectionGeneration) {
      unawaited(_safeCloseChannel(channel));
      return;
    }

    _channel = channel;
    _reconnectAttempt = 0;
    _lastCloseCode = null;
    _lastErrorMessage = null;
    _setState(ChatSocketState.connected);
    _startHeartbeat();

    _subscription = channel.stream.listen(
      (raw) => _handleIncoming(raw, generation),
      onError: (Object error) => _handleStreamError(error, generation),
      onDone: () => _handleStreamDone(channel, generation),
      cancelOnError: false,
    );

    _flushOutbox();
  }

  /// Chủ động đóng kết nối và dừng toàn bộ lịch tự kết nối lại.
  Future<void> disconnect({bool clearOutbox = false}) async {
    _manualDisconnect = true;
    _connectionGeneration++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stopHeartbeat();
    if (clearOutbox) {
      _outbox.clear();
    }

    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();

    final ch = _channel;
    _channel = null;
    await _safeCloseChannel(ch);

    _reconnectAttempt = 0;
    if (!_disposed) {
      _setState(ChatSocketState.disconnected);
    }
  }

  /// Xóa toàn bộ tin nhắn đang chờ gửi lại trong outbox (ví dụ khi đổi tài khoản).
  void clearOutbox() {
    _outbox.clear();
  }

  /// Gửi tin nhắn qua WebSocket và lưu tạm vào outbox theo `client_message_id` để chống trùng/gửi lại.
  bool sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;

    final payload = <String, dynamic>{
      'conversation_id': conversationId,
      'client_message_id': clientMessageId,
      'text': trimmed,
    };
    _outbox[clientMessageId] = payload;

    return _sendRawEvent(
      WsEvent(event: 'message.send', data: payload),
    );
  }

  /// Xóa tin khỏi outbox cục bộ (ví dụ khi người dùng bỏ qua hoặc đã nhận ack).
  void acknowledgeOutbox(String clientMessageId) {
    _outbox.remove(clientMessageId);
  }

  /// Tính thời gian chờ reconnect theo exponential backoff.
  @visibleForTesting
  Duration computeReconnectDelay(int attempt) {
    final safeAttempt = attempt < 0 ? 0 : attempt;
    final factor = 1 << (safeAttempt > 10 ? 10 : safeAttempt);
    final rawMs = baseReconnectDelay.inMilliseconds * factor;
    final cappedMs = rawMs > maxReconnectDelay.inMilliseconds
        ? maxReconnectDelay.inMilliseconds
        : rawMs;
    return Duration(milliseconds: cappedMs);
  }

  void _handleIncoming(dynamic raw, int generation) {
    if (_disposed || generation != _connectionGeneration) return;
    final event = WsEvent.tryParse(raw);
    if (event == null) return;

    if (event.event == 'ping') {
      _sendRawEvent(const WsEvent(event: 'pong'));
      return;
    }
    if (event.event == 'pong') {
      return;
    }
    if (event.event == 'message.ack') {
      final clientId = event.data['client_message_id']?.toString();
      if (clientId != null && clientId.isNotEmpty) {
        _outbox.remove(clientId);
      }
    }

    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  void _handleStreamError(Object error, int generation) {
    if (_disposed || generation != _connectionGeneration) return;
    _lastErrorMessage = 'Mất kết nối kênh tin nhắn.';
  }

  void _handleStreamDone(WebSocketChannel channel, int generation) {
    if (_disposed || generation != _connectionGeneration) return;
    _stopHeartbeat();
    _subscription?.cancel();
    _subscription = null;
    if (identical(_channel, channel)) {
      _channel = null;
    }

    final closeCode = channel.closeCode;
    _lastCloseCode = closeCode;

    if (_manualDisconnect) {
      _setState(ChatSocketState.disconnected);
      return;
    }

    if (closeCode == closeCodeUnauthorized) {
      _manualDisconnect = true;
      _lastErrorMessage = 'Phiên đăng nhập đã hết hạn.';
      _setState(ChatSocketState.authFailed);
      onAuthFailed?.call();
      return;
    }

    if (closeCode == closeCodeBanned) {
      _manualDisconnect = true;
      _outbox.clear();
      _lastErrorMessage = 'Tài khoản của bạn đã bị khóa.';
      _setState(ChatSocketState.banned);
      onBanned?.call();
      return;
    }

    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _manualDisconnect) return;
    _stopHeartbeat();
    _reconnectTimer?.cancel();

    final delay = computeReconnectDelay(_reconnectAttempt);
    _reconnectAttempt++;
    _setState(ChatSocketState.reconnecting);

    _reconnectTimer = Timer(delay, () {
      if (_disposed || _manualDisconnect) return;
      unawaited(connect(resetBackoff: false));
    });
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (_disposed || _state != ChatSocketState.connected) return;
      _sendRawEvent(const WsEvent(event: 'ping'));
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _flushOutbox() {
    if (_state != ChatSocketState.connected || _outbox.isEmpty) return;
    final entries = List<Map<String, dynamic>>.from(_outbox.values);
    for (final payload in entries) {
      _sendRawEvent(WsEvent(event: 'message.send', data: payload));
    }
  }

  bool _sendRawEvent(WsEvent event) {
    final channel = _channel;
    if (channel == null || _state != ChatSocketState.connected) {
      return false;
    }
    try {
      channel.sink.add(event.toJsonString());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeCloseChannel(WebSocketChannel? channel) async {
    if (channel == null) return;
    try {
      await channel.sink.close();
    } catch (_) {
      // Bỏ qua lỗi khi đóng socket đã bị ngắt sẵn.
    }
  }

  void _setState(ChatSocketState next) {
    if (_state == next) return;
    _state = next;
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _manualDisconnect = true;
    _connectionGeneration++;
    _reconnectTimer?.cancel();
    _stopHeartbeat();
    _subscription?.cancel();
    unawaited(_safeCloseChannel(_channel));
    _channel = null;
    unawaited(_eventController.close());
    super.dispose();
  }
}
