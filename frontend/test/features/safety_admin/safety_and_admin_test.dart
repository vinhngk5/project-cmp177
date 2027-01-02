import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/core/router/app_router.dart';
import 'package:campus_exchange/core/theme/app_colors.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/core/widgets/status_badge.dart';
import 'package:campus_exchange/features/admin/models/admin_models.dart';
import 'package:campus_exchange/features/admin/screens/admin_queue_screen.dart';
import 'package:campus_exchange/features/admin/screens/admin_report_detail_screen.dart';
import 'package:campus_exchange/features/admin/services/admin_repository.dart';
import 'package:campus_exchange/features/auth/models/auth_models.dart';
import 'package:campus_exchange/features/auth/providers/auth_provider.dart';
import 'package:campus_exchange/features/auth/services/auth_repository.dart';
import 'package:campus_exchange/features/products/models/product_models.dart';
import 'package:campus_exchange/features/products/screens/product_detail_screen.dart';
import 'package:campus_exchange/features/products/services/product_repository.dart';
import 'package:campus_exchange/features/reports/models/report_models.dart';
import 'package:campus_exchange/features/reports/screens/my_report_detail_screen.dart';
import 'package:campus_exchange/features/reports/screens/my_reports_screen.dart';
import 'package:campus_exchange/features/reports/services/report_repository.dart';
import 'package:campus_exchange/features/reports/widgets/report_product_sheet.dart';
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
  Map<String, List<String>>? extraHeaders,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
      ...?extraHeaders,
    },
  );
}

ApiClient _buildClient(
  TokenStorage tokenStorage,
  Future<ResponseBody> Function(RequestOptions options) handler,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com/api/v1'));
  dio.httpClientAdapter = _FakeAdapter(handler);
  return ApiClient(
    tokenStorage: tokenStorage,
    baseUrl: 'https://api.example.com/api/v1',
    dio: dio,
  );
}

