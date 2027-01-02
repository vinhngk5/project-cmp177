import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/api_exception.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/core/router/app_router.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/core/widgets/product_card.dart';
import 'package:campus_exchange/features/auth/models/auth_models.dart';
import 'package:campus_exchange/features/auth/providers/auth_provider.dart';
import 'package:campus_exchange/features/auth/services/auth_repository.dart';
import 'package:campus_exchange/features/products/models/product_models.dart';
import 'package:campus_exchange/features/products/services/product_repository.dart';
import 'package:campus_exchange/features/profile/models/profile_models.dart';
import 'package:campus_exchange/features/profile/providers/profile_provider.dart';
import 'package:campus_exchange/features/profile/screens/edit_profile_screen.dart';
import 'package:campus_exchange/features/profile/screens/my_profile_screen.dart';
import 'package:campus_exchange/features/profile/screens/public_seller_profile_screen.dart';
import 'package:campus_exchange/features/profile/services/profile_repository.dart';
import 'package:campus_exchange/features/seller/models/seller_models.dart';
import 'package:campus_exchange/features/seller/screens/my_products_screen.dart';
import 'package:campus_exchange/features/seller/screens/post_product_wizard_screen.dart';
import 'package:campus_exchange/features/seller/services/file_repository.dart';
import 'package:campus_exchange/features/seller/services/seller_repository.dart';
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

