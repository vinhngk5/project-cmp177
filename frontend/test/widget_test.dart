import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Khởi động ứng dụng chuyển sang màn hình đăng nhập khi chưa có phiên', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final tokenStorage = TokenStorage(
      prefs: await SharedPreferences.getInstance(),
    );
    final apiClient = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1')),
    );

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      StudentMarketApp(
        tokenStorage: tokenStorage,
        apiClient: apiClient,
      ),
    );

    expect(find.text('Đang kiểm tra phiên...'), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.text('Chợ Đồ Cũ Sinh Viên'), findsOneWidget);
    expect(find.text('Chào bạn quay lại 👋'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.text('Tiếp tục với Google'), findsOneWidget);
    expect(find.text('Đăng ký tài khoản mới'), findsOneWidget);
  });
}
