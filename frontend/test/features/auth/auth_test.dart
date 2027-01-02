import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/core/router/app_router.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/features/auth/models/auth_models.dart';
import 'package:campus_exchange/features/auth/providers/auth_provider.dart';
import 'package:campus_exchange/features/auth/screens/banned_screen.dart';
import 'package:campus_exchange/features/auth/screens/forgot_reset_password_screen.dart';
import 'package:campus_exchange/features/auth/screens/login_screen.dart';
import 'package:campus_exchange/features/auth/screens/register_screen.dart';
import 'package:campus_exchange/features/auth/screens/splash_screen.dart';
import 'package:campus_exchange/features/auth/screens/verify_email_screen.dart';
import 'package:campus_exchange/features/auth/services/auth_repository.dart';
import 'package:campus_exchange/features/auth/utils/auth_validators.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

ResponseBody _emptyResponse({int statusCode = 204}) {
  return ResponseBody.fromString(
    '',
    statusCode,
    headers: <String, List<String>>{},
  );
}

ApiClient _buildFakeClient({
  required TokenStorage tokenStorage,
  required Future<ResponseBody> Function(RequestOptions options) handler,
  VoidCallback? onAccountBanned,
  VoidCallback? onSessionExpired,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = _FakeAdapter(handler);
  return ApiClient(
    tokenStorage: tokenStorage,
    baseUrl: 'http://test/api/v1',
    dio: dio,
    onAccountBanned: onAccountBanned,
    onSessionExpired: onSessionExpired,
  );
}

void main() {
  late TokenStorage tokenStorage;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tokenStorage = TokenStorage(prefs: await SharedPreferences.getInstance());
  });

  group('AuthModels JSON parsing', () {
    test('parse AuthUser đầy đủ và kiểm tra isAdmin/isBanned/copyWith/toJson', () {
      final user = AuthUser.fromJson(<String, dynamic>{
        'id': 'u-1',
        'display_name': 'Nguyễn Minh Anh',
        'email': 'anh@student.edu.vn',
        'status': 'ACTIVE',
        'role': 'ADMIN',
        'email_verified': true,
        'created_at': '2026-12-01T10:00:00Z',
      });

      expect(user.id, 'u-1');
      expect(user.displayName, 'Nguyễn Minh Anh');
      expect(user.email, 'anh@student.edu.vn');
      expect(user.isAdmin, isTrue);
      expect(user.isBanned, isFalse);
      expect(user.emailVerified, isTrue);
      expect(user.createdAt, DateTime.utc(2026, 12, 1, 10, 0));

      final bannedCopy = user.copyWith(status: 'BANNED', role: 'USER');
      expect(bannedCopy.isBanned, isTrue);
      expect(bannedCopy.isAdmin, isFalse);

      final roundTrip = AuthUser.fromJson(user.toJson());
      expect(roundTrip, user);
    });

    test('parse LoginResult từ payload tóm tắt không có email/created_at', () {
      final result = LoginResult.fromJson(<String, dynamic>{
        'access_token': 'acc_123',
        'token_type': 'Bearer',
        'expires_in': 900,
        'refresh_token': 'ref_456',
        'refresh_expires_at': '2026-12-30T10:00:00Z',
        'user': <String, dynamic>{
          'id': 'u-2',
          'display_name': 'Sinh viên A',
          'role': 'USER',
          'status': 'ACTIVE',
          'email_verified': false,
        },
      });

      expect(result.accessToken, 'acc_123');
      expect(result.refreshToken, 'ref_456');
      expect(result.expiresIn, 900);
      expect(result.user.email, isEmpty);
      expect(result.user.createdAt, isNull);
      expect(result.user.isAdmin, isFalse);
      expect(result.toJson()['access_token'], 'acc_123');
    });

    test('parse RegisterResult và verification_required', () {
      final result = RegisterResult.fromJson(<String, dynamic>{
        'user': <String, dynamic>{
          'id': 'u-3',
          'display_name': 'Bạn mới',
          'email': 'new@student.edu.vn',
          'status': 'ACTIVE',
          'role': 'USER',
          'email_verified': false,
          'created_at': '2026-12-02T08:30:00Z',
        },
        'verification_required': true,
      });

      expect(result.verificationRequired, isTrue);
      expect(result.user.email, 'new@student.edu.vn');
      expect(result.toJson()['verification_required'], isTrue);
    });
  });

  group('AuthValidators helpers', () {
    test('maskEmail che bớt phần tên email đúng chuẩn', () {
      expect(maskEmail('vinhnguyen@gmail.com'), 'vi***@gmail.com');
      expect(maskEmail('ab@student.edu.vn'), 'a***@student.edu.vn');
      expect(maskEmail('a@x.vn'), 'a***@x.vn');
    });

    test('evaluatePasswordStrength trả đúng 3 mức', () {
      expect(evaluatePasswordStrength('').level, 0);
      expect(evaluatePasswordStrength('abc').level, 1);
      expect(evaluatePasswordStrength('Demo1234').level, 2);
      expect(evaluatePasswordStrength('DemoPass@2026').level, 3);
    });
  });

  group('AuthRepository gọi đủ 10 endpoint /auth/*', () {
    test('gọi đúng đường dẫn, method và quản lý TokenStorage', () async {
      final called = <String>[];
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          called.add('${options.method} ${options.path}');
          switch (options.path) {
            case '/auth/register':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{
                  'user': <String, dynamic>{
                    'id': 'u-1',
                    'display_name': 'Minh',
                    'email': 'minh@student.edu.vn',
                    'status': 'ACTIVE',
                    'role': 'USER',
                    'email_verified': false,
                    'created_at': '2026-12-01T00:00:00Z',
                  },
                  'verification_required': true,
                },
              }, statusCode: 201);
            case '/auth/login':
            case '/auth/oauth/google':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{
                  'access_token': 'acc_1',
                  'token_type': 'Bearer',
                  'expires_in': 900,
                  'refresh_token': 'ref_1',
                  'refresh_expires_at': '2026-12-30T00:00:00Z',
                  'user': <String, dynamic>{
                    'id': 'u-1',
                    'display_name': 'Minh',
                    'role': 'USER',
                    'status': 'ACTIVE',
                    'email_verified': true,
                  },
                },
              });
            case '/auth/refresh':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{
                  'access_token': 'acc_2',
                  'token_type': 'Bearer',
                  'expires_in': 900,
                  'refresh_token': 'ref_2',
                },
              });
            case '/auth/me':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{
                  'id': 'u-1',
                  'display_name': 'Minh',
                  'email': 'minh@student.edu.vn',
                  'status': 'ACTIVE',
                  'role': 'USER',
                  'email_verified': true,
                  'created_at': '2026-12-01T00:00:00Z',
                },
              });
            case '/auth/password/forgot':
            case '/auth/email/resend':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{'message': 'Đã tiếp nhận yêu cầu.'},
              }, statusCode: 202);
            case '/auth/password/reset':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{'password_reset': true},
              });
            case '/auth/email/verify':
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{'email_verified': true},
              });
            case '/auth/logout':
              return _emptyResponse(statusCode: 204);
            default:
              return _jsonResponse(<String, dynamic>{}, statusCode: 404);
          }
        },
      );

      final repo = AuthRepository(apiClient: client, tokenStorage: tokenStorage);

      final reg = await repo.register(
        displayName: 'Minh',
        email: 'minh@student.edu.vn',
        password: 'Password123',
        passwordConfirmation: 'Password123',
      );
      expect(reg.verificationRequired, isTrue);

      final login = await repo.login(
        email: 'minh@student.edu.vn',
        password: 'Password123',
      );
      expect(login.user.email, 'minh@student.edu.vn');
      expect(await tokenStorage.getAccessToken(), 'acc_1');

      final refreshed = await repo.refresh();
      expect(refreshed.accessToken, 'acc_2');
      expect(await tokenStorage.getRefreshToken(), 'ref_2');

      final me = await repo.getMe();
      expect(me.email, 'minh@student.edu.vn');

      expect(await repo.forgotPassword(email: 'minh@student.edu.vn'), isNotEmpty);
      expect(
        await repo.resetPassword(
          resetToken: 'reset_token_123456',
          newPassword: 'Password123',
          passwordConfirmation: 'Password123',
        ),
        isTrue,
      );
      expect(await repo.verifyEmail(verificationToken: 'verify_token_123456'), isTrue);
      expect(
        await repo.resendVerification(email: 'minh@student.edu.vn'),
        isNotEmpty,
      );
      await repo.loginWithGoogle(idToken: 'fake_google_id_token_value_123456');

      await repo.logout();
      expect(await tokenStorage.hasTokens(), isFalse);

      expect(
        called,
        containsAll(<String>[
          'POST /auth/register',
          'POST /auth/login',
          'POST /auth/refresh',
          'GET /auth/me',
          'POST /auth/password/forgot',
          'POST /auth/password/reset',
          'POST /auth/email/verify',
          'POST /auth/email/resend',
          'POST /auth/oauth/google',
          'POST /auth/logout',
        ]),
      );
    });
  });

  group('AuthProvider', () {
    test('bootstrap không có token chuyển sang unauthenticated', () async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 500),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );

      await provider.bootstrap();
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
    });

    test('bootstrap có token hợp lệ chuyển sang authenticated', () async {
      await tokenStorage.saveTokens(accessToken: 'acc_ok', refreshToken: 'ref_ok');
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/me') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'u-99',
                'display_name': 'Lan',
                'email': 'lan@student.edu.vn',
                'status': 'ACTIVE',
                'role': 'USER',
                'email_verified': true,
                'created_at': '2026-12-01T00:00:00Z',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );

      await provider.bootstrap();
      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.displayName, 'Lan');
      expect(provider.isOffline, isFalse);
    });

    test('bootstrap gặp lỗi mạng giữ initializing và bật isOffline', () async {
      await tokenStorage.saveTokens(accessToken: 'acc_ok', refreshToken: 'ref_ok');
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => throw DioException(
          requestOptions: RequestOptions(path: '/auth/me'),
          type: DioExceptionType.connectionError,
        ),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );

      await provider.bootstrap();
      expect(provider.status, AuthStatus.initializing);
      expect(provider.isOffline, isTrue);
      expect(provider.errorMessage, isNotNull);
    });

    test('login thành công, login bị ACCOUNT_BANNED và logout', () async {
      var mode = 'ok';
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/login') {
            if (mode == 'banned') {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': 'ACCOUNT_BANNED',
                  'message': 'Vi phạm quy định cộng đồng.',
                },
              }, statusCode: 403);
            }
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'access_token': 'acc_login',
                'token_type': 'Bearer',
                'expires_in': 900,
                'refresh_token': 'ref_login',
                'refresh_expires_at': '2026-12-30T00:00:00Z',
                'user': <String, dynamic>{
                  'id': 'u-1',
                  'display_name': 'Người mua Demo',
                  'role': 'USER',
                  'status': 'ACTIVE',
                  'email_verified': true,
                },
              },
            });
          }
          if (options.path == '/auth/logout') {
            return _emptyResponse(statusCode: 204);
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );

      final ok = await provider.login(
        email: 'buyer.demo@student.edu.vn',
        password: 'DemoPass123',
      );
      expect(ok, isTrue);
      expect(provider.isAuthenticated, isTrue);
      expect(provider.user?.email, 'buyer.demo@student.edu.vn');

      await provider.logout();
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
      expect(await tokenStorage.hasTokens(), isFalse);

      mode = 'banned';
      final bannedOk = await provider.login(
        email: 'bad@student.edu.vn',
        password: 'DemoPass123',
      );
      expect(bannedOk, isFalse);
      expect(provider.status, AuthStatus.banned);
      expect(provider.banReason, 'Vi phạm quy định cộng đồng.');

      // Hết hạn phiên không ghi đè trạng thái bị khóa.
      provider.markSessionExpired();
      expect(provider.status, AuthStatus.banned);
    });
  });

  group('LoginScreen UI & Demo Mode', () {
    testWidgets('hiển thị đủ form + 3 nút Demo khi demoMode=true, không overflow 390x844', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final capturedEmails = <String>[];
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          final body = options.data as Map<String, dynamic>;
          capturedEmails.add(body['email'].toString());
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'access_token': 'acc',
              'token_type': 'Bearer',
              'expires_in': 900,
              'refresh_token': 'ref',
              'refresh_expires_at': '2026-12-30T00:00:00Z',
              'user': <String, dynamic>{
                'id': 'u-demo',
                'display_name': 'Demo User',
                'role': 'USER',
                'status': 'ACTIVE',
                'email_verified': true,
              },
            },
          });
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const LoginScreen(demoMode: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chào bạn quay lại 👋'), findsOneWidget);
      expect(find.text('Đăng nhập nhanh Demo'), findsOneWidget);
      expect(find.text('Người mua'), findsOneWidget);
      expect(find.text('Người bán'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Kiểm tra validate email/mật khẩu trống.
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
      await tester.pump();
      expect(find.text('Vui lòng nhập email.'), findsOneWidget);
      expect(find.text('Vui lòng nhập mật khẩu.'), findsOneWidget);

      // Nhấn nút Google khi chưa cấu hình GOOGLE_CLIENT_ID hiện thông báo thân thiện.
      await tester.ensureVisible(find.text('Tiếp tục với Google'));
      await tester.tap(find.text('Tiếp tục với Google'));
      await tester.pump();
      expect(find.textContaining('Google Client ID'), findsOneWidget);

      // Nhấn nút Demo Người mua gọi authProvider.login() thật với backend.
      await tester.ensureVisible(find.text('Người mua'));
      await tester.tap(find.text('Người mua'));
      await tester.pumpAndSettle();
      expect(capturedEmails, contains('buyer.demo@student.edu.vn'));
      expect(provider.isAuthenticated, isTrue);
    });

    testWidgets('ẩn hộp Demo khi demoMode=false', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const LoginScreen(demoMode: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đăng nhập nhanh Demo'), findsNothing);
      expect(find.text('Người mua'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mặc định ẩn hộp đăng nhập nhanh Demo ngay cả khi DEMO_MODE bật', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đăng nhập nhanh Demo'), findsNothing);
      expect(find.text('Người mua'), findsNothing);
      expect(find.text('Người bán'), findsNothing);
      expect(find.text('Admin'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('RegisterScreen, VerifyEmailScreen, ForgotResetPasswordScreen, BannedScreen', () {
    testWidgets('RegisterScreen đo độ mạnh mật khẩu và chặn xác nhận không khớp', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const RegisterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Nguyễn An');
      await tester.enterText(fields.at(1), 'an@student.edu.vn');
      await tester.enterText(fields.at(2), 'abc');
      await tester.pump();
      expect(find.text('Độ mạnh: Yếu'), findsOneWidget);

      await tester.enterText(fields.at(2), 'Demo1234');
      await tester.pump();
      expect(find.text('Độ mạnh: Trung bình'), findsOneWidget);

      await tester.enterText(fields.at(2), 'DemoPass@2026');
      await tester.pump();
      expect(find.text('Độ mạnh: Mạnh'), findsOneWidget);

      await tester.enterText(fields.at(3), 'KhongKhop123');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.pump();
      expect(find.text('Mật khẩu xác nhận không khớp.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VerifyEmailScreen che bớt email và đếm ngược 60s', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const VerifyEmailScreen(initialEmail: 'vinhnguyen@gmail.com'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('vi***@gmail.com'), findsOneWidget);
      expect(find.text('Gửi lại mã (60s)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Gửi lại mã (58s)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ForgotResetPasswordScreen chuyển sang bước 2 sau khi gửi email', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/password/forgot') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'message': 'Nếu email hợp lệ, hướng dẫn đặt lại mật khẩu sẽ được gửi.',
              },
            }, statusCode: 202);
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ForgotResetPasswordScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'sv@student.edu.vn');
      await tester.tap(find.widgetWithText(FilledButton, 'Gửi mã đặt lại'));
      await tester.pumpAndSettle();

      expect(find.text('Đặt lại mật khẩu'), findsWidgets);
      expect(
        find.text('Nếu email hợp lệ, hướng dẫn đặt lại mật khẩu sẽ được gửi.'),
        findsOneWidget,
      );
      expect(find.text('Mã đặt lại mật khẩu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BannedScreen hiển thị lý do khóa và không có NavigationBar', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _emptyResponse(statusCode: 204),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.banned,
        initialBanReason: 'Đăng tin quảng cáo trái quy định.',
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const BannedScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tài khoản đã bị khóa'), findsOneWidget);
      expect(find.text('Đăng tin quảng cáo trái quy định.'), findsOneWidget);
      expect(find.text('Đăng xuất'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });
  });

  group('Route guards (go_router)', () {
    Future<GoRouter> pumpWithRouter(
      WidgetTester tester,
      AuthProvider provider, {
      String initialLocation = AppRoutes.home,
    }) async {
      final router = createAppRouter(provider, initialLocation: initialLocation);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('khách vào /profile bị chuyển về /login?redirect=/profile', (
      WidgetTester tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      final router = await pumpWithRouter(
        tester,
        provider,
        initialLocation: AppRoutes.home,
      );
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);

      router.go(AppRoutes.profile);
      await tester.pumpAndSettle();

      final uri = router.routeInformationProvider.value.uri;
      expect(uri.path, AppRoutes.login);
      expect(uri.queryParameters['redirect'], AppRoutes.profile);
    });

    testWidgets('user thường vào /admin về /home; admin vào /admin được phép', (
      WidgetTester tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final userProvider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'u-1',
          displayName: 'Sinh viên thường',
          email: 'sv@student.edu.vn',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );

      final userRouter = await pumpWithRouter(
        tester,
        userProvider,
        initialLocation: AppRoutes.admin,
      );
      expect(userRouter.routeInformationProvider.value.uri.path, AppRoutes.home);

      // Chuyển hướng ngoài bị chặn, đưa về /home.
      userRouter.go('/login?redirect=//evil.com');
      await tester.pumpAndSettle();
      expect(userRouter.routeInformationProvider.value.uri.path, AppRoutes.home);

      // Admin vào /admin thành công.
      final adminProvider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'u-admin',
          displayName: 'Admin Demo',
          email: 'admin@student.edu.vn',
          status: 'ACTIVE',
          role: 'ADMIN',
        ),
      );

      final adminRouter = await pumpWithRouter(
        tester,
        adminProvider,
        initialLocation: AppRoutes.admin,
      );
      expect(adminRouter.routeInformationProvider.value.uri.path, AppRoutes.admin);
      expect(find.text('Quản trị hệ thống'), findsWidgets);
    });

    testWidgets('user BANNED luôn bị chuyển về /banned', (
      WidgetTester tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final bannedProvider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.banned,
        initialBanReason: 'Spam tin đăng.',
      );

      final router = await pumpWithRouter(
        tester,
        bannedProvider,
        initialLocation: AppRoutes.home,
      );
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.banned);
      expect(find.text('Tài khoản đã bị khóa'), findsOneWidget);

      router.go(AppRoutes.login);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.banned);
    });

    testWidgets('chặn path traversal redirect /home/../admin với user thường', (
      WidgetTester tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final userProvider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'u-1',
          displayName: 'Sinh viên thường',
          email: 'sv@student.edu.vn',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );

      final router = await pumpWithRouter(
        tester,
        userProvider,
        initialLocation: '/login?redirect=/home/../admin',
      );
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);
    });
  });

  group('Regression tests for edge cases', () {
    test('bootstrap giữ trạng thái banned khi refresh trả 403 ACCOUNT_BANNED', () async {
      await tokenStorage.saveTokens(
        accessToken: 'expired_acc',
        refreshToken: 'valid_ref',
      );

      AuthProvider? providerRef;
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Token đã hết hạn.',
            },
          }, statusCode: 401);
        });
      final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'ACCOUNT_BANNED',
              'message': 'Khóa do vi phạm nghiêm trọng.',
            },
          }, statusCode: 403);
        });
      final client = ApiClient(
        tokenStorage: tokenStorage,
        baseUrl: 'http://test/api/v1',
        dio: dio,
        refreshDio: refreshDio,
        onAccountBannedWithReason: (reason) => providerRef?.markBanned(reason),
        onSessionExpired: () => providerRef?.markSessionExpired(),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );
      providerRef = provider;

      await provider.bootstrap();
      expect(provider.status, AuthStatus.banned);
      expect(provider.banReason, 'Khóa do vi phạm nghiêm trọng.');
      expect(await tokenStorage.hasTokens(), isFalse);
    });

    test('bootstrap giữ token và bật offline khi refresh gặp lỗi 503', () async {
      await tokenStorage.saveTokens(
        accessToken: 'expired_acc',
        refreshToken: 'valid_ref',
      );

      AuthProvider? providerRef;
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Token đã hết hạn.',
            },
          }, statusCode: 401);
        });
      final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'SERVICE_UNAVAILABLE',
              'message': 'Máy chủ tạm gián đoạn.',
            },
          }, statusCode: 503);
        });
      final client = ApiClient(
        tokenStorage: tokenStorage,
        baseUrl: 'http://test/api/v1',
        dio: dio,
        refreshDio: refreshDio,
        onAccountBanned: () => providerRef?.markBanned(null),
        onSessionExpired: () => providerRef?.markSessionExpired(),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
      );
      providerRef = provider;

      await provider.bootstrap();
      expect(provider.status, AuthStatus.initializing);
      expect(provider.isOffline, isTrue);
      expect(await tokenStorage.getRefreshToken(), 'valid_ref');
    });

    testWidgets('VerifyEmailScreen gửi lại mã được khi lấy email từ auth.user', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? resentEmail;
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/email/resend') {
            resentEmail = (options.data as Map<String, dynamic>)['email']?.toString();
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'message': 'Đã gửi lại mã xác minh.'},
            }, statusCode: 202);
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'u-verify',
          displayName: 'Minh',
          email: 'minh.sv@student.edu.vn',
          status: 'ACTIVE',
          role: 'USER',
          emailVerified: false,
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const VerifyEmailScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('mi***@student.edu.vn'), findsOneWidget);

      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      await tester.ensureVisible(find.text('Gửi lại mã'));
      await tester.tap(find.text('Gửi lại mã'));
      await tester.pumpAndSettle();

      expect(resentEmail, 'minh.sv@student.edu.vn');
    });

    testWidgets('LoginScreen Demo mode không overflow trên 320x640 và textScaler 1.5', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: MaterialApp(
              theme: AppTheme.light,
              home: const LoginScreen(demoMode: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    test('login ACCOUNT_BANNED qua onAccountBannedWithReason chỉ notify một lần có đủ lý do', () async {
      final observed = <(AuthStatus, String?)>[];
      AuthProvider? providerRef;
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'ACCOUNT_BANNED',
              'message': 'Tài khoản bị khóa vì lừa đảo.',
            },
          }, statusCode: 403);
        });
      final client = ApiClient(
        tokenStorage: tokenStorage,
        baseUrl: 'http://test/api/v1',
        dio: dio,
        onAccountBannedWithReason: (reason) => providerRef?.markBanned(reason),
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      providerRef = provider;
      provider.addListener(() {
        observed.add((provider.status, provider.banReason));
      });

      final ok = await provider.login(
        email: 'bad@student.edu.vn',
        password: 'DemoPass123',
      );
      expect(ok, isFalse);
      expect(provider.status, AuthStatus.banned);
      expect(provider.banReason, 'Tài khoản bị khóa vì lừa đảo.');
      final bannedEvents = observed
          .where((entry) => entry.$1 == AuthStatus.banned)
          .toList();
      expect(bannedEvents, hasLength(1));
      expect(bannedEvents.first.$2, 'Tài khoản bị khóa vì lừa đảo.');
    });

    testWidgets('SplashScreen offline bấm Thử lại gọi bootstrap và phục hồi thành công', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        TokenStorage.accessTokenKey: 'acc_ok',
        TokenStorage.refreshTokenKey: 'ref_ok',
      });
      final prefs = await SharedPreferences.getInstance();
      final storage = TokenStorage(prefs: prefs);
      var attempt = 0;
      final client = _buildFakeClient(
        tokenStorage: storage,
        handler: (options) async {
          attempt += 1;
          if (attempt == 1) {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            );
          }
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'id': 'u-1',
              'display_name': 'Minh',
              'email': 'minh@student.edu.vn',
              'status': 'ACTIVE',
              'role': 'USER',
              'email_verified': true,
              'created_at': '2026-12-01T00:00:00Z',
            },
          });
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: storage),
      );
      await tester.runAsync(() => provider.bootstrap());
      expect(provider.isOffline, isTrue);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SplashScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Thử lại'), findsOneWidget);

      await tester.ensureVisible(find.text('Thử lại'));
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      for (var i = 0; i < 5 && provider.status != AuthStatus.authenticated; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(attempt, 2);
      expect(provider.status, AuthStatus.authenticated);
      expect(provider.isOffline, isFalse);
    });

    testWidgets('RegisterScreen verificationRequired=true chuyển sang /verify-email', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/register') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'user': <String, dynamic>{
                  'id': 'u-new',
                  'display_name': 'Nguyễn An',
                  'email': 'an@student.edu.vn',
                  'status': 'ACTIVE',
                  'role': 'USER',
                  'email_verified': false,
                  'created_at': '2026-12-01T00:00:00Z',
                },
                'verification_required': true,
              },
            }, statusCode: 201);
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = createAppRouter(provider, initialLocation: AppRoutes.register);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Nguyễn An');
      await tester.enterText(fields.at(1), 'an@student.edu.vn');
      await tester.enterText(fields.at(2), 'DemoPass123');
      await tester.enterText(fields.at(3), 'DemoPass123');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, AppRoutes.verifyEmail);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['email'],
        'an@student.edu.vn',
      );
      expect(find.text('a***@student.edu.vn'), findsOneWidget);
    });

    testWidgets('RegisterScreen verificationRequired=false tự đăng nhập vào /home', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/register') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'user': <String, dynamic>{
                  'id': 'u-new2',
                  'display_name': 'Trần Bình',
                  'email': 'binh@student.edu.vn',
                  'status': 'ACTIVE',
                  'role': 'USER',
                  'email_verified': true,
                  'created_at': '2026-12-01T00:00:00Z',
                },
                'verification_required': false,
              },
            }, statusCode: 201);
          }
          if (options.path == '/auth/login') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'access_token': 'acc_new',
                'token_type': 'Bearer',
                'expires_in': 900,
                'refresh_token': 'ref_new',
                'refresh_expires_at': '2026-12-30T00:00:00Z',
                'user': <String, dynamic>{
                  'id': 'u-new2',
                  'display_name': 'Trần Bình',
                  'role': 'USER',
                  'status': 'ACTIVE',
                  'email_verified': true,
                },
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = createAppRouter(provider, initialLocation: AppRoutes.register);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Trần Bình');
      await tester.enterText(fields.at(1), 'binh@student.edu.vn');
      await tester.enterText(fields.at(2), 'DemoPass123');
      await tester.enterText(fields.at(3), 'DemoPass123');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng ký'));
      await tester.pumpAndSettle();

      expect(provider.isAuthenticated, isTrue);
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);
      expect(find.text('Xin chào, Trần Bình!'), findsOneWidget);
    });

    testWidgets('LoginScreen có ?redirect=/messages tự chuyển về /messages sau đăng nhập', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/auth/login') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'access_token': 'acc_msg',
                'token_type': 'Bearer',
                'expires_in': 900,
                'refresh_token': 'ref_msg',
                'refresh_expires_at': '2026-12-30T00:00:00Z',
                'user': <String, dynamic>{
                  'id': 'u-msg',
                  'display_name': 'Người mua',
                  'role': 'USER',
                  'status': 'ACTIVE',
                  'email_verified': true,
                },
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );
      final provider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = createAppRouter(
        provider,
        initialLocation: '/login?redirect=/messages',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: provider,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'buyer.demo@student.edu.vn');
      await tester.enterText(fields.at(1), 'DemoPass123');
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, AppRoutes.messages);
    });
  });
}