ApiClient _buildFakeClient({
  required TokenStorage tokenStorage,
  required Future<ResponseBody> Function(RequestOptions options) handler,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = _FakeAdapter(handler);
  return ApiClient(
    tokenStorage: tokenStorage,
    baseUrl: 'http://test/api/v1',
    dio: dio,
  );
}

AuthUser _sampleUser({
  String id = 'usr_1',
  String role = 'USER',
  String displayName = 'Minh Anh',
  String email = 'minhanh@example.edu.vn',
}) {
  return AuthUser(
    id: id,
    displayName: displayName,
    email: email,
    status: 'ACTIVE',
    role: role,
    emailVerified: true,
    createdAt: DateTime.utc(2026, 12, 1),
  );
}

List<CategoryItem> _sampleCategories() => const <CategoryItem>[
  CategoryItem(id: 'cat_book', name: 'Sách & giáo trình', iconKey: 'book', sortOrder: 1),
  CategoryItem(id: 'cat_elec', name: 'Điện tử', iconKey: 'devices', sortOrder: 2),
];

ProductDetail _sampleDetailForEdit() => ProductDetail(
  id: 'prd_edit_1',
  sellerId: 'usr_1',
  title: 'Giáo trình Giải tích 1 cũ',
  description: 'Sách còn rất sạch sẽ, chưa viết ghi chú nhiều.',
  priceVnd: 55000,
  negotiable: true,
  condition: 'GOOD',
  category: const ProductCategorySummary(id: 'cat_book', name: 'Sách & giáo trình'),
  area: 'KTX Khu B',
  status: 'AVAILABLE',
  images: const <ProductImageItem>[
    ProductImageItem(
      id: 'img_row_999',
      url: 'http://test/api/v1/files/file_real_1/content',
      position: 0,
    ),
  ],
  seller: const ProductSellerDetail(
    id: 'usr_1',
    displayName: 'Minh Anh',
    reviewAverage: 4.8,
    reviewCount: 5,
  ),
  createdAt: DateTime.utc(2026, 12, 20),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('FileRepository & demo PNG helper', () {
    test('generateDemoSamplePngBytes tạo PNG hợp lệ với các chunk chuẩn', () {
      final bytes = generateDemoSamplePngBytes(variantIndex: 1, width: 16, height: 12);
      expect(bytes.sublist(0, 8), const <int>[137, 80, 78, 71, 13, 10, 26, 10]);
      final ascii = String.fromCharCodes(bytes);
      expect(ascii, contains('IHDR'));
      expect(ascii, contains('IDAT'));
      expect(ascii, contains('IEND'));
    });

    test('từ chối tệp rỗng, vượt giới hạn 5MB/2MB và sai định dạng ở client', () async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (_) async => _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}),
      );
      final repo = FileRepository(apiClient: client);

      await expectLater(
        repo.uploadImageBytes(bytes: Uint8List(0), fileName: 'empty.png'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_INVALID')),
      );

      final overProduct = Uint8List(FileRepository.maxProductImageBytes + 1);
      await expectLater(
        repo.uploadImageBytes(bytes: overProduct, fileName: 'big.png', purpose: 'product'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_TOO_LARGE')),
      );

      final overAvatar = Uint8List(FileRepository.maxAvatarImageBytes + 1);
      await expectLater(
        repo.uploadImageBytes(bytes: overAvatar, fileName: 'avatar.png', purpose: 'avatar'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_TOO_LARGE')),
      );

      await expectLater(
        repo.uploadImageBytes(bytes: Uint8List.fromList(<int>[1, 2, 3]), fileName: 'doc.pdf'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_INVALID')),
      );
    });

    test('tải ảnh multipart và xóa tệp tạm đúng hợp đồng API', () async {
      final requests = <RequestOptions>[];
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          requests.add(options);
          if (options.path == '/files/images' && options.method == 'POST') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'file_123',
                'file_name': 'sample.png',
                'mime_type': 'image/png',
                'size_bytes': 1234,
                'width': 96,
                'height': 72,
                'status': 'TEMPORARY',
                'created_at': '2026-12-25T06:00:00Z',
              },
            }, statusCode: 201);
          }
          if (options.path == '/files/file_123' && options.method == 'DELETE') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'file_id': 'file_123', 'deleted': true},
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}, statusCode: 404);
        },
      );
      final repo = FileRepository(apiClient: client);
      final uploaded = await repo.uploadImageBytes(
        bytes: generateDemoSamplePngBytes(),
        fileName: 'sample.png',
        purpose: 'avatar',
      );
      expect(uploaded.id, 'file_123');
      expect(requests.first.data, isA<FormData>());
      final form = requests.first.data as FormData;
      expect(form.fields.any((e) => e.key == 'purpose' && e.value == 'avatar'), isTrue);
      expect(form.files.any((e) => e.key == 'file'), isTrue);

      final deleted = await repo.deleteTemporaryFile('file_123');
      expect(deleted, isTrue);
    });
  });

  group('SellerRepository & ProfileRepository', () {
    test('extractFileIdFromUrl tách đúng file_id từ URL ảnh máy chủ', () {
      expect(
        extractFileIdFromUrl('http://localhost:8000/api/v1/files/abc-123/content'),
        'abc-123',
      );
      expect(
        extractFileIdFromUrl('/api/v1/files/xyz_9/content?v=1'),
        'xyz_9',
      );
      expect(extractFileIdFromUrl('https://cdn.example.com/photo.jpg'), isNull);
      expect(extractFileIdFromUrl(null), isNull);
    });

    test('SellerRepository gọi đầy đủ create, update, hide, publish, mark-sold, delete, list', () async {
      final calls = <String>[];
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          calls.add('${options.method} ${options.path}');
          if (options.path == '/products' && options.method == 'POST') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'prd_new',
                'title': 'Đèn bàn học LED',
                'price_vnd': 90000,
                'status': 'AVAILABLE',
                'created_at': '2026-12-25T06:00:00Z',
              },
            }, statusCode: 201);
          }
          if (options.path == '/products/prd_new' && options.method == 'PATCH') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'prd_new',
                'title': 'Đèn bàn học LED giảm giá',
                'price_vnd': 80000,
                'status': 'AVAILABLE',
                'updated_at': '2026-12-25T06:01:00Z',
              },
            });
          }
          if (options.path.endsWith('/hide')) {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'id': 'prd_new', 'status': 'HIDDEN'},
            });
          }
          if (options.path.endsWith('/publish')) {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'id': 'prd_new', 'status': 'AVAILABLE'},
            });
          }
          if (options.path.endsWith('/mark-sold')) {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'id': 'prd_new', 'status': 'SOLD'},
            });
          }
          if (options.path == '/products/prd_new' && options.method == 'DELETE') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'id': 'prd_new', 'status': 'DELETED'},
            });
          }
          if (options.path == '/users/me/products') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'prd_new',
                  'title': 'Đèn bàn học LED',
                  'price_vnd': 80000,
                  'status': 'AVAILABLE',
                  'cover_image_url': '/api/v1/files/f1/content',
                  'updated_at': '2026-12-25T06:01:00Z',
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
                'total_pages': 1,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}, statusCode: 404);
        },
      );

      final repo = SellerRepository(apiClient: client);
      final created = await repo.createProduct(
        const ProductCreatePayload(
          title: 'Đèn bàn học LED',
          description: 'Đèn còn sáng đều, dùng chưa được một tháng.',
          priceVnd: 90000,
          categoryId: 'cat_elec',
          condition: 'LIKE_NEW',
          area: 'Thủ Đức',
          negotiable: true,
          imageIds: <String>['f1'],
        ),
      );
      expect(created.id, 'prd_new');

      final updated = await repo.updateProduct(
        'prd_new',
        const ProductUpdatePayload(priceVnd: 80000),
      );
      expect(updated.priceVnd, 80000);

      expect((await repo.hideProduct('prd_new')).status, 'HIDDEN');
      expect((await repo.publishProduct('prd_new')).status, 'AVAILABLE');
      expect((await repo.markProductSold('prd_new')).status, 'SOLD');
      expect((await repo.deleteProduct('prd_new')).status, 'DELETED');

      final list = await repo.getMyProducts(status: 'AVAILABLE');
      expect(list.items, hasLength(1));
      expect(list.items.first.coverImageUrl, '/api/v1/files/f1/content');
      expect(list.meta.totalItems, 1);

      expect(calls, containsAll(<String>[
        'POST /products',
        'PATCH /products/prd_new',
        'POST /products/prd_new/hide',
        'POST /products/prd_new/publish',
        'POST /products/prd_new/mark-sold',
        'DELETE /products/prd_new',
        'GET /users/me/products',
      ]));
    });

    test('ProfileRepository parse đúng reviews lồng items và tính phân bố sao', () async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/usr_2/reviews') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'average_rating': 4.5,
                'review_count': 2,
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'rev_1',
                    'buyer_display_name': 'Lan Anh',
                    'rating': 5,
                    'comment': 'Giao hàng đúng hẹn!',
                    'product_title': 'Giáo trình Vật lý',
                    'created_at': '2026-12-20T09:00:00Z',
                  },
                  <String, dynamic>{
                    'id': 'rev_2',
                    'buyer_display_name': 'Quốc Bảo',
                    'rating': 4,
                    'comment': 'Sách đẹp như mô tả.',
                    'product_title': 'Máy tính Casio',
                    'created_at': '2026-12-21T09:00:00Z',
                  },
                ],
              },
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 2,
                'total_pages': 1,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}, statusCode: 404);
        },
      );

      final repo = ProfileRepository(apiClient: client);
      final result = await repo.getSellerReviews('usr_2');
      expect(result.averageRating, 4.5);
      expect(result.reviewCount, 2);
      expect(result.items, hasLength(2));
      expect(result.items.first.buyerDisplayName, 'Lan Anh');

      final dist = computeRatingDistribution(result.items);
      expect(dist[5], 1);
      expect(dist[4], 1);
      expect(dist[3], 0);
      expect(dist[2], 0);
      expect(dist[1], 0);
    });
  });

  group('PostProductWizardScreen', () {
    testWidgets('đi hết 3 bước tạo tin với ảnh minh họa nhanh và công tắc Cho tặng', (
      tester,
    ) async {
      Map<String, dynamic>? sentPayload;
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/files/images') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'file_demo_1',
                'file_name': 'demo.png',
                'mime_type': 'image/png',
                'size_bytes': 1024,
                'width': 96,
                'height': 72,
                'status': 'TEMPORARY',
                'created_at': '2026-12-25T06:00:00Z',
              },
            }, statusCode: 201);
          }
          if (options.path == '/products' && options.method == 'POST') {
            sentPayload = Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'prd_created_1',
                'title': sentPayload!['title'],
                'price_vnd': sentPayload!['price_vnd'],
                'status': 'AVAILABLE',
                'created_at': '2026-12-25T06:05:00Z',
              },
            }, statusCode: 201);
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PostProductWizardScreen(
            sellerRepository: SellerRepository(apiClient: client),
            fileRepository: FileRepository(apiClient: client),
            productRepository: ProductRepository(apiClient: client),
            initialCategories: _sampleCategories(),
            demoModeOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Thử tiếp tục khi chưa có ảnh -> hiện lỗi.
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng thêm ít nhất 1 ảnh cho sản phẩm.'), findsOneWidget);

      // Dùng ảnh minh họa nhanh.
      await tester.tap(find.text('Dùng ảnh minh họa nhanh'));
      await tester.pumpAndSettle();
      expect(find.text('Ảnh bìa'), findsOneWidget);

      // Sang bước 2.
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.text('Tiêu đề tin đăng *'), findsOneWidget);

      // Điền tiêu đề, danh mục, bật Cho tặng, khu vực, mô tả.
      await tester.enterText(
        find.byType(TextFormField).first,
        'Sách Giải tích tặng bạn học',
      );

      final catFinder = find.text('Chọn danh mục sản phẩm');
      await tester.ensureVisible(catFinder);
      await tester.pumpAndSettle();
      await tester.tap(catFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sách & giáo trình'));
      await tester.pumpAndSettle();

      final freeSwitch = find.text('Cho tặng (0 đ)');
      await tester.scrollUntilVisible(
        freeSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(freeSwitch);
      await tester.pumpAndSettle();

      final areaField = find.widgetWithText(TextFormField, 'Ví dụ: Ký túc xá khu B, Thủ Đức');
      await tester.scrollUntilVisible(
        areaField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(areaField, 'Thư viện trung tâm');

      final descField = find.widgetWithText(
        TextFormField,
        'Nêu rõ tình trạng sử dụng, phụ kiện đi kèm, lưu ý nếu có...',
      );
      await tester.scrollUntilVisible(
        descField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        descField,
        'Sách còn nguyên vẹn, mình tặng lại cho bạn nào cần.',
      );

      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();

      // Bước 3 hiển thị ProductCard xem trước và nút Đăng tin ngay.
      expect(find.byType(ProductCard), findsOneWidget);
      expect(find.text('Đăng tin ngay'), findsOneWidget);

      await tester.tap(find.text('Đăng tin ngay'));
      await tester.pumpAndSettle();

      expect(sentPayload, isNotNull);
      expect(sentPayload!['price_vnd'], 0);
      expect(sentPayload!['negotiable'], isFalse);
      expect(sentPayload!['category_id'], 'cat_book');
      expect(sentPayload!['image_ids'], <String>['file_demo_1']);
      expect(find.text('Đăng tin thành công!'), findsOneWidget);
    });

    testWidgets('chế độ chỉnh sửa giữ nguyên ảnh cũ và không gửi image_ids thừa', (
      tester,
    ) async {
      Map<String, dynamic>? patchPayload;
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/products/prd_edit_1' && options.method == 'PATCH') {
            patchPayload = Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'prd_edit_1',
                'title': patchPayload!['title'],
                'price_vnd': patchPayload!['price_vnd'],
                'status': 'AVAILABLE',
                'updated_at': '2026-12-25T06:10:00Z',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      final router = GoRouter(
        initialLocation: '/products/prd_edit_1/edit',
        routes: <RouteBase>[
          GoRoute(
            path: '/products/:id/edit',
            builder: (context, state) => PostProductWizardScreen(
              productId: state.pathParameters['id'],
              sellerRepository: SellerRepository(apiClient: client),
              fileRepository: FileRepository(apiClient: client),
              productRepository: ProductRepository(apiClient: client),
              initialProduct: _sampleDetailForEdit(),
              initialCategories: _sampleCategories(),
            ),
          ),
          GoRoute(
            path: '/products/:id',
            builder: (context, state) => const Scaffold(body: Text('DETAIL_PAGE')),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chỉnh sửa tin đăng'), findsOneWidget);
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Giáo trình Giải tích 1 đã cập nhật',
      );
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();

      expect(find.text('Lưu thay đổi'), findsOneWidget);
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();

      expect(patchPayload, isNotNull);
      expect(patchPayload!.containsKey('image_ids'), isFalse);
      expect(patchPayload!['title'], 'Giáo trình Giải tích 1 đã cập nhật');
      expect(find.text('DETAIL_PAGE'), findsOneWidget);
    });
  });

  group('MyProductsScreen', () {
    testWidgets('hiển thị 3 tab, ẩn tin và chuyển sang tab Đã bán rỗng', (
      tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/me/products') {
            final status = options.queryParameters['status'];
            if (status == 'AVAILABLE') {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'p1',
                    'title': 'Tai nghe Bluetooth cũ',
                    'price_vnd': 180000,
                    'status': 'AVAILABLE',
                    'cover_image_url': null,
                    'updated_at': '2026-12-24T12:00:00Z',
                  },
                ],
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 20,
                  'total_items': 1,
                  'total_pages': 1,
                },
              });
            }
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 0,
                'total_pages': 1,
              },
            });
          }
          if (options.path == '/products/p1/hide') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'id': 'p1', 'status': 'HIDDEN'},
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MyProductsScreen(
            repository: SellerRepository(apiClient: client),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tai nghe Bluetooth cũ'), findsOneWidget);
      expect(find.text('180.000 đ'), findsOneWidget);

      await tester.tap(find.byTooltip('Thao tác tin đăng'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ẩn tin'));
      await tester.pumpAndSettle();
      expect(find.text('Tai nghe Bluetooth cũ'), findsNothing);

      await tester.tap(find.text('Đã bán'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa món nào tìm được chủ mới'), findsOneWidget);
    });
  });

  group('Profile Screens', () {
    testWidgets('MyProfileScreen ẩn Quản trị với USER và hiện với ADMIN', (
      tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/me') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_1',
                'display_name': 'Minh Anh',
                'school': 'ĐH Bách Khoa',
                'default_area': 'Thủ Đức',
                'created_at': '2026-12-01T00:00:00Z',
              },
            });
          }
          if (options.path == '/users/usr_1') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_1',
                'display_name': 'Minh Anh',
                'review_average': 4.8,
                'review_count': 6,
                'completed_confirmations_count': 4,
                'products': <Map<String, dynamic>>[],
              },
            });
          }
          if (options.path == '/users/me/products') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 2,
                'total_pages': 1,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      final authRepo = AuthRepository(apiClient: client);
      final sellerRepo = SellerRepository(apiClient: client);
      final profileRepo = ProfileRepository(apiClient: client);

      // Normal USER
      final userAuth = AuthProvider(
        repository: authRepo,
        initialStatus: AuthStatus.authenticated,
        initialUser: _sampleUser(role: 'USER'),
      );
      final userProfile = ProfileProvider(
        profileRepository: profileRepo,
        sellerRepository: sellerRepo,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: userAuth),
            ChangeNotifierProvider<ProfileProvider>.value(value: userProfile),
            Provider<SellerRepository>.value(value: sellerRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const MyProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Minh Anh'), findsOneWidget);
      expect(find.text('Sửa hồ sơ'), findsOneWidget);
      expect(find.text('Yêu thích'), findsOneWidget);
      expect(find.text('Chờ đánh giá'), findsOneWidget);
      expect(find.text('Báo cáo của tôi'), findsOneWidget);
      expect(find.text('Quản trị'), findsNothing);
      expect(find.text('Đăng xuất'), findsOneWidget);

      // ADMIN
      final adminAuth = AuthProvider(
        repository: authRepo,
        initialStatus: AuthStatus.authenticated,
        initialUser: _sampleUser(role: 'ADMIN'),
      );
      final adminProfile = ProfileProvider(
        profileRepository: profileRepo,
        sellerRepository: sellerRepo,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: adminAuth),
            ChangeNotifierProvider<ProfileProvider>.value(value: adminProfile),
            Provider<SellerRepository>.value(value: sellerRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const MyProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quản trị'), findsOneWidget);
    });

    testWidgets('EditProfileScreen chỉ bật nút Lưu khi có thay đổi', (tester) async {
      Map<String, dynamic>? patchBody;
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/me' && options.method == 'PATCH') {
            patchBody = Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_1',
                'display_name': 'Minh Anh',
                'school': 'ĐH Khoa Học Tự Nhiên',
                'bio': 'Thích trao đổi sách cũ.',
                'default_area': 'Quận 5',
                'created_at': '2026-12-01T00:00:00Z',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      const initial = MyProfile(
        id: 'usr_1',
        displayName: 'Minh Anh',
        school: 'ĐH Bách Khoa',
        bio: 'Thích trao đổi sách cũ.',
        defaultArea: 'Quận 5',
      );
      final provider = ProfileProvider(
        profileRepository: ProfileRepository(apiClient: client),
        initialProfile: initial,
      );

      final router = GoRouter(
        initialLocation: '/profile/edit',
        routes: <RouteBase>[
          GoRoute(
            path: '/profile',
            builder: (context, state) => const Scaffold(body: Text('PROFILE_HOME')),
          ),
          GoRoute(
            path: '/profile/edit',
            builder: (context, state) => EditProfileScreen(
              profileProvider: provider,
              fileRepository: FileRepository(apiClient: client),
              initialProfile: initial,
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      final saveButton = find.widgetWithText(FilledButton, 'Lưu');
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'ĐH Khoa Học Tự Nhiên',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);

      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(patchBody, isNotNull);
      expect(patchBody!['school'], 'ĐH Khoa Học Tự Nhiên');
      expect(patchBody!.containsKey('display_name'), isFalse);
      expect(find.text('PROFILE_HOME'), findsOneWidget);
    });

    testWidgets('PublicSellerProfileScreen hiện disclaimer trường, ẩn email và hiện phân bố sao', (
      tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/usr_seller') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_seller',
                'display_name': 'Trần Quốc Huy',
                'avatar_url': null,
                'school': 'ĐH Sư Phạm Kỹ Thuật',
                'school_disclaimer': 'Thông tin do người dùng tự khai báo',
                'bio': 'Mình bán đồ phòng trọ khi chuyển nhà.',
                'created_at': '2026-11-01T00:00:00Z',
                'review_average': 4.5,
                'review_count': 2,
                'completed_confirmations_count': 3,
                'products': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'prd_pub_1',
                    'title': 'Quạt đứng Senko',
                    'price_vnd': 190000,
                    'condition': 'GOOD',
                    'cover_image_url': null,
                    'area': 'Thủ Đức',
                    'status': 'AVAILABLE',
                    'created_at': '2026-12-20T00:00:00Z',
                  },
                ],
              },
            });
          }
          if (options.path == '/users/usr_seller/products') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'prd_pub_1',
                  'title': 'Quạt đứng Senko',
                  'price_vnd': 190000,
                  'status': 'AVAILABLE',
                  'cover_image_url': null,
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
                'total_pages': 1,
              },
            });
          }
          if (options.path == '/users/usr_seller/reviews') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'average_rating': 4.5,
                'review_count': 2,
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'r1',
                    'buyer_display_name': 'Ngọc Trâm',
                    'rating': 5,
                    'comment': 'Người bán rất nhiệt tình.',
                    'product_title': 'Bàn học gấp',
                    'created_at': '2026-12-18T00:00:00Z',
                  },
                ],
              },
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
                'total_pages': 1,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}, statusCode: 404);
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PublicSellerProfileScreen(
            userId: 'usr_seller',
            repository: ProfileRepository(apiClient: client),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trần Quốc Huy'), findsOneWidget);
      expect(find.text('ĐH Sư Phạm Kỹ Thuật'), findsOneWidget);
      expect(find.text('Thông tin do người dùng tự khai báo'), findsOneWidget);
      expect(find.text('Quạt đứng Senko'), findsOneWidget);
      expect(find.textContaining('@'), findsNothing);

      await tester.tap(find.text('Đánh giá (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Ngọc Trâm'), findsOneWidget);
      expect(find.text('Người bán rất nhiệt tình.'), findsOneWidget);
      expect(find.text('5★'), findsOneWidget);
      expect(find.text('1★'), findsOneWidget);
    });
  });

  group('Route guards mới', () {
    testWidgets('khách chưa đăng nhập vào /my-products hoặc /profile/edit bị chuyển sang /login', (
      tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (_) async => _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}),
      );
      final authProvider = AuthProvider(
        repository: AuthRepository(apiClient: client),
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = createAppRouter(authProvider, initialLocation: AppRoutes.myProducts);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.login);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['redirect'],
        AppRoutes.myProducts,
      );

      router.go(AppRoutes.editProfile);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.login);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['redirect'],
        AppRoutes.editProfile,
      );
    });
  });

  group('Seller & Profile review regression tests', () {
    test('ProfileProvider.syncWithUser xóa dữ liệu cũ khi đổi trực tiếp user A sang user B', () {
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (_) async => _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}}),
      );
      final provider = ProfileProvider(
        profileRepository: ProfileRepository(apiClient: client),
        initialProfile: const MyProfile(
          id: 'usr_a',
          displayName: 'User A',
          school: 'ĐH A',
        ),
      );
      provider.syncWithUser('usr_a');
      expect(provider.profile?.displayName, 'User A');

      provider.syncWithUser('usr_b');
      expect(provider.profile, isNull);
      expect(provider.availableCount, 0);
      expect(provider.soldCount, 0);
      expect(provider.reviewCount, 0);
    });

    testWidgets('EditProfileScreen dọn avatar tạm qua Provider khi thoát không lưu', (
      tester,
    ) async {
      final deletedIds = <String>[];
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/files/images' && options.method == 'POST') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'tmp_av_99',
                'file_name': 'av.png',
                'mime_type': 'image/png',
                'size_bytes': 1024,
                'width': 128,
                'height': 128,
                'status': 'TEMPORARY',
              },
            }, statusCode: 201);
          }
          if (options.path == '/files/tmp_av_99' && options.method == 'DELETE') {
            deletedIds.add('tmp_av_99');
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'file_id': 'tmp_av_99', 'deleted': true},
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      const initial = MyProfile(id: 'usr_1', displayName: 'Minh Anh');
      final fileRepo = FileRepository(apiClient: client);
      final profileProvider = ProfileProvider(
        profileRepository: ProfileRepository(apiClient: client),
        initialProfile: initial,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<FileRepository>.value(value: fileRepo),
            ChangeNotifierProvider<ProfileProvider>.value(value: profileProvider),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const EditProfileScreen(
              initialProfile: initial,
              demoModeOverride: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.camera_alt_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dùng ảnh minh họa nhanh'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('GONE'))));
      await tester.pumpAndSettle();

      expect(deletedIds, contains('tmp_av_99'));
    });

    testWidgets('EditProfileScreen xóa trắng trường tùy chọn gửi null lên server', (
      tester,
    ) async {
      Map<String, dynamic>? patchBody;
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/me' && options.method == 'PATCH') {
            patchBody = Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_1',
                'display_name': 'Minh Anh',
                'school': null,
                'bio': null,
                'default_area': null,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );
      const initial = MyProfile(
        id: 'usr_1',
        displayName: 'Minh Anh',
        school: 'ĐH Bách Khoa',
        bio: 'Xin chào',
        defaultArea: 'Thủ Đức',
      );
      final provider = ProfileProvider(
        profileRepository: ProfileRepository(apiClient: client),
        initialProfile: initial,
      );
      final router = GoRouter(
        initialLocation: '/profile/edit',
        routes: <RouteBase>[
          GoRoute(
            path: '/profile',
            builder: (context, state) => const Scaffold(body: Text('PROFILE_OK')),
          ),
          GoRoute(
            path: '/profile/edit',
            builder: (context, state) => EditProfileScreen(
              profileProvider: provider,
              fileRepository: FileRepository(apiClient: client),
              initialProfile: initial,
            ),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(theme: AppTheme.light, routerConfig: router));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(1), '');
      await tester.enterText(find.byType(TextFormField).at(2), '');
      final areaField = find.widgetWithText(TextFormField, 'Ví dụ: Thủ Đức, Quận 10...');
      await tester.scrollUntilVisible(
        areaField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(areaField, '');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Lưu'));
      await tester.pumpAndSettle();

      expect(patchBody, isNotNull);
      expect(patchBody!.containsKey('school'), isTrue);
      expect(patchBody!['school'], isNull);
      expect(patchBody!.containsKey('bio'), isTrue);
      expect(patchBody!['bio'], isNull);
      expect(patchBody!.containsKey('default_area'), isTrue);
      expect(patchBody!['default_area'], isNull);
    });

    testWidgets('PostProductWizardScreen dọn ảnh tạm khi thoát trong lúc đang upload', (
      tester,
    ) async {
      final uploadCompleter = Completer<ResponseBody>();
      final deletedIds = <String>[];
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/files/images' && options.method == 'POST') {
            return uploadCompleter.future;
          }
          if (options.path == '/files/inflight_1' && options.method == 'DELETE') {
            deletedIds.add('inflight_1');
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'file_id': 'inflight_1', 'deleted': true},
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      final router = GoRouter(
        initialLocation: '/home',
        routes: <RouteBase>[
          GoRoute(
            path: '/home',
            builder: (context, state) => const Scaffold(body: Text('HOME_OK')),
          ),
          GoRoute(
            path: '/post',
            builder: (context, state) => PostProductWizardScreen(
              sellerRepository: SellerRepository(apiClient: client),
              fileRepository: FileRepository(apiClient: client),
              productRepository: ProductRepository(apiClient: client),
              initialCategories: _sampleCategories(),
              demoModeOverride: true,
            ),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(theme: AppTheme.light, routerConfig: router));
      await tester.pumpAndSettle();
      router.push('/post');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dùng ảnh minh họa nhanh'));
      await tester.pump();

      // Thoát trong lúc upload đang chờ phản hồi (đang có spinner nên dùng pump).
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Thoát'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('HOME_OK'), findsOneWidget);
      expect(find.byType(PostProductWizardScreen), findsNothing);

      // Hoàn tất upload sau khi màn hình đã đóng.
      uploadCompleter.complete(
        _jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'id': 'inflight_1',
            'file_name': 'demo.png',
            'mime_type': 'image/png',
            'size_bytes': 1024,
            'width': 96,
            'height': 72,
            'status': 'TEMPORARY',
          },
        }, statusCode: 201),
      );
      await tester.pumpAndSettle();

      expect(deletedIds, contains('inflight_1'));
    });

    testWidgets('PostProductWizardScreen chế độ sửa gửi đúng thứ tự image_ids khi đổi ảnh bìa', (
      tester,
    ) async {
      Map<String, dynamic>? patchPayload;
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/products/prd_reorder' && options.method == 'PATCH') {
            patchPayload = Map<String, dynamic>.from(options.data as Map);
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'prd_reorder',
                'title': patchPayload!['title'],
                'price_vnd': patchPayload!['price_vnd'],
                'status': 'AVAILABLE',
                'updated_at': '2026-12-25T06:10:00Z',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{'data': <String, dynamic>{}});
        },
      );

      final detail = ProductDetail(
        id: 'prd_reorder',
        sellerId: 'usr_1',
        title: 'Giáo trình Giải tích 1 cũ',
        description: 'Sách còn rất sạch sẽ, chưa viết ghi chú nhiều.',
        priceVnd: 55000,
        negotiable: true,
        condition: 'GOOD',
        category: const ProductCategorySummary(id: 'cat_book', name: 'Sách & giáo trình'),
        area: 'KTX Khu B',
        status: 'AVAILABLE',
        images: const <ProductImageItem>[
          ProductImageItem(
            id: 'row_1',
            url: 'http://test/api/v1/files/file_first/content',
            position: 0,
          ),
          ProductImageItem(
            id: 'row_2',
            url: 'http://test/api/v1/files/file_second/content',
            position: 1,
          ),
        ],
        seller: const ProductSellerDetail(
          id: 'usr_1',
          displayName: 'Minh Anh',
          reviewAverage: 4.8,
          reviewCount: 5,
        ),
        createdAt: DateTime.utc(2026, 12, 20),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PostProductWizardScreen(
            productId: 'prd_reorder',
            sellerRepository: SellerRepository(apiClient: client),
            fileRepository: FileRepository(apiClient: client),
            productRepository: ProductRepository(apiClient: client),
            initialProduct: detail,
            initialCategories: _sampleCategories(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final setCoverBtn = find.byTooltip('Đặt làm ảnh bìa');
      await tester.ensureVisible(setCoverBtn);
      await tester.pumpAndSettle();
      await tester.tap(setCoverBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();

      expect(patchPayload, isNotNull);
      expect(patchPayload!['image_ids'], <String>['file_second', 'file_first']);
    });

    testWidgets('PublicSellerProfileScreen hiện tổng số tin từ meta.total_items và bỏ qua phản hồi cũ', (
      tester,
    ) async {
      final oldProfileCompleter = Completer<ResponseBody>();
      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/users/usr_old') {
            return oldProfileCompleter.future;
          }
          if (options.path == '/users/usr_new') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'usr_new',
                'display_name': 'Người bán mới',
                'review_average': 5.0,
                'review_count': 3,
                'completed_confirmations_count': 3,
                'products': <Map<String, dynamic>>[],
              },
            });
          }
          if (options.path == '/users/usr_new/products') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'p1',
                  'title': 'Bàn học gỗ',
                  'price_vnd': 120000,
                  'status': 'AVAILABLE',
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 25,
                'total_pages': 2,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'average_rating': 5.0,
              'review_count': 3,
              'items': <Map<String, dynamic>>[],
            },
            'meta': <String, dynamic>{'page': 1, 'page_size': 20, 'total_items': 0, 'total_pages': 1},
          });
        },
      );

      final repo = ProfileRepository(apiClient: client);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PublicSellerProfileScreen(userId: 'usr_old', repository: repo),
        ),
      );
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PublicSellerProfileScreen(userId: 'usr_new', repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      oldProfileCompleter.complete(
        _jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'id': 'usr_old',
            'display_name': 'Người bán cũ',
            'review_average': 1.0,
            'review_count': 99,
            'completed_confirmations_count': 0,
            'products': <Map<String, dynamic>>[],
          },
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Người bán mới'), findsOneWidget);
      expect(find.text('Người bán cũ'), findsNothing);
      expect(find.text('Đang bán (25)'), findsOneWidget);
    });

    testWidgets('5 màn mới không overflow trên viewport 360x640 với textScaler 2.0', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Widget wrap(Widget child) => MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 640),
          textScaler: TextScaler.linear(2.0),
        ),
        child: MaterialApp(theme: AppTheme.light, home: child),
      );

      final client = _buildFakeClient(
        tokenStorage: TokenStorage(),
        handler: (options) async {
          if (options.path == '/files/images') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'f1',
                'file_name': 'a.png',
                'mime_type': 'image/png',
                'size_bytes': 100,
                'width': 96,
                'height': 72,
              },
            }, statusCode: 201);
          }
          if (options.path == '/users/me') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'u1',
                'display_name': 'Nguyễn Minh Anh',
                'school': 'ĐH Bách Khoa TP.HCM',
                'default_area': 'Thủ Đức',
              },
            });
          }
          if (options.path == '/users/u1') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 'u1',
                'display_name': 'Nguyễn Minh Anh',
                'review_average': 4.8,
                'review_count': 123,
                'completed_confirmations_count': 50,
              },
            });
          }
          if (options.path == '/users/s1') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'id': 's1',
                'display_name': 'Trần Quốc Huy',
                'school': 'ĐH Sư Phạm Kỹ Thuật TP.HCM',
                'school_disclaimer': 'Thông tin do người dùng tự khai báo',
                'bio': 'Chuyên bán sách giáo trình cũ.',
                'review_average': 4.8,
                'review_count': 123,
                'completed_confirmations_count': 99,
                'products': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'p1',
                    'title': 'Quạt đứng Senko cũ màu xanh dương',
                    'price_vnd': 190000,
                    'condition': 'LIKE_NEW',
                    'area': 'Thủ Đức',
                    'status': 'AVAILABLE',
                  },
                ],
              },
            });
          }
          if (options.path == '/users/s1/products') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'p1',
                  'title': 'Quạt đứng Senko cũ màu xanh dương',
                  'price_vnd': 190000,
                  'status': 'AVAILABLE',
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 25,
                'total_pages': 2,
              },
            });
          }
          if (options.path == '/users/s1/reviews') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'average_rating': 4.8,
                'review_count': 123,
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'r1',
                    'buyer_display_name': 'Ngọc Trâm',
                    'rating': 5,
                    'comment': 'Rất uy tín!',
                    'product_title': 'Bàn học gấp',
                    'created_at': '2026-12-18T00:00:00Z',
                  },
                ],
              },
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 123,
                'total_pages': 7,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[],
            'meta': <String, dynamic>{
              'page': 1,
              'page_size': 20,
              'total_items': 0,
              'total_pages': 1,
            },
          });
        },
      );

      // 1. MyProductsScreen (empty state)
      await tester.pumpWidget(
        wrap(MyProductsScreen(repository: SellerRepository(apiClient: client))),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. MyProfileScreen (ADMIN)
      final auth = AuthProvider(
        repository: AuthRepository(apiClient: client),
        initialStatus: AuthStatus.authenticated,
        initialUser: _sampleUser(id: 'u1', role: 'ADMIN'),
      );
      final prof = ProfileProvider(
        profileRepository: ProfileRepository(apiClient: client),
        sellerRepository: SellerRepository(apiClient: client),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<ProfileProvider>.value(value: prof),
            Provider<SellerRepository>.value(value: SellerRepository(apiClient: client)),
          ],
          child: wrap(const MyProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. EditProfileScreen
      const initialProfile = MyProfile(
        id: 'u1',
        displayName: 'Nguyễn Minh Anh',
        school: 'ĐH Bách Khoa',
        bio: 'Xin chào',
        defaultArea: 'Thủ Đức',
      );
      await tester.pumpWidget(
        wrap(
          EditProfileScreen(
            profileProvider: ProfileProvider(
              profileRepository: ProfileRepository(apiClient: client),
              initialProfile: initialProfile,
            ),
            fileRepository: FileRepository(apiClient: client),
            initialProfile: initialProfile,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. PublicSellerProfileScreen (cả 2 tab)
      await tester.pumpWidget(
        wrap(
          PublicSellerProfileScreen(
            userId: 's1',
            repository: ProfileRepository(apiClient: client),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final productsTab = find.text('Đang bán (25)');
      await tester.scrollUntilVisible(
        productsTab,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(productsTab, findsOneWidget);
      expect(tester.takeException(), isNull);

      final reviewsTab = find.text('Đánh giá (123)');
      await tester.tap(reviewsTab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 5. PostProductWizardScreen (bước 1, 2, 3)
      await tester.pumpWidget(
        wrap(
          PostProductWizardScreen(
            sellerRepository: SellerRepository(apiClient: client),
            fileRepository: FileRepository(apiClient: client),
            productRepository: ProductRepository(apiClient: client),
            initialCategories: _sampleCategories(),
            demoModeOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final demoBtn = find.text('Dùng ảnh minh họa nhanh');
      await tester.scrollUntilVisible(
        demoBtn,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(demoBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