Future<void> _setCompactLargeTextViewport(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

ProductDetail _sampleProductDetail({
  String id = 'prd-1',
  String sellerId = 'seller-1',
}) {
  return ProductDetail(
    id: id,
    title: 'Giáo trình Giải tích 1 còn mới nguyên',
    description: 'Sách mua đầu học kỳ, giữ gìn cẩn thận, không viết vẽ.',
    priceVnd: 85000,
    condition: 'LIKE_NEW',
    area: 'KTX Khu B',
    status: 'AVAILABLE',
    negotiable: true,
    sellerId: sellerId,
    category: const ProductCategorySummary(id: 'cat-1', name: 'Sách & GT'),
    images: const <ProductImageItem>[],
    seller: ProductSellerDetail(
      id: sellerId,
      displayName: 'Trần Minh Quân',
      school: 'ĐH Bách Khoa',
      reviewAverage: 4.8,
      reviewCount: 12,
    ),
    createdAt: DateTime(2026, 12, 20, 8, 30),
  );
}

void main() {
  late TokenStorage tokenStorage;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tokenStorage = TokenStorage();
  });

  group('Report & Admin Models / Validation', () {
    test('parse đủ 8 mã ReportReason kèm severity chính xác', () {
      expect(ReportReason.values.length, 8);
      expect(ReportReason.fromCode('SCAM').severity, ReportSeverity.high);
      expect(ReportReason.fromCode('PROHIBITED').severity, ReportSeverity.high);
      expect(ReportReason.fromCode('FAKE').severity, ReportSeverity.medium);
      expect(
        ReportReason.fromCode('MISLEADING').severity,
        ReportSeverity.medium,
      );
      expect(
        ReportReason.fromCode('INAPPROPRIATE').severity,
        ReportSeverity.medium,
      );
      expect(
        ReportReason.fromCode('WRONG_CATEGORY').severity,
        ReportSeverity.low,
      );
      expect(ReportReason.fromCode('SPAM').severity, ReportSeverity.low);
      expect(ReportReason.fromCode('OTHER').severity, ReportSeverity.low);
      expect(ReportReason.fromCode('UNKNOWN_XYZ'), ReportReason.other);
      expect(ReportReason.other.requiresDescription, isTrue);
      expect(ReportReason.scam.requiresDescription, isFalse);
    });

    test('validateReportDescription kiểm tra OTHER >= 10 và tối đa 500', () {
      expect(validateReportDescription(ReportReason.scam, ''), isNull);
      expect(validateReportDescription(ReportReason.spam, ' ngắn '), isNull);
      expect(
        validateReportDescription(ReportReason.other, '   123456789   '),
        isNotNull,
      );
      expect(
        validateReportDescription(ReportReason.other, '  1234567890  '),
        isNull,
      );
      expect(
        validateReportDescription(ReportReason.scam, 'a' * 501),
        isNotNull,
      );
    });

    test('validateAdminNote kiểm tra >= 5 và tối đa 1000', () {
      expect(validateAdminNote('   '), isNotNull);
      expect(validateAdminNote('1234'), isNotNull);
      expect(validateAdminNote('  12345  '), isNull);
      expect(validateAdminNote('x' * 1001), isNotNull);
    });

    test('AdminProductSnapshot parse phòng thủ khi thiếu trường hoặc sai kiểu', () {
      final empty = AdminProductSnapshot.fromJson(const <String, dynamic>{});
      expect(empty.title, '');
      expect(empty.priceVnd, 0);
      expect(empty.coverImageUrl, isNull);
      expect(empty.sellerId, isNull);
      expect(empty.condition, isNull);
      expect(empty.area, isNull);

      final fromNull = AdminProductSnapshot.fromJson(null);
      expect(fromNull.priceVnd, 0);

      final fromStringPrice = AdminProductSnapshot.fromJson(<String, dynamic>{
        'title': 'Máy tính bỏ túi',
        'price_vnd': '250000',
        'cover_image_url': '  ',
        'seller_id': 'usr-99',
        'condition': 'GOOD',
      });
      expect(fromStringPrice.title, 'Máy tính bỏ túi');
      expect(fromStringPrice.priceVnd, 250000);
      expect(fromStringPrice.coverImageUrl, isNull);
      expect(fromStringPrice.sellerId, 'usr-99');

      final fromBadPrice = AdminProductSnapshot.fromJson(<String, dynamic>{
        'price_vnd': 'not-a-number',
      });
      expect(fromBadPrice.priceVnd, 0);

      final fromDouble = AdminProductSnapshot.fromJson(<String, dynamic>{
        'price_vnd': 199000.0,
      });
      expect(fromDouble.priceVnd, 199000);
    });

    test('parse AdminReportDetail, AdminResolveResult, AdminRestoreResult', () {
      final detail = AdminReportDetail.fromJson(<String, dynamic>{
        'id': '11111111-2222-3333-4444-555555555555',
        'reporter': <String, dynamic>{
          'display_name': 'Nguyễn Văn A',
          'joined_at': '2026-01-10T08:00:00Z',
        },
        'target': <String, dynamic>{
          'type': 'PRODUCT',
          'id': 'prd-42',
          'status': 'BLOCKED',
        },
        'snapshot': <String, dynamic>{},
        'reason': 'SCAM',
        'description': 'Yêu cầu chuyển khoản cọc trước',
        'status': 'PENDING',
      });
      expect(detail.reason, ReportReason.scam);
      expect(detail.status, ReportStatus.pending);
      expect(detail.target.isBlocked, isTrue);
      expect(detail.snapshot.priceVnd, 0);

      final resolved = AdminResolveResult.fromJson(<String, dynamic>{
        'report_id': 'rep-1',
        'report_status': 'RESOLVED',
        'action': 'REMOVE_PRODUCT_AND_BAN_OWNER',
        'product_status': 'BLOCKED',
        'owner_status': 'BANNED',
        'resolved_at': '2026-12-25T07:00:00Z',
      });
      expect(resolved.action, AdminResolveAction.removeProductAndBanOwner);
      expect(resolved.ownerStatus, 'BANNED');

      final restored = AdminRestoreResult.fromJson(<String, dynamic>{
        'product_id': 'prd-42',
        'status': 'AVAILABLE',
        'restored_at': '2026-12-25T08:00:00Z',
      });
      expect(restored.status, 'AVAILABLE');
    });
  });

  group('Report & Admin Repositories', () {
    test('gửi đúng query/body cho các endpoint report và admin', () async {
      final captured = <RequestOptions>[];
      final client = _buildClient(tokenStorage, (options) async {
        captured.add(options);
        if (options.path == '/reports/products' && options.method == 'POST') {
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'id': 'rep-100',
              'product_id': 'prd-1',
              'reason': 'SCAM',
              'status': 'PENDING',
              'created_at': '2026-12-25T07:00:00Z',
            },
          }, statusCode: 201);
        }
        if (options.path == '/admin/reports') {
          return _jsonResponse(<String, dynamic>{
            'data': <dynamic>[],
            'meta': <String, dynamic>{'page': 1, 'page_size': 20, 'total_items': 0},
          });
        }
        if (options.path == '/admin/products/prd-1/restore') {
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'product_id': 'prd-1',
              'status': 'AVAILABLE',
              'restored_at': '2026-12-25T08:00:00Z',
            },
          });
        }
        if (options.path == '/admin/users/usr-1/ban') {
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'user_id': 'usr-1',
              'status': 'BANNED',
              'ban_reason': 'Lừa đảo nhiều lần',
              'banned_at': '2026-12-25T08:00:00Z',
            },
          });
        }
        return _jsonResponse(<String, dynamic>{}, statusCode: 404);
      });

      final reportRepo = ReportRepository(apiClient: client);
      final adminRepo = AdminRepository(apiClient: client);

      await reportRepo.createProductReport(
        productId: 'prd-1',
        reason: ReportReason.scam,
        description: '  Dấu hiệu lừa đảo  ',
      );
      expect(captured.last.data, <String, dynamic>{
        'product_id': 'prd-1',
        'reason': 'SCAM',
        'description': 'Dấu hiệu lừa đảo',
      });

      await adminRepo.getReports(status: 'PENDING');
      expect(captured.last.queryParameters['status'], 'PENDING');

      await adminRepo.getReports(status: null);
      expect(captured.last.queryParameters.containsKey('status'), isFalse);

      await adminRepo.restoreProduct(productId: 'prd-1', note: 'Gỡ nhầm');
      expect(captured.last.data, <String, dynamic>{'note': 'Gỡ nhầm'});

      await adminRepo.restoreProduct(productId: 'prd-1');
      expect(captured.last.data, isEmpty);

      await adminRepo.banUser(userId: 'usr-1', reason: 'Lừa đảo nhiều lần');
      expect(captured.last.data, <String, dynamic>{
        'reason': 'Lừa đảo nhiều lần',
      });
    });
  });

  group('ReportProductSheet widget tests', () {
    testWidgets('bắt buộc mô tả >= 10 ký tự khi chọn Khác và gửi thành công', (
      WidgetTester tester,
    ) async {
      await _setCompactLargeTextViewport(tester);
      Map<String, dynamic>? sentBody;
      final client = _buildClient(tokenStorage, (options) async {
        sentBody = Map<String, dynamic>.from(options.data as Map);
        return _jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'id': 'rep-other-01',
            'product_id': 'prd-1',
            'reason': 'OTHER',
            'status': 'PENDING',
            'created_at': '2026-12-25T07:00:00Z',
          },
        }, statusCode: 201);
      });
      final repo = ReportRepository(apiClient: client);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: ReportProductSheet(
                productId: 'prd-1',
                productTitle: 'Bàn học gỗ gấp gọn',
                priceVnd: 150000,
                repository: repo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Chọn lý do Khác
      final otherOption = find.text('Khác');
      await tester.ensureVisible(otherOption);
      await tester.tap(otherOption);
      await tester.pumpAndSettle();

      // Kiểm tra bộ đếm 0/500 hiển thị
      expect(find.text('0/500'), findsOneWidget);

      // Nhập ngắn hơn 10 ký tự -> báo lỗi inline
      await tester.enterText(find.byType(TextFormField), 'ngắn');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi báo cáo'));
      await tester.pumpAndSettle();
      expect(
        find.text('Vui lòng nhập mô tả tối thiểu 10 ký tự khi chọn lý do Khác.'),
        findsOneWidget,
      );
      expect(sentBody, isNull);

      // Nhập hợp lệ -> gửi thành công
      await tester.enterText(
        find.byType(TextFormField),
        'Người bán gửi thông tin sai sự thật về sản phẩm.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi báo cáo'));
      await tester.pumpAndSettle();

      expect(sentBody?['reason'], 'OTHER');
      expect(find.text('Đã gửi báo cáo thành công'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('xử lý mượt 409 REPORT_ALREADY_PENDING và 429 REPORT_RATE_LIMITED', (
      WidgetTester tester,
    ) async {
      var mode = 409;
      final client = _buildClient(tokenStorage, (_) async {
        if (mode == 409) {
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'REPORT_ALREADY_PENDING',
              'message': 'Đã có báo cáo chờ xử lý.',
            },
          }, statusCode: 409);
        }
        return _jsonResponse(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'REPORT_RATE_LIMITED',
              'message': 'Vượt hạn mức.',
            },
          },
          statusCode: 429,
          extraHeaders: <String, List<String>>{
            'retry-after': <String>['180'],
          },
        );
      });
      final repo = ReportRepository(apiClient: client);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ReportProductSheet(
              productId: 'prd-1',
              productTitle: 'Tai nghe cũ',
              priceVnd: 120000,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Có dấu hiệu lừa đảo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi báo cáo'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Bạn đã báo cáo tin đăng này trước đó và báo cáo đang chờ xử lý.',
        ),
        findsOneWidget,
      );

      // Thử trường hợp 429 kèm Retry-After 180s -> 03:00
      mode = 429;
      await tester.tap(find.text('Gửi báo cáo'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Bạn đã gửi quá số lượt báo cáo cho phép. Vui lòng thử lại sau 03:00.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('MyReportsScreen & MyReportDetailScreen', () {
    testWidgets('hiển thị danh sách báo cáo và chi tiết không overflow ở 360x640 x2', (
      WidgetTester tester,
    ) async {
      await _setCompactLargeTextViewport(tester);
      final client = _buildClient(tokenStorage, (options) async {
        if (options.path == '/me/reports') {
          return _jsonResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                'product_id': 'prd-1',
                'product_title_snapshot': 'Laptop Dell cũ giá siêu rẻ nghi lừa đảo',
                'reason': 'SCAM',
                'status': 'RESOLVED',
                'created_at': '2026-12-20T08:00:00Z',
                'resolved_at': '2026-12-21T09:30:00Z',
              },
              <String, dynamic>{
                'id': '11111111-2222-3333-4444-555555555555',
                'product_id': 'prd-2',
                'product_title_snapshot': 'Áo khoác đăng sai mục',
                'reason': 'WRONG_CATEGORY',
                'status': 'PENDING',
                'created_at': '2026-12-24T10:00:00Z',
                'resolved_at': null,
              },
            ],
            'meta': <String, dynamic>{'page': 1, 'page_size': 20, 'total_items': 2},
          });
        }
        return _jsonResponse(<String, dynamic>{}, statusCode: 404);
      });
      final repo = ReportRepository(apiClient: client);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MyReportsScreen(repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Laptop Dell cũ giá siêu rẻ nghi lừa đảo'), findsOneWidget);
      expect(find.text('Đã xử lý'), findsOneWidget);
      expect(find.text('Chờ xử lý'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MyReportDetailScreen(
              reportId: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
              repository: repo,
              initialDetail: MyReportDetail(
                id: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                productId: 'prd-1',
                rawReason: 'SCAM',
                reason: ReportReason.scam,
                description: 'Người bán bắt chuyển khoản cọc trước qua ví lạ.',
                rawStatus: 'RESOLVED',
                status: ReportStatus.resolved,
                createdAt: DateTime(2026, 12, 20, 8, 0),
                resolutionNote: 'Đã xác minh vi phạm và gỡ tin đăng.',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Đã xác minh vi phạm và gỡ tin đăng.'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Đã xác minh vi phạm và gỡ tin đăng.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('AdminQueueScreen & AdminReportDetailScreen', () {
    testWidgets('hàng đợi lọc PENDING/Tất cả và AppBar nền #1F2A2E không overflow', (
      WidgetTester tester,
    ) async {
      await _setCompactLargeTextViewport(tester);
      final requestedStatuses = <String?>[];
      final client = _buildClient(tokenStorage, (options) async {
        requestedStatuses.add(options.queryParameters['status']?.toString());
        return _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'rep-scam-0001',
              'target_type': 'PRODUCT',
              'target_id': 'prd-10',
              'reason': 'SCAM',
              'status': 'PENDING',
              'created_at': '2026-12-25T05:00:00Z',
            },
            <String, dynamic>{
              'id': 'rep-fake-0002',
              'target_type': 'PRODUCT',
              'target_id': 'prd-11',
              'reason': 'FAKE',
              'status': 'PENDING',
              'created_at': '2026-12-25T06:00:00Z',
            },
          ],
          'meta': <String, dynamic>{'page': 1, 'page_size': 20, 'total_items': 2},
        });
      });
      final repo = AdminRepository(apiClient: client);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: AdminQueueScreen(repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.backgroundColor, AppColors.adminCharcoal);
      expect(find.text('Kiểm duyệt báo cáo'), findsOneWidget);
      expect(find.text('Quản trị hệ thống'), findsOneWidget);
      expect(requestedStatuses.first, 'PENDING');
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Tất cả'));
      await tester.pumpAndSettle();
      expect(requestedStatuses.last, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'chi tiết báo cáo validate ghi chú >= 5, xác nhận xử lý, khóa 3 nút và hỗ trợ khôi phục tin BLOCKED',
      (WidgetTester tester,
    ) async {
      await _setCompactLargeTextViewport(tester);
      Map<String, dynamic>? resolveBody;
      Map<String, dynamic>? restoreBody;

      final client = _buildClient(tokenStorage, (options) async {
        if (options.path.endsWith('/resolve')) {
          resolveBody = Map<String, dynamic>.from(options.data as Map);
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'report_id': 'rep-01',
              'report_status': 'RESOLVED',
              'action': resolveBody!['action'],
              'product_status': 'BLOCKED',
              'owner_status': 'ACTIVE',
              'resolved_at': '2026-12-25T07:30:00Z',
            },
          });
        }
        if (options.path.endsWith('/restore')) {
          restoreBody = Map<String, dynamic>.from(options.data as Map);
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'product_id': 'prd-10',
              'status': 'AVAILABLE',
              'restored_at': '2026-12-25T07:35:00Z',
            },
          });
        }
        return _jsonResponse(<String, dynamic>{}, statusCode: 404);
      });
      final repo = AdminRepository(apiClient: client);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: AdminReportDetailScreen(
              reportId: 'rep-01',
              repository: repo,
              initialDetail: AdminReportDetail(
                id: 'rep-01',
                reporter: AdminReporterSummary(
                  displayName: 'Lê Thị B',
                  joinedAt: DateTime(2026, 2, 1, 9, 0),
                ),
                target: const AdminTargetSummary(
                  type: 'PRODUCT',
                  id: 'prd-10',
                  status: 'AVAILABLE',
                ),
                // Cố tình truyền snapshot thiếu trường
                snapshot: const AdminProductSnapshot(),
                rawReason: 'SCAM',
                reason: ReportReason.scam,
                description: 'Nghi lừa đảo chuyển khoản trước.',
                rawStatus: 'PENDING',
                status: ReportStatus.pending,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Snapshot trống vẫn không crash
      expect(find.text('Không có tiêu đề trong bản lưu'), findsOneWidget);
      expect(find.text('Chi tiết báo cáo'), findsOneWidget);
      expect(find.text('Khôi phục tin đăng'), findsNothing);
      expect(tester.takeException(), isNull);

      // Chưa nhập ghi chú >= 5 -> chặn gửi
      await tester.tap(find.text('Gỡ tin'));
      await tester.pumpAndSettle();
      expect(
        find.text('Vui lòng nhập ghi chú xử lý tối thiểu 5 ký tự.'),
        findsOneWidget,
      );
      expect(resolveBody, isNull);

      // Nhập ghi chú hợp lệ và xác nhận Gỡ tin
      await tester.enterText(
        find.byType(TextFormField),
        'Đã xác nhận dấu hiệu lừa đảo.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gỡ tin'));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận gỡ tin đăng?'), findsOneWidget);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();

      expect(resolveBody?['action'], 'REMOVE_PRODUCT');
      expect(resolveBody?['note'], 'Đã xác nhận dấu hiệu lừa đảo.');
      // Sau khi gỡ tin: 3 nút bị vô hiệu hóa và nút Khôi phục xuất hiện
      final detailList = find.byType(ListView);
      final lockedFinder = find.text(
        'Báo cáo này đã được xử lý nên các nút quyết định đã bị khóa.',
      );
      for (var i = 0; i < 6 && lockedFinder.evaluate().isEmpty; i++) {
        await tester.drag(detailList, const Offset(0, -250));
        await tester.pumpAndSettle();
      }
      if (lockedFinder.evaluate().isEmpty) {
        for (var i = 0; i < 6 && lockedFinder.evaluate().isEmpty; i++) {
          await tester.drag(detailList, const Offset(0, 250));
          await tester.pumpAndSettle();
        }
      }
      expect(lockedFinder, findsOneWidget);
      final rejectBtn = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Không vi phạm'),
          matching: find.byType(OutlinedButton),
        ),
      );
      final removeBtn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Gỡ tin'),
          matching: find.byType(FilledButton),
        ),
      );
      final removeBanBtn = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Gỡ tin & Khóa chủ tin'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(rejectBtn.onPressed, isNull);
      expect(removeBtn.onPressed, isNull);
      expect(removeBanBtn.onPressed, isNull);

      final restoreButton = find.text('Khôi phục tin đăng');
      for (var i = 0; i < 6 && restoreButton.evaluate().isEmpty; i++) {
        await tester.drag(detailList, const Offset(0, 250));
        await tester.pumpAndSettle();
      }
      expect(restoreButton, findsOneWidget);
      await tester.ensureVisible(restoreButton);
      await tester.pumpAndSettle();

      // Thực hiện khôi phục tin đăng
      await tester.tap(restoreButton);
      await tester.pumpAndSettle();
      expect(find.text('Khôi phục tin đăng?'), findsOneWidget);
      await tester.tap(find.text('Khôi phục'));
      await tester.pumpAndSettle();

      expect(restoreBody, isNotNull);
      expect(find.text('Khôi phục tin đăng'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('ProductDetailScreen report integration', () {
    testWidgets('ẩn nút Báo cáo với chủ tin, khách nhấn bị chuyển sang /login?redirect=', (
      WidgetTester tester,
    ) async {
      final client = _buildClient(tokenStorage, (_) async {
        return _jsonResponse(<String, dynamic>{}, statusCode: 404);
      });
      final productRepo = ProductRepository(apiClient: client);
      final reportRepo = ReportRepository(apiClient: client);
      final authRepo = AuthRepository(
        apiClient: client,
        tokenStorage: tokenStorage,
      );

      // 1) Chủ tin không thấy nút Báo cáo tin này
      final ownerAuth = AuthProvider(
        repository: authRepo,
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'seller-1',
          displayName: 'Trần Minh Quân',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: ownerAuth),
            Provider<ReportRepository>.value(value: reportRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ProductDetailScreen(
              productId: 'prd-1',
              repository: productRepo,
              initialProduct: _sampleProductDetail(sellerId: 'seller-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Báo cáo tin này'), findsNothing);

      // 2) Khách nhấn Báo cáo tin này -> /login?redirect=/products/prd-1
      final guestAuth = AuthProvider(
        repository: authRepo,
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = GoRouter(
        initialLocation: '/products/prd-1',
        routes: <RouteBase>[
          GoRoute(
            path: '/products/:id',
            builder: (context, state) => ProductDetailScreen(
              productId: state.pathParameters['id'] ?? '',
              repository: productRepo,
              initialProduct: _sampleProductDetail(sellerId: 'seller-1'),
            ),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (context, state) => Scaffold(
              body: Text(
                'LOGIN:${state.uri.queryParameters['redirect'] ?? ''}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: guestAuth),
            Provider<ReportRepository>.value(value: reportRepo),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reportButton = find.text('Báo cáo tin này');
      await tester.ensureVisible(reportButton);
      await tester.tap(reportButton);
      await tester.pumpAndSettle();

      expect(find.text('LOGIN:/products/prd-1'), findsOneWidget);
    });

    testWidgets('người dùng đã đăng nhập nhấn Báo cáo tin này mở ReportProductSheet', (
      WidgetTester tester,
    ) async {
      final client = _buildClient(tokenStorage, (_) async {
        return _jsonResponse(<String, dynamic>{}, statusCode: 404);
      });
      final productRepo = ProductRepository(apiClient: client);
      final reportRepo = ReportRepository(apiClient: client);
      final authRepo = AuthRepository(
        apiClient: client,
        tokenStorage: tokenStorage,
      );

      final buyerAuth = AuthProvider(
        repository: authRepo,
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'buyer-9',
          displayName: 'Người mua',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: buyerAuth),
            Provider<ReportRepository>.value(value: reportRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ProductDetailScreen(
              productId: 'prd-1',
              repository: productRepo,
              initialProduct: _sampleProductDetail(sellerId: 'seller-1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reportBtn = find.text('Báo cáo tin này');
      await tester.ensureVisible(reportBtn);
      await tester.pumpAndSettle();
      await tester.tap(reportBtn);
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo tin đăng'), findsOneWidget);
      expect(find.byType(ReportProductSheet), findsOneWidget);
    });
  });

  group('Review regression tests', () {
    testWidgets(
      'ReportProductSheet định dạng Retry-After theo giờ cho 429 dài và không overflow khi mở bàn phím ở 360x640 x2',
      (WidgetTester tester) async {
        await _setCompactLargeTextViewport(tester);
        var retryAfterHeader = '86400';
        final client = _buildClient(tokenStorage, (_) async {
          return _jsonResponse(
            <String, dynamic>{
              'error': <String, dynamic>{
                'code': 'REPORT_RATE_LIMITED',
                'message': 'Vượt hạn mức.',
              },
            },
            statusCode: 429,
            extraHeaders: <String, List<String>>{
              'retry-after': <String>[retryAfterHeader],
            },
          );
        });
        final repo = ReportRepository(apiClient: client);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(2.0),
                viewInsets: EdgeInsets.only(bottom: 240),
              ),
              child: Scaffold(
                body: ReportProductSheet(
                  productId: 'prd-1',
                  productTitle: 'Laptop sinh viên giá rẻ',
                  priceVnd: 5000000,
                  repository: repo,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final scamOption = find.text('Có dấu hiệu lừa đảo');
        await tester.ensureVisible(scamOption);
        await tester.pumpAndSettle();
        await tester.tap(scamOption);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gửi báo cáo'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bạn đã gửi quá số lượt báo cáo cho phép. Vui lòng thử lại sau 24 giờ.',
          ),
          findsOneWidget,
        );

        retryAfterHeader = '3660';
        await tester.tap(find.text('Gửi báo cáo'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bạn đã gửi quá số lượt báo cáo cho phép. Vui lòng thử lại sau 1 giờ 1 phút.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AdminReportDetailScreen xử lý 409 REPORT_ALREADY_RESOLVED bằng cách tải lại chi tiết, khóa nút và trả cờ refresh',
      (WidgetTester tester) async {
        bool? poppedResult;
        var detailCalls = 0;

        final client = _buildClient(tokenStorage, (options) async {
          if (options.path.endsWith('/resolve')) {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'REPORT_ALREADY_RESOLVED',
                'message': 'Báo cáo này đã được xử lý trước đó.',
              },
            }, statusCode: 409);
          }
          if (options.path == '/admin/reports/rep-race') {
            detailCalls++;
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'rep-race',
                'reporter': <String, dynamic>{
                  'display_name': 'Nguyễn C',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
                'target': <String, dynamic>{
                  'type': 'USER',
                  'id': 'usr-77',
                  'status': 'BLOCKED',
                },
                'snapshot': <String, dynamic>{
                  'title': 'Tin vi phạm',
                  'price_vnd': 100000,
                },
                'reason': 'SCAM',
                'description': 'Chuyển khoản cọc.',
                'status': 'RESOLVED',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        });
        final repo = AdminRepository(apiClient: client);

        final router = GoRouter(
          initialLocation: '/admin',
          routes: <RouteBase>[
            GoRoute(
              path: '/admin',
              builder: (context, _) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      poppedResult = await context.push<bool>(
                        '/admin/reports/rep-race',
                      );
                    },
                    child: const Text('Mở chi tiết'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/admin/reports/:id',
              builder: (context, state) => AdminReportDetailScreen(
                reportId: state.pathParameters['id'] ?? '',
                repository: repo,
                initialDetail: AdminReportDetail(
                  id: 'rep-race',
                  reporter: AdminReporterSummary(
                    displayName: 'Nguyễn C',
                    joinedAt: DateTime(2026, 1, 1),
                  ),
                  target: const AdminTargetSummary(
                    type: 'PRODUCT',
                    id: 'prd-77',
                    status: 'AVAILABLE',
                  ),
                  snapshot: const AdminProductSnapshot(
                    title: 'Tin vi phạm',
                    priceVnd: 100000,
                  ),
                  rawReason: 'SCAM',
                  reason: ReportReason.scam,
                  description: 'Chuyển khoản cọc.',
                  rawStatus: 'PENDING',
                  status: ReportStatus.pending,
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Mở chi tiết'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byType(TextFormField),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byType(TextFormField),
          'Xác minh đã có dấu hiệu lừa đảo.',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gỡ tin'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Xác nhận'));
        await tester.pumpAndSettle();

        expect(detailCalls, 1);
        expect(
          find.text('Báo cáo này đã được xử lý trước đó.'),
          findsOneWidget,
        );
        expect(find.text('Xem tin đăng hiện tại'), findsNothing);
        final removeBtn = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Gỡ tin'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(removeBtn.onPressed, isNull);

        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
        expect(poppedResult, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MyReportsScreen và AdminQueueScreen hiện lỗi phân trang ở cuối danh sách và thử lại đúng trang 2',
      (WidgetTester tester) async {
        var myReportPage2Calls = 0;
        var adminPage2Calls = 0;
        final client = _buildClient(tokenStorage, (options) async {
          final page = int.tryParse(
            options.queryParameters['page']?.toString() ?? '1',
          );
          if (options.path == '/me/reports') {
            if (page == 1) {
              return _jsonResponse(<String, dynamic>{
                'data': List<Map<String, dynamic>>.generate(
                  12,
                  (i) => <String, dynamic>{
                    'id': 'my-rep-$i',
                    'product_id': 'prd-$i',
                    'product_title_snapshot': 'Sản phẩm báo cáo #$i',
                    'reason': 'SPAM',
                    'status': 'PENDING',
                    'created_at': '2026-12-25T05:00:00Z',
                  },
                ),
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 12,
                  'total_items': 24,
                  'total_pages': 2,
                },
              });
            }
            myReportPage2Calls++;
            if (myReportPage2Calls == 1) {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': 'INTERNAL_SERVER_ERROR',
                  'message': 'Lỗi tải trang tiếp theo.',
                },
              }, statusCode: 500);
            }
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'my-rep-page2',
                  'product_id': 'prd-99',
                  'product_title_snapshot': 'Báo cáo trang 2',
                  'reason': 'FAKE',
                  'status': 'RESOLVED',
                  'created_at': '2026-12-25T06:00:00Z',
                },
              ],
              'meta': <String, dynamic>{
                'page': 2,
                'page_size': 12,
                'total_items': 13,
                'total_pages': 2,
              },
            });
          }
          if (options.path == '/admin/reports') {
            if (page == 1) {
              return _jsonResponse(<String, dynamic>{
                'data': List<Map<String, dynamic>>.generate(
                  12,
                  (i) => <String, dynamic>{
                    'id': 'adm-rep-$i',
                    'target_type': 'PRODUCT',
                    'target_id': 'prd-$i',
                    'reason': 'SCAM',
                    'status': 'PENDING',
                    'created_at': '2026-12-25T05:00:00Z',
                  },
                ),
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 12,
                  'total_items': 24,
                  'total_pages': 2,
                },
              });
            }
            adminPage2Calls++;
            if (adminPage2Calls == 1) {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': 'INTERNAL_SERVER_ERROR',
                  'message': 'Lỗi tải trang 2 admin.',
                },
              }, statusCode: 500);
            }
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'ADMPAGE2',
                  'target_type': 'PRODUCT',
                  'target_id': 'prd-99',
                  'reason': 'PROHIBITED',
                  'status': 'PENDING',
                  'created_at': '2026-12-25T06:00:00Z',
                },
              ],
              'meta': <String, dynamic>{
                'page': 2,
                'page_size': 12,
                'total_items': 13,
                'total_pages': 2,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        });

        final reportRepo = ReportRepository(apiClient: client);
        final adminRepo = AdminRepository(apiClient: client);

        // MyReportsScreen
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: MyReportsScreen(repository: reportRepo),
          ),
        );
        await tester.pumpAndSettle();

        final myList = find.byType(ListView);
        await tester.drag(myList, const Offset(0, -2500));
        await tester.pumpAndSettle();
        expect(myReportPage2Calls, 1);
        final retryBtn = find.text('Thử lại');
        await tester.ensureVisible(retryBtn);
        expect(retryBtn, findsOneWidget);
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();
        expect(myReportPage2Calls, 2);
        await tester.scrollUntilVisible(
          find.text('Báo cáo trang 2'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Báo cáo trang 2'), findsOneWidget);

        // AdminQueueScreen
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AdminQueueScreen(repository: adminRepo),
          ),
        );
        await tester.pumpAndSettle();

        final adminList = find.byType(ListView);
        await tester.drag(adminList, const Offset(0, -2500));
        await tester.pumpAndSettle();
        expect(adminPage2Calls, 1);
        final adminRetry = find.text('Thử lại');
        await tester.ensureVisible(adminRetry);
        await tester.pumpAndSettle();
        await tester.drag(adminList, const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(adminRetry, findsOneWidget);
        await tester.tap(adminRetry);
        await tester.pumpAndSettle();
        expect(adminPage2Calls, 2);
        await tester.scrollUntilVisible(
          find.text('#ADMPAGE2'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('#ADMPAGE2'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dialog Khôi phục tin đăng dispose controller an toàn trong transition và sync lại khi nhận ADMIN_ACTION_INVALID',
      (WidgetTester tester) async {
        var detailCalls = 0;
        final client = _buildClient(tokenStorage, (options) async {
          if (options.path.endsWith('/restore')) {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'ADMIN_ACTION_INVALID',
                'message': 'Tin đăng đã được khôi phục trước đó.',
              },
            }, statusCode: 400);
          }
          if (options.path == '/admin/reports/rep-restore') {
            detailCalls++;
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'rep-restore',
                'reporter': <String, dynamic>{
                  'display_name': 'Lê D',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
                'target': <String, dynamic>{
                  'type': 'PRODUCT',
                  'id': 'prd-55',
                  'status': 'AVAILABLE',
                },
                'snapshot': <String, dynamic>{
                  'title': 'Bàn phím cơ cũ',
                  'price_vnd': 450000,
                },
                'reason': 'FAKE',
                'status': 'RESOLVED',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        });
        final repo = AdminRepository(apiClient: client);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AdminReportDetailScreen(
              reportId: 'rep-restore',
              repository: repo,
              initialDetail: AdminReportDetail(
                id: 'rep-restore',
                reporter: AdminReporterSummary(
                  displayName: 'Lê D',
                  joinedAt: DateTime(2026, 1, 1),
                ),
                target: const AdminTargetSummary(
                  type: 'PRODUCT',
                  id: 'prd-55',
                  status: 'BLOCKED',
                ),
                snapshot: const AdminProductSnapshot(
                  title: 'Bàn phím cơ cũ',
                  priceVnd: 450000,
                ),
                rawReason: 'FAKE',
                reason: ReportReason.fake,
                rawStatus: 'RESOLVED',
                status: ReportStatus.resolved,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final restoreBtn = find.text('Khôi phục tin đăng');
        await tester.scrollUntilVisible(
          restoreBtn,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, -180));
        await tester.pumpAndSettle();
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          ),
          'Kiểm tra lại thấy hợp lệ',
        );
        await tester.tap(find.text('Khôi phục'));
        // Kiểm tra giữa lúc animation đóng dialog không ném lỗi controller disposed
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();

        expect(detailCalls, 1);
        expect(find.text('Khôi phục tin đăng'), findsNothing);
        expect(
          find.text('Hành động quản trị không hợp lệ.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'StatusBadge nằm sát cạnh phải trên AdminReportCard và MyReportCard',
      (WidgetTester tester) async {
        final client = _buildClient(tokenStorage, (options) async {
          if (options.path == '/me/reports') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'REP12345',
                  'product_id': 'prd-1',
                  'product_title_snapshot': 'Tai nghe Bluetooth',
                  'reason': 'SPAM',
                  'status': 'PENDING',
                  'created_at': '2026-12-25T05:00:00Z',
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'ADM12345',
                'target_type': 'PRODUCT',
                'target_id': 'prd-1',
                'reason': 'SCAM',
                'status': 'PENDING',
                'created_at': '2026-12-25T05:00:00Z',
              },
            ],
            'meta': <String, dynamic>{
              'page': 1,
              'page_size': 20,
              'total_items': 1,
            },
          });
        });
        final reportRepo = ReportRepository(apiClient: client);
        final adminRepo = AdminRepository(apiClient: client);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: MyReportsScreen(repository: reportRepo),
          ),
        );
        await tester.pumpAndSettle();
        final myCodeRect = tester.getRect(find.text('#REP12345'));
        final myBadgeRect = tester.getRect(find.text('Chờ xử lý'));
        expect(myCodeRect.left - myBadgeRect.right, greaterThan(100));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AdminQueueScreen(repository: adminRepo),
          ),
        );
        await tester.pumpAndSettle();
        final admCodeRect = tester.getRect(find.text('#ADM12345'));
        final admBadgeRect = tester.getRect(
          find.descendant(
            of: find.byType(StatusBadge),
            matching: find.text('Chờ xử lý'),
          ),
        );
        expect(admBadgeRect.left - admCodeRect.right, greaterThan(100));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
