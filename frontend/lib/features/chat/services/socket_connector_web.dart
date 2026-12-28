import 'package:web_socket_channel/web_socket_channel.dart';

/// Khởi tạo kết nối WebSocket trên trình duyệt (token được truyền qua query param của [uri]).
WebSocketChannel connectChatWebSocket({
  required Uri uri,
  String? accessToken,
}) {
  return WebSocketChannel.connect(uri);
}
