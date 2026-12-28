import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Khởi tạo kết nối WebSocket cho thiết bị di động kèm header xác thực Bearer.
WebSocketChannel connectChatWebSocket({
  required Uri uri,
  String? accessToken,
}) {
  final headers = <String, dynamic>{};
  if (accessToken != null && accessToken.isNotEmpty) {
    headers['Authorization'] = 'Bearer $accessToken';
  }
  return IOWebSocketChannel.connect(
    uri,
    headers: headers.isEmpty ? null : headers,
  );
}
