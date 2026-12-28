import 'package:web_socket_channel/web_socket_channel.dart';

/// Khởi tạo kết nối WebSocket mặc định khi nền tảng không có triển khai riêng.
WebSocketChannel connectChatWebSocket({
  required Uri uri,
  String? accessToken,
}) {
  return WebSocketChannel.connect(uri);
}
