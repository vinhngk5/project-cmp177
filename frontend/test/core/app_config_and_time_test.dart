import 'package:campus_exchange/core/config/app_config.dart';
import 'package:campus_exchange/core/utils/time_ago.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppConfig.resolveWsUrl', () {
    test('suy ra ws url từ relative path trên Web', () {
      final url = AppConfig.resolveWsUrl(
        baseUrl: '/api/v1',
        originUri: Uri.parse('http://localhost:8080/home'),
        isWeb: true,
        token: 'jwt_123',
      );

      expect(url, 'ws://localhost:8080/api/v1/ws/chat?token=jwt_123');
    });

    test('suy ra wss url từ https origin và bỏ qua cổng mặc định 443', () {
      final url = AppConfig.resolveWsUrl(
        baseUrl: '/api/v1/',
        originUri: Uri.parse('https://market.example.edu.vn:443/'),
        isWeb: true,
        token: 'abc',
      );

      expect(url, 'wss://market.example.edu.vn/api/v1/ws/chat?token=abc');
    });

    test('xử lý baseUrl gốc "/" hoặc rỗng hoặc nhiều dấu "/" cuối không sinh //', () {
      expect(
        AppConfig.resolveWsUrl(
          baseUrl: '/',
          originUri: Uri.parse('http://localhost:8080'),
          isWeb: true,
        ),
        'ws://localhost:8080/ws/chat',
      );
      expect(
        AppConfig.resolveWsUrl(
          baseUrl: '',
          originUri: Uri.parse('http://localhost:8080'),
          isWeb: true,
        ),
        'ws://localhost:8080/ws/chat',
      );
      expect(
        AppConfig.resolveWsUrl(
          baseUrl: '/api/v1///',
          originUri: Uri.parse('https://market.example.edu.vn'),
          isWeb: true,
        ),
        'wss://market.example.edu.vn/api/v1/ws/chat',
      );
    });

    test('chuyển đổi http(s) baseUrl sang ws(s) và chỉ gắn token trên Web', () {
      final nativeUrl = AppConfig.resolveWsUrl(
        baseUrl: 'http://10.0.2.2:8000/api/v1',
        isWeb: false,
        token: 'secret',
      );
      expect(nativeUrl, 'ws://10.0.2.2:8000/api/v1/ws/chat');

      final webUrl = AppConfig.resolveWsUrl(
        baseUrl: 'https://api.example.com/api/v1',
        isWeb: true,
        token: 'secret',
      );
      expect(webUrl, 'wss://api.example.com/api/v1/ws/chat?token=secret');
    });
  });

  group('AppConfig.resolveImageUrl', () {
    test('trả về null với chuỗi rỗng', () {
      expect(AppConfig.resolveImageUrl(null), isNull);
      expect(AppConfig.resolveImageUrl('   '), isNull);
    });

    test('giữ nguyên URL CDN ngoài, protocol-relative và data/blob URL', () {
      expect(
        AppConfig.resolveImageUrl('https://cdn.example.com/a.jpg'),
        'https://cdn.example.com/a.jpg',
      );
      expect(
        AppConfig.resolveImageUrl('//cdn.example.com/a.jpg', baseUrl: 'http://10.0.2.2:8000/api/v1'),
        '//cdn.example.com/a.jpg',
      );
      expect(
        AppConfig.resolveImageUrl('blob:http://localhost/123'),
        'blob:http://localhost/123',
      );
      expect(
        AppConfig.resolveImageUrl('data:image/png;base64,abc'),
        'data:image/png;base64,abc',
      );
    });

    test('chuẩn hóa cả URL tuyệt đối lẫn tương đối của tệp FastAPI theo apiBaseUrl', () {
      expect(
        AppConfig.resolveImageUrl(
          'http://backend:8000/api/v1/files/f1/content',
          baseUrl: '/api/v1',
        ),
        '/api/v1/files/f1/content',
      );

      expect(
        AppConfig.resolveImageUrl(
          'http://localhost:8000/api/v1/files/f1/content?v=2',
          baseUrl: 'http://10.0.2.2:8000/api/v1',
        ),
        'http://10.0.2.2:8000/api/v1/files/f1/content?v=2',
      );

      expect(
        AppConfig.resolveImageUrl(
          '/api/v1/files/f1/content',
          baseUrl: '/proxy/api/v1',
        ),
        '/proxy/api/v1/files/f1/content',
      );
    });

    test('giữ đường dẫn tương đối khi chạy cùng origin và ghép origin khi apiBaseUrl tuyệt đối', () {
      expect(
        AppConfig.resolveImageUrl(
          '/api/v1/files/f1/content',
          baseUrl: '/api/v1',
        ),
        '/api/v1/files/f1/content',
      );

      expect(
        AppConfig.resolveImageUrl(
          '/api/v1/files/f1/content',
          baseUrl: 'http://10.0.2.2:8000/api/v1',
        ),
        'http://10.0.2.2:8000/api/v1/files/f1/content',
      );

      expect(
        AppConfig.resolveImageUrl(
          'files/f1/content',
          baseUrl: '/api/v1/',
        ),
        '/api/v1/files/f1/content',
      );
    });
  });

  group('timeAgo', () {
    final now = DateTime.utc(2026, 12, 23, 12, 0, 0);

    test('hiển thị đầy đủ các mốc thời gian tiếng Việt', () {
      expect(timeAgo(now.subtract(const Duration(seconds: 20)), now: now), 'Vừa xong');
      expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5 phút trước');
      expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3 giờ trước');
      expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2 ngày trước');
      expect(timeAgo(now.subtract(const Duration(days: 14)), now: now), '2 tuần trước');
      expect(timeAgo(now.subtract(const Duration(days: 90)), now: now), '3 tháng trước');
      expect(timeAgo(now.subtract(const Duration(days: 400)), now: now), '1 năm trước');
    });

    test('xử lý mốc tương lai và chuỗi ISO không hợp lệ an toàn', () {
      expect(timeAgo(now.add(const Duration(minutes: 2)), now: now), 'Vừa xong');
      expect(timeAgoFromIso(null, now: now), '');
      expect(timeAgoFromIso('not-a-date', now: now), '');
      expect(timeAgoFromIso('2026-12-23T11:55:00Z', now: now), '5 phút trước');
    });
  });
}
