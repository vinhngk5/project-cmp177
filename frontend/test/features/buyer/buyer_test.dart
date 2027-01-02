import 'dart:async';
import 'dart:convert';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:campus_exchange/core/router/app_router.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/core/widgets/product_card.dart';
import 'package:campus_exchange/core/widgets/shimmer_skeleton.dart';
import 'package:campus_exchange/features/auth/models/auth_models.dart';
import 'package:campus_exchange/features/auth/providers/auth_provider.dart';
import 'package:campus_exchange/features/auth/screens/login_screen.dart';
import 'package:campus_exchange/features/auth/services/auth_repository.dart';
import 'package:campus_exchange/features/products/models/product_models.dart';
import 'package:campus_exchange/features/products/providers/product_feed_provider.dart';
import 'package:campus_exchange/features/products/screens/home_screen.dart';
import 'package:campus_exchange/features/products/screens/product_detail_screen.dart';
import 'package:campus_exchange/features/products/services/product_repository.dart';
import 'package:campus_exchange/features/products/services/search_history_storage.dart';
import 'package:campus_exchange/features/products/widgets/filter_bottom_sheet.dart';
import 'package:campus_exchange/features/shell/badge_provider.dart';
import 'package:campus_exchange/features/shell/main_navigation_shell.dart';
import 'package:campus_exchange/features/wishlist/models/wishlist_models.dart';
import 'package:campus_exchange/features/wishlist/providers/wishlist_provider.dart';
import 'package:campus_exchange/features/wishlist/screens/wishlist_screen.dart';
import 'package:campus_exchange/features/wishlist/services/wishlist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

Map<String, dynamic> _sampleCategoryJson(
  String id,
  String name,
  String iconKey,
  int order,
) {
  return <String, dynamic>{
    'id': id,
    'name': name,
    'icon_key': iconKey,
    'sort_order': order,
  };
}

Map<String, dynamic> _sampleProductJson({
  required String id,
  String title = 'Giáo trình Giải tích 1',
  int priceVnd = 45000,
  String condition = 'GOOD',
  String status = 'AVAILABLE',
  String? coverImageUrl,
  String area = 'Thủ Đức',
}) {
  return <String, dynamic>{
    'id': id,
    'title': title,
    'price_vnd': priceVnd,
    'condition': condition,
    'category': <String, dynamic>{'id': 'cat_books', 'name': 'Sách & GT'},
    'cover_image_url': coverImageUrl,
    'area': area,
    'seller': <String, dynamic>{
      'id': 'usr_seller_1',
      'display_name': 'Nguyễn Văn A',
      'avatar_url': null,
    },
    'status': status,
    'created_at': '2026-12-20T08:00:00Z',
  };
}

ProductDetail _sampleDetail({
  String id = 'prd_1',
  String sellerId = 'usr_seller_1',
  String status = 'AVAILABLE',
  int priceVnd = 180000,
  bool negotiable = true,
  String description =
      'Sách còn rất mới, không rách trang, có vài dòng ghi chú bằng bút chì. '
      'Phù hợp cho các bạn sinh viên năm nhất học kỳ đầu. '
      'Mình thường học ở thư viện khu A nên có thể hẹn xem sách trực tiếp. '
      'Ưu tiên bạn nào qua lấy sớm, có thể thương lượng nhẹ tiền xăng xe. '
      'Liên hệ trực tiếp qua tin nhắn để hẹn giờ gặp thuận tiện nhất nhé.',
}) {
  return ProductDetail(
    id: id,
    sellerId: sellerId,
    title: 'Máy tính Casio fx-580VN X chính hãng',
    description: description,
    priceVnd: priceVnd,
    negotiable: negotiable,
    condition: 'LIKE_NEW',
    category: const ProductCategorySummary(id: 'cat_school', name: 'Học tập'),
    area: 'Làng Đại học Thủ Đức',
    images: const <ProductImageItem>[
      ProductImageItem(id: 'img_1', url: '', position: 0),
      ProductImageItem(id: 'img_2', url: '', position: 1),
    ],
    status: status,
    seller: ProductSellerDetail(
      id: sellerId,
      displayName: 'Trần Minh Quân',
      school: 'ĐH Khoa học Tự nhiên',
      reviewAverage: 4.8,
      reviewCount: 15,
    ),
    createdAt: DateTime.now().subtract(const Duration(hours: 3)),
  );
}

void main() {
  late TokenStorage tokenStorage;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tokenStorage = TokenStorage(prefs: await SharedPreferences.getInstance());
  });

  group('Buyer models JSON parsing', () {
    test('parse CategoryItem và ánh xạ đủ các icon_key', () {
      final cat = CategoryItem.fromJson(
        _sampleCategoryJson('cat_1', 'Sách & Giáo trình', 'book', 1),
      );
      expect(cat.id, 'cat_1');
      expect(cat.name, 'Sách & Giáo trình');
      expect(cat.sortOrder, 1);
      expect(cat.icon, Icons.menu_book_rounded);

      expect(categoryIconForKey('books'), Icons.menu_book_rounded);
      expect(categoryIconForKey('devices'), Icons.devices_rounded);
      expect(categoryIconForKey('school'), Icons.school_rounded);
      expect(categoryIconForKey('home'), Icons.home_rounded);
      expect(categoryIconForKey('checkroom'), Icons.checkroom_rounded);
      expect(categoryIconForKey('pedal_bike'), Icons.pedal_bike_rounded);
      expect(categoryIconForKey('sports_soccer'), Icons.sports_soccer_rounded);
      expect(categoryIconForKey('category'), Icons.category_rounded);
      expect(categoryIconForKey('unknown_key'), Icons.category_rounded);
    });

    test('parse ProductListItem, ProductDetail, ShareMetadata và WishlistItem', () {
      final item = ProductListItem.fromJson(
        _sampleProductJson(
          id: 'prd_10',
          title: 'Bàn học gấp gọn',
          priceVnd: 0,
          condition: 'fair',
          status: 'sold',
        ),
      );
      expect(item.id, 'prd_10');
      expect(item.isFree, isTrue);
      expect(item.isSold, isTrue);
      expect(item.condition, 'FAIR');
      expect(item.category.name, 'Sách & GT');
      expect(item.seller.displayName, 'Nguyễn Văn A');

      final detail = ProductDetail.fromJson(<String, dynamic>{
        'id': 'prd_20',
        'seller_id': 'usr_s',
        'title': 'Đèn bàn LED chống cận',
        'description': 'Đèn còn sáng đều',
        'price_vnd': 120000,
        'negotiable': true,
        'condition': 'LIKE_NEW',
        'category': <String, dynamic>{'id': 'cat_home', 'name': 'Phòng trọ'},
        'area': 'Quận 10',
        'images': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'i2', 'url': '/api/v1/files/f2/content', 'position': 2},
          <String, dynamic>{'id': 'i1', 'url': '/api/v1/files/f1/content', 'position': 0},
        ],
        'status': 'AVAILABLE',
        'seller': <String, dynamic>{
          'id': 'usr_s',
          'display_name': 'Lê Thị Hoa',
          'avatar_url': null,
          'school': 'ĐH Bách Khoa',
          'review_average': 4.6,
          'review_count': 9,
        },
        'created_at': '2026-12-21T09:00:00Z',
        'updated_at': '2026-12-21T10:00:00Z',
      });
      expect(detail.images.first.id, 'i1');
      expect(detail.images.last.id, 'i2');
      expect(detail.seller.school, 'ĐH Bách Khoa');
      expect(detail.seller.reviewAverage, 4.6);
      expect(detail.negotiable, isTrue);

      final share = ShareMetadata.fromJson(<String, dynamic>{
        'title': 'Đèn bàn LED chống cận',
        'price_text': '120.000 đ',
        'canonical_url': 'https://market.example/p/prd_20',
        'availability': 'AVAILABLE',
      });
      expect(share.canonicalUrl, 'https://market.example/p/prd_20');
      expect(share.availability, 'AVAILABLE');

      final wish = WishlistItem.fromJson(<String, dynamic>{
        'product_id': 'prd_20',
        'title': 'Đèn bàn LED chống cận',
        'price_vnd': 120000,
        'product_status': 'HIDDEN',
        'cover_image_url': '/api/v1/files/f1/content',
        'saved_at': '2026-12-22T09:00:00Z',
      });
      expect(wish.productId, 'prd_20');
      expect(wish.isAvailable, isFalse);
      expect(wish.coverImageUrl, '/api/v1/files/f1/content');

      final metaComputed = PaginationMeta.fromMap(<String, dynamic>{
        'page': 1,
        'page_size': 20,
        'total_items': 45,
      });
      expect(metaComputed.totalPages, 3);
      expect(metaComputed.hasMore, isTrue);
    });

    test('SearchHistoryStorage thêm không trùng lặp, xóa từng mục và giới hạn số lượng', () async {
      final storage = SearchHistoryStorage(
        prefs: await SharedPreferences.getInstance(),
        maxItems: 3,
      );
      await storage.add('giáo trình');
      await storage.add('xe đạp');
      await storage.add('Giáo Trình');
      var list = await storage.load();
      expect(list, <String>['Giáo Trình', 'xe đạp']);

      await storage.add('laptop');
      await storage.add('máy tính');
      list = await storage.load();
      expect(list, <String>['máy tính', 'laptop', 'Giáo Trình']);

      list = await storage.remove('laptop');
      expect(list, <String>['máy tính', 'Giáo Trình']);
    });
  });

  group('ProductFeedProvider', () {
    test('loadInitial, filter, sort, pagination loadMore và error state', () async {
      final capturedQueries = <Map<String, dynamic>>[];
      var failNext = false;

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/categories') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                _sampleCategoryJson('cat_devices', 'Điện tử', 'devices', 2),
                _sampleCategoryJson('cat_books', 'Sách & GT', 'book', 1),
              ],
              'meta': <String, dynamic>{},
            });
          }
          if (options.path == '/products') {
            capturedQueries.add(
              Map<String, dynamic>.from(options.queryParameters),
            );
            if (failNext) {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': 'PRODUCT_QUERY_INVALID',
                  'message': 'Query error',
                },
              }, statusCode: 400);
            }
            final page = options.queryParameters['page'] as int? ?? 1;
            if (page == 1) {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  _sampleProductJson(id: 'p1', title: 'Món 1'),
                  _sampleProductJson(id: 'p2', title: 'Món 2'),
                ],
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 2,
                  'total_items': 3,
                  'total_pages': 2,
                },
              });
            }
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                _sampleProductJson(id: 'p2', title: 'Món 2 trùng'),
                _sampleProductJson(id: 'p3', title: 'Món 3'),
              ],
              'meta': <String, dynamic>{
                'page': 2,
                'page_size': 2,
                'total_items': 3,
                'total_pages': 2,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );

      final feed = ProductFeedProvider(
        repository: ProductRepository(apiClient: client),
        pageSize: 2,
      );
      addTearDown(feed.dispose);

      await feed.loadInitial();
      await Future<void>.delayed(Duration.zero);

      expect(feed.categories.map((c) => c.id), <String>[
        'cat_books',
        'cat_devices',
      ]);
      expect(feed.items.map((e) => e.id), <String>['p1', 'p2']);
      expect(feed.hasMore, isTrue);

      await feed.loadMore();
      expect(feed.items.map((e) => e.id), <String>['p1', 'p2', 'p3']);
      expect(feed.hasMore, isFalse);

      await feed.applyFilter(
        const ProductFilter(
          query: 'casio',
          categoryId: 'cat_books',
          condition: 'LIKE_NEW',
          minPrice: 50000,
          maxPrice: 300000,
          sort: ProductSort.priceAsc,
        ),
      );
      final lastQuery = capturedQueries.last;
      expect(lastQuery['q'], 'casio');
      expect(lastQuery['category_id'], 'cat_books');
      expect(lastQuery['condition'], 'LIKE_NEW');
      expect(lastQuery['min_price'], 50000);
      expect(lastQuery['max_price'], 300000);
      expect(lastQuery['sort'], 'price_asc');

      await feed.selectSort(ProductSort.priceDesc);
      expect(capturedQueries.last['sort'], 'price_desc');

      failNext = true;
      await feed.refresh();
      expect(feed.errorMessage, isNotNull);
    });

    test('bỏ qua phản hồi cũ khi đổi bộ lọc nhanh', () async {
      final firstCompleter = Completer<ResponseBody>();
      final secondCompleter = Completer<ResponseBody>();
      var callCount = 0;

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/categories') {
            return _jsonResponse(<String, dynamic>{'data': <dynamic>[]});
          }
          callCount += 1;
          return callCount == 1
              ? firstCompleter.future
              : secondCompleter.future;
        },
      );

      final feed = ProductFeedProvider(
        repository: ProductRepository(apiClient: client),
      );
      addTearDown(feed.dispose);

      final f1 = feed.submitQuery('old');
      final f2 = feed.submitQuery('new');

      secondCompleter.complete(
        _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            _sampleProductJson(id: 'new_1', title: 'Món mới'),
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 1,
            'total_pages': 1,
          },
        }),
      );
      await f2;

      firstCompleter.complete(
        _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            _sampleProductJson(id: 'old_1', title: 'Món cũ'),
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 1,
            'total_pages': 1,
          },
        }),
      );
      await f1;

      expect(feed.items.map((e) => e.id), <String>['new_1']);
    });
  });

  group('WishlistProvider', () {
    test('optimistic toggle thành công và rollback khi WISHLIST_SELF_PRODUCT', () async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/me/wishlist' && options.method == 'GET') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'product_id': 'p_existing',
                  'title': 'Tai nghe cũ',
                  'price_vnd': 150000,
                  'product_status': 'AVAILABLE',
                  'cover_image_url': null,
                  'saved_at': '2026-12-20T00:00:00Z',
                },
              ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 1,
              },
            });
          }
          if (options.path == '/me/wishlist/p_ok' && options.method == 'PUT') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': 'p_ok',
                'is_favorite': true,
                'created_at': '2026-12-22T00:00:00Z',
              },
            });
          }
          if (options.path == '/me/wishlist/p_self' && options.method == 'PUT') {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'WISHLIST_SELF_PRODUCT',
                'message': 'Không thể tự lưu tin của mình.',
              },
            }, statusCode: 409);
          }
          if (options.path == '/me/wishlist/p_existing' &&
              options.method == 'DELETE') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': 'p_existing',
                'is_favorite': false,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );

      final wishlist = WishlistProvider(
        repository: WishlistRepository(apiClient: client),
      );
      addTearDown(wishlist.dispose);

      await wishlist.loadInitial();
      expect(wishlist.isFavorite('p_existing'), isTrue);

      final addOutcome = await wishlist.toggleFavorite(
        'p_ok',
        fallbackItem: const WishlistItem(
          productId: 'p_ok',
          title: 'Chuột không dây',
          priceVnd: 90000,
        ),
      );
      expect(addOutcome.success, isTrue);
      expect(wishlist.isFavorite('p_ok'), isTrue);

      final selfOutcome = await wishlist.toggleFavorite(
        'p_self',
        fallbackItem: const WishlistItem(
          productId: 'p_self',
          title: 'Tin của chính mình',
          priceVnd: 50000,
        ),
      );
      expect(selfOutcome.success, isFalse);
      expect(selfOutcome.errorCode, 'WISHLIST_SELF_PRODUCT');
      expect(wishlist.isFavorite('p_self'), isFalse);
      expect(
        wishlist.items.any((item) => item.productId == 'p_self'),
        isFalse,
      );

      final removeOutcome = await wishlist.toggleFavorite('p_existing');
      expect(removeOutcome.success, isTrue);
      expect(wishlist.isFavorite('p_existing'), isFalse);

      wishlist.clear();
      expect(wishlist.items, isEmpty);
      expect(wishlist.favoriteIds, isEmpty);
    });
  });

  group('Buyer router rules', () {
    testWidgets('cho phép khách xem /products/:id nhưng chặn /wishlist và /products/:id/edit', (
      WidgetTester tester,
    ) async {
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (_) async => _jsonResponse(<String, dynamic>{}, statusCode: 404),
      );
      final authProvider = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      final router = createAppRouter(
        authProvider,
        initialLocation: '/products/prd_abc',
      );
      addTearDown(router.dispose);
      addTearDown(authProvider.dispose);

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

      expect(
        router.routeInformationProvider.value.uri.path,
        '/products/prd_abc',
      );

      router.go(AppRoutes.wishlist);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.login);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['redirect'],
        AppRoutes.wishlist,
      );

      router.go('/products/prd_abc/edit');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.login);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['redirect'],
        '/products/prd_abc/edit',
      );
    });
  });

  group('Buyer widgets (390×844)', () {
    testWidgets('MainNavigationShell hiển thị 4 tab, nút + vàng và badge đỏ', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var selectedTab = 0;
      final badgeProvider = BadgeProvider(initialUnreadChatCount: 5);
      addTearDown(badgeProvider.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<BadgeProvider>.value(
          value: badgeProvider,
          child: MaterialApp(
            theme: AppTheme.light,
            home: StatefulBuilder(
              builder: (context, setState) {
                return MainNavigationShell(
                  currentIndex: selectedTab,
                  onSelectTab: (index) => setState(() => selectedTab = index),
                  child: const Center(child: Text('Nội dung')),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trang chủ'), findsOneWidget);
      expect(find.text('Đăng tin'), findsOneWidget);
      expect(find.text('Tin nhắn'), findsOneWidget);
      expect(find.text('Cá nhân'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Tin nhắn'));
      await tester.pumpAndSettle();
      expect(selectedTab, 2);

      badgeProvider.setUnreadChatCount(120);
      await tester.pump();
      expect(find.text('99+'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeScreen hiển thị skeleton, dữ liệu, empty và error state không overflow', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final completer = Completer<ResponseBody>();
      var mode = 'loading';
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/categories') {
            return _jsonResponse(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                _sampleCategoryJson('cat_books', 'Sách & GT', 'book', 1),
                _sampleCategoryJson('cat_devices', 'Điện tử', 'devices', 2),
                _sampleCategoryJson('cat_bike', 'Xe đạp', 'pedal_bike', 3),
              ],
            });
          }
          if (mode == 'loading') return completer.future;
          if (mode == 'empty') {
            return _jsonResponse(<String, dynamic>{
              'data': <dynamic>[],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': 0,
                'total_pages': 1,
              },
            });
          }
          if (mode == 'error') {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'INTERNAL_SERVER_ERROR',
                'message': 'Lỗi server',
              },
            }, statusCode: 500);
          }
          return _jsonResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[
              _sampleProductJson(id: 'p1', title: 'Sách Đại số tuyến tính'),
              _sampleProductJson(
                id: 'p2',
                title: 'Áo khoác đồng phục',
                priceVnd: 0,
                condition: 'NEW',
              ),
            ],
            'meta': <String, dynamic>{
              'page': 1,
              'page_size': 20,
              'total_items': 2,
              'total_pages': 1,
            },
          });
        },
      );

      final auth = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.unauthenticated,
      );
      final feed = ProductFeedProvider(
        repository: ProductRepository(apiClient: client),
      );
      final wishlist = WishlistProvider(
        repository: WishlistRepository(apiClient: client),
      );
      addTearDown(auth.dispose);
      addTearDown(feed.dispose);
      addTearDown(wishlist.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<ProductFeedProvider>.value(value: feed),
            ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: HomeScreen(
              searchHistoryStorage: SearchHistoryStorage(
                prefs: await SharedPreferences.getInstance(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ProductCardSkeleton), findsNWidgets(6));

      completer.complete(
        _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            _sampleProductJson(id: 'p1', title: 'Sách Đại số tuyến tính'),
            _sampleProductJson(
              id: 'p2',
              title: 'Áo khoác đồng phục',
              priceVnd: 0,
              condition: 'NEW',
            ),
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 2,
            'total_pages': 1,
          },
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hôm nay bạn tìm gì?'), findsOneWidget);
      expect(find.text('Sách & GT'), findsOneWidget);
      expect(find.text('Mới nhất'), findsOneWidget);
      expect(find.text('Giá thấp → cao'), findsOneWidget);
      expect(find.byType(ProductCard), findsNWidgets(2));
      expect(find.text('Cho tặng'), findsOneWidget);
      expect(tester.takeException(), isNull);

      mode = 'empty';
      unawaited(feed.refresh());
      await tester.pumpAndSettle();
      expect(find.text('Chưa có món nào ở đây'), findsOneWidget);
      expect(tester.takeException(), isNull);

      mode = 'error';
      unawaited(feed.refresh());
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FilterBottomSheet hiển thị lịch sử, chọn lọc và validate khoảng giá', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      FilterSheetResult? applied;
      String? deletedTerm;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FilterBottomSheet(
              initialFilter: const ProductFilter(),
              categories: const <CategoryItem>[
                CategoryItem(
                  id: 'cat_books',
                  name: 'Sách & GT',
                  iconKey: 'book',
                ),
                CategoryItem(
                  id: 'cat_devices',
                  name: 'Điện tử',
                  iconKey: 'devices',
                ),
              ],
              recentSearches: const <String>['casio', 'giáo trình'],
              onRemoveRecentSearch: (term) async {
                deletedTerm = term;
                return const <String>['giáo trình'];
              },
              onApply: (result) => applied = result,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tìm kiếm gần đây'), findsOneWidget);
      expect(find.text('casio'), findsOneWidget);
      expect(find.byType(RangeSlider), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Như mới'));
      await tester.tap(find.text('Như mới'));
      await tester.pump();
      await tester.ensureVisible(find.text('Điện tử'));
      await tester.tap(find.text('Điện tử'));
      await tester.pump();
      await tester.ensureVisible(find.text('casio'));
      await tester.tap(find.text('casio'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.text('Nhập khoảng giá tùy chỉnh (tối đa 100tr)'),
      );
      await tester.tap(find.text('Nhập khoảng giá tùy chỉnh (tối đa 100tr)'));
      await tester.pumpAndSettle();
      final inputs = find.byType(TextField);
      await tester.ensureVisible(inputs.at(0));
      await tester.enterText(inputs.at(0), '500000');
      await tester.enterText(inputs.at(1), '100000');
      await tester.tap(find.text('Áp dụng'));
      await tester.pumpAndSettle();
      expect(
        find.text('Giá tối thiểu không được lớn hơn giá tối đa.'),
        findsOneWidget,
      );

      await tester.enterText(inputs.at(1), '1000000');
      await tester.tap(find.text('Áp dụng'));
      await tester.pumpAndSettle();

      expect(applied, isNotNull);
      expect(applied!.filter.condition, 'LIKE_NEW');
      expect(applied!.filter.categoryId, 'cat_devices');
      expect(applied!.filter.query, 'casio');
      expect(applied!.filter.minPrice, 500000);
      expect(applied!.filter.maxPrice, 1000000);
      expect(deletedTerm, isNull);
    });

    testWidgets('ProductDetailScreen hiển thị gallery, người bán, chia sẻ và nút hành động theo ngữ cảnh', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map?)?['text']?.toString();
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/products/prd_1/share-metadata') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'title': 'Máy tính Casio fx-580VN X',
                'price_text': '180.000 đ',
                'canonical_url': 'https://market.example/p/prd_1',
                'availability': 'AVAILABLE',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );

      final repo = ProductRepository(apiClient: client);
      final buyerAuth = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'usr_buyer',
          displayName: 'Người mua',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );
      final wishlist = WishlistProvider(
        repository: WishlistRepository(apiClient: client),
      );
      addTearDown(buyerAuth.dispose);
      addTearDown(wishlist.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: buyerAuth),
            ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ProductDetailScreen(
              productId: 'prd_1',
              repository: repo,
              initialProduct: _sampleDetail(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('180.000 đ'), findsOneWidget);
      expect(find.text('Thương lượng được'), findsOneWidget);
      expect(find.text('Trần Minh Quân'), findsOneWidget);
      expect(find.text('ĐH Khoa học Tự nhiên'), findsOneWidget);
      expect(find.text('Mẹo giao dịch an toàn'), findsOneWidget);
      expect(find.text('Báo cáo tin này'), findsOneWidget);
      expect(find.text('Nhắn tin cho người bán'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Chia sẻ'));
      await tester.pumpAndSettle();
      expect(copiedText, 'https://market.example/p/prd_1');

      // Kiểm tra chủ tin
      final ownerAuth = AuthProvider(
        repository: AuthRepository(apiClient: client, tokenStorage: tokenStorage),
        initialStatus: AuthStatus.authenticated,
        initialUser: const AuthUser(
          id: 'usr_seller_1',
          displayName: 'Trần Minh Quân',
          status: 'ACTIVE',
          role: 'USER',
        ),
      );
      addTearDown(ownerAuth.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: ownerAuth),
            ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ProductDetailScreen(
              productId: 'prd_1',
              repository: repo,
              initialProduct: _sampleDetail(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sửa tin'), findsOneWidget);
      expect(find.text('Quản lý tin'), findsOneWidget);

      // Kiểm tra tin đã bán
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: buyerAuth),
            ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: ProductDetailScreen(
              productId: 'prd_sold',
              repository: repo,
              initialProduct: _sampleDetail(id: 'prd_sold', status: 'SOLD'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final soldButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Tin đã bán'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(soldButton.onPressed, isNull);
    });

    testWidgets('WishlistScreen hiển thị tin không khả dụng, bỏ tim Hoàn tác và empty state', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var emptyList = false;
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/me/wishlist' && options.method == 'GET') {
            return _jsonResponse(<String, dynamic>{
              'data': emptyList
                  ? <dynamic>[]
                  : <Map<String, dynamic>>[
                      <String, dynamic>{
                        'product_id': 'w1',
                        'title': 'Bình giữ nhiệt Lock&Lock',
                        'price_vnd': 140000,
                        'product_status': 'AVAILABLE',
                        'cover_image_url': null,
                        'saved_at': '2026-12-22T08:00:00Z',
                      },
                      <String, dynamic>{
                        'product_id': 'w2',
                        'title': 'Balo laptop cũ',
                        'price_vnd': 220000,
                        'product_status': 'SOLD',
                        'cover_image_url': null,
                        'saved_at': '2026-12-21T08:00:00Z',
                      },
                    ],
              'meta': <String, dynamic>{
                'page': 1,
                'page_size': 20,
                'total_items': emptyList ? 0 : 2,
              },
            });
          }
          if (options.method == 'DELETE') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': options.path.split('/').last,
                'is_favorite': false,
              },
            });
          }
          if (options.method == 'PUT') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': options.path.split('/').last,
                'is_favorite': true,
                'created_at': '2026-12-22T10:00:00Z',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );

      final wishlist = WishlistProvider(
        repository: WishlistRepository(apiClient: client),
      );
      addTearDown(wishlist.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<WishlistProvider>.value(
          value: wishlist,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const WishlistScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bình giữ nhiệt Lock&Lock'), findsOneWidget);
      expect(find.text('Balo laptop cũ'), findsOneWidget);
      expect(find.text('Không còn khả dụng'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.bySemanticsLabel('Bỏ khỏi yêu thích').first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.text('Bình giữ nhiệt Lock&Lock'), findsNothing);
      expect(find.text('Hoàn tác'), findsOneWidget);

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(find.text('Bình giữ nhiệt Lock&Lock'), findsOneWidget);

      emptyList = true;
      unawaited(wishlist.refresh());
      await tester.pumpAndSettle();
      expect(find.text('Khám phá ngay'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Buyer review regression tests', () {
    test('ProductFilter.toQueryParameters cắt từ khóa dài hơn 100 ký tự', () {
      final longQuery = 'a' * 140;
      final params = ProductFilter(query: '  $longQuery  ').toQueryParameters();
      expect((params['q'] as String).length, ProductFilter.maxQueryLength);
    });

    test('WishlistProvider giữ mutation thành công khi loadInitial đang chạy dở', () async {
      final loadCompleter = Completer<ResponseBody>();
      final client = _buildFakeClient(
        tokenStorage: tokenStorage,
        handler: (options) async {
          if (options.path == '/me/wishlist' && options.method == 'GET') {
            return loadCompleter.future;
          }
          if (options.path == '/me/wishlist/p_new' && options.method == 'PUT') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': 'p_new',
                'is_favorite': true,
                'created_at': '2026-12-22T12:00:00Z',
              },
            });
          }
          if (options.path == '/me/wishlist/p_old' &&
              options.method == 'DELETE') {
            return _jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{
                'product_id': 'p_old',
                'is_favorite': false,
              },
            });
          }
          return _jsonResponse(<String, dynamic>{}, statusCode: 404);
        },
      );

      final wishlist = WishlistProvider(
        repository: WishlistRepository(apiClient: client),
      );
      addTearDown(wishlist.dispose);

      final loadFuture = wishlist.loadInitial();
      final addOutcome = await wishlist.toggleFavorite(
        'p_new',
        fallbackItem: const WishlistItem(
          productId: 'p_new',
          title: 'Món vừa thích',
          priceVnd: 100000,
        ),
      );
      expect(addOutcome.success, isTrue);

      loadCompleter.complete(
        _jsonResponse(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{
              'product_id': 'p_old',
              'title': 'Món cũ trên server',
              'price_vnd': 50000,
              'product_status': 'AVAILABLE',
              'cover_image_url': null,
              'saved_at': '2026-12-20T00:00:00Z',
            },
          ],
          'meta': <String, dynamic>{
            'page': 1,
            'page_size': 20,
            'total_items': 1,
          },
        }),
      );
      await loadFuture;

      expect(wishlist.isFavorite('p_old'), isTrue);
      expect(wishlist.isFavorite('p_new'), isTrue);
      expect(wishlist.items.any((e) => e.productId == 'p_new'), isTrue);

      // removeFavorite idempotent khi item không còn trong favoriteIds
      final rm1 = await wishlist.removeFavorite('p_old');
      final rm2 = await wishlist.removeFavorite('p_old');
      expect(rm1.success, isTrue);
      expect(rm1.isFavorite, isFalse);
      expect(rm2.success, isTrue);
      expect(rm2.isFavorite, isFalse);
      expect(wishlist.isFavorite('p_old'), isFalse);
    });

    testWidgets(
      'FilterBottomSheet trong showModalBottomSheet giữ giá tay > 5tr và Xóa lọc reset lịch sử đã chọn',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        FilterSheetResult? sheetResult;
        final removedTerms = <String>[];

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              viewInsets: EdgeInsets.only(bottom: 240),
            ),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () async {
                        sheetResult = await FilterBottomSheet.show(
                          context,
                          initialFilter: const ProductFilter(
                            maxPrice: 10000000,
                          ),
                          categories: const <CategoryItem>[
                            CategoryItem(
                              id: 'cat_books',
                              name: 'Sách & GT',
                              iconKey: 'book',
                            ),
                          ],
                          recentSearches: const <String>['casio', 'xe đạp'],
                          onRemoveRecentSearch: (term) async {
                            removedTerms.add(term);
                            return const <String>['xe đạp'];
                          },
                        );
                      },
                      child: const Text('Mở lọc'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Mở lọc'));
        await tester.pumpAndSettle();
        expect(find.text('Đến 10.000.000 đ'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Chọn lịch sử 'casio', sau đó xóa lọc -> phải reset query về ''
        await tester.tap(find.text('casio'));
        await tester.pump();
        await tester.tap(find.text('Xóa lọc'));
        await tester.pump();
        await tester.tap(find.text('Áp dụng'));
        await tester.pumpAndSettle();

        expect(sheetResult, isNotNull);
        expect(sheetResult!.filter.query, '');
        expect(sheetResult!.filter.maxPrice, isNull);

        // Mở lại để kiểm tra xóa chip lịch sử và không crash
        await tester.tap(find.text('Mở lọc'));
        await tester.pumpAndSettle();
        final deleteIcon = find.byIcon(Icons.close_rounded).last;
        await tester.ensureVisible(deleteIcon);
        await tester.tap(deleteIcon);
        await tester.pumpAndSettle();
        expect(removedTerms, <String>['xe đạp']);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FilterBottomSheet giữ giá tối đa > 5tr khi kéo riêng đầu trái RangeSlider',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        FilterSheetResult? applied;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: FilterBottomSheet(
                initialFilter: const ProductFilter(maxPrice: 10000000),
                categories: const <CategoryItem>[],
                onApply: (result) => applied = result,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final slider = tester.widget<RangeSlider>(find.byType(RangeSlider));
        slider.onChanged?.call(const RangeValues(500000, 5000000));
        await tester.pump();

        expect(find.text('500.000 đ – 10.000.000 đ'), findsOneWidget);
        await tester.tap(find.text('Áp dụng'));
        await tester.pumpAndSettle();
        expect(applied!.filter.minPrice, 500000);
        expect(applied!.filter.maxPrice, 10000000);
      },
    );

    testWidgets(
      'ProductDetailScreen xử lý 404, lỗi mạng + thử lại, chia sẻ URL rỗng, mở rộng mô tả và xem ảnh toàn màn hình',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var mode = 'error';
        var emptyShare = true;
        String? copiedUrl;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copiedUrl = (call.arguments as Map?)?['text']?.toString();
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final client = _buildFakeClient(
          tokenStorage: tokenStorage,
          handler: (options) async {
            if (options.path == '/products/prd_x') {
              if (mode == 'error') {
                return _jsonResponse(<String, dynamic>{
                  'error': <String, dynamic>{
                    'code': 'INTERNAL_SERVER_ERROR',
                    'message': 'Server error',
                  },
                }, statusCode: 500);
              }
              if (mode == '404') {
                return _jsonResponse(<String, dynamic>{
                  'error': <String, dynamic>{
                    'code': 'PRODUCT_NOT_FOUND',
                    'message': 'Không tìm thấy',
                  },
                }, statusCode: 404);
              }
              return _jsonResponse(<String, dynamic>{
                'data': _sampleDetail(id: 'prd_x').toJson(),
              });
            }
            if (options.path == '/products/prd_x/share-metadata') {
              return _jsonResponse(<String, dynamic>{
                'data': <String, dynamic>{
                  'title': 'Casio',
                  'price_text': '180.000 đ',
                  'canonical_url': emptyShare ? '  ' : 'https://x.test/p/prd_x',
                  'availability': 'AVAILABLE',
                },
              });
            }
            return _jsonResponse(<String, dynamic>{}, statusCode: 404);
          },
        );

        final repo = ProductRepository(apiClient: client);
        final auth = AuthProvider(
          repository: AuthRepository(
            apiClient: client,
            tokenStorage: tokenStorage,
          ),
          initialStatus: AuthStatus.unauthenticated,
        );
        final wishlist = WishlistProvider(
          repository: WishlistRepository(apiClient: client),
        );
        addTearDown(auth.dispose);
        addTearDown(wishlist.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: ProductDetailScreen(productId: 'prd_x', repository: repo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Lỗi mạng/500 hiển thị Thử lại và chỉ có 1 Scaffold
        expect(find.byType(Scaffold), findsOneWidget);
        expect(find.text('Thử lại'), findsOneWidget);

        // Thử lại -> trả về 404
        mode = '404';
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.byType(Scaffold), findsOneWidget);
        expect(find.text('Tin đăng không còn tồn tại'), findsOneWidget);

        // Tải lại chi tiết đầy đủ
        mode = 'ok';
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: ProductDetailScreen(
                productId: 'prd_x',
                repository: repo,
                key: UniqueKey(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('180.000 đ'), findsOneWidget);

        // Chia sẻ với canonicalUrl rỗng không báo thành công giả
        await tester.tap(find.byTooltip('Chia sẻ'));
        await tester.pumpAndSettle();
        expect(
          find.text('Chưa có liên kết chia sẻ cho tin đăng này.'),
          findsOneWidget,
        );
        expect(
          find.text('Đã sao chép liên kết chia sẻ sản phẩm.'),
          findsNothing,
        );

        // Chia sẻ lại khi có URL hợp lệ -> báo thành công
        emptyShare = false;
        await tester.tap(find.byTooltip('Chia sẻ'));
        await tester.pumpAndSettle();
        expect(copiedUrl, 'https://x.test/p/prd_x');
        expect(
          find.text('Đã sao chép liên kết chia sẻ sản phẩm.'),
          findsOneWidget,
        );

        // Mở rộng mô tả > 4 dòng
        final expandBtn = find.text('Xem thêm').first;
        await tester.ensureVisible(expandBtn);
        await tester.tap(expandBtn);
        await tester.pumpAndSettle();
        expect(find.text('Thu gọn'), findsWidgets);

        // Chạm ảnh mở full-screen viewer có InteractiveViewer
        final mainScrollable = find.byType(Scrollable).first;
        final scrollableState = tester.state<ScrollableState>(mainScrollable);
        scrollableState.position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(PageView).first);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Đóng xem ảnh'), findsOneWidget);
        await tester.tap(find.byTooltip('Đóng xem ảnh'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MainNavigationShell, HomeScreen và WishlistScreen không overflow trên 360×640 với textScaler 2.0',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = _buildFakeClient(
          tokenStorage: tokenStorage,
          handler: (options) async {
            if (options.path == '/categories') {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  _sampleCategoryJson('cat_books', 'Sách & GT', 'book', 1),
                ],
              });
            }
            if (options.path == '/products') {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  _sampleProductJson(
                    id: 'p1',
                    title: 'Giáo trình Giải tích tập 1 rất dài',
                  ),
                ],
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 20,
                  'total_items': 1,
                  'total_pages': 1,
                },
              });
            }
            if (options.path == '/me/wishlist' && options.method == 'GET') {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'product_id': 'w1',
                    'title': 'Bình giữ nhiệt Lock&Lock rất dài',
                    'price_vnd': 140000,
                    'product_status': 'AVAILABLE',
                    'cover_image_url': null,
                    'saved_at': '2026-12-22T08:00:00Z',
                  },
                ],
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 20,
                  'total_items': 1,
                },
              });
            }
            return _jsonResponse(<String, dynamic>{}, statusCode: 404);
          },
        );

        final auth = AuthProvider(
          repository: AuthRepository(
            apiClient: client,
            tokenStorage: tokenStorage,
          ),
          initialStatus: AuthStatus.authenticated,
          initialUser: const AuthUser(
            id: 'usr_1',
            displayName: 'Nguyễn Minh Anh',
            status: 'ACTIVE',
            role: 'USER',
          ),
        );
        final feed = ProductFeedProvider(
          repository: ProductRepository(apiClient: client),
        );
        final wishlist = WishlistProvider(
          repository: WishlistRepository(apiClient: client),
        );
        final badge = BadgeProvider(initialUnreadChatCount: 150);
        addTearDown(auth.dispose);
        addTearDown(feed.dispose);
        addTearDown(wishlist.dispose);
        addTearDown(badge.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<ProductFeedProvider>.value(value: feed),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
              ChangeNotifierProvider<BadgeProvider>.value(value: badge),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: MaterialApp(
                theme: AppTheme.light,
                home: MainNavigationShell(
                  currentIndex: 0,
                  onSelectTab: (_) {},
                  child: HomeScreen(
                    searchHistoryStorage: SearchHistoryStorage(
                      prefs: await SharedPreferences.getInstance(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('99+'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          ChangeNotifierProvider<WishlistProvider>.value(
            value: wishlist,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: MaterialApp(
                theme: AppTheme.light,
                home: const WishlistScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bình giữ nhiệt Lock&Lock rất dài'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WishlistScreen không gọi PUT thêm lại nếu item biến mất trong lúc animation xóa',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var putCalled = false;
        final client = _buildFakeClient(
          tokenStorage: tokenStorage,
          handler: (options) async {
            if (options.method == 'PUT') {
              putCalled = true;
            }
            if (options.path == '/me/wishlist' && options.method == 'GET') {
              return _jsonResponse(<String, dynamic>{
                'data': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'product_id': 'w1',
                    'title': 'Tai nghe Bluetooth',
                    'price_vnd': 190000,
                    'product_status': 'AVAILABLE',
                    'cover_image_url': null,
                    'saved_at': '2026-12-22T08:00:00Z',
                  },
                ],
                'meta': <String, dynamic>{
                  'page': 1,
                  'page_size': 20,
                  'total_items': 1,
                },
              });
            }
            return _jsonResponse(<String, dynamic>{}, statusCode: 404);
          },
        );

        final wishlist = WishlistProvider(
          repository: WishlistRepository(apiClient: client),
        );
        addTearDown(wishlist.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<WishlistProvider>.value(
            value: wishlist,
            child: MaterialApp(
              theme: AppTheme.light,
              home: const WishlistScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Bỏ khỏi yêu thích').first);
        wishlist.clear();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        expect(putCalled, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProductDetailScreen bỏ qua phản hồi cũ khi đổi productId và khách bấm nhắn tin chuyển về /login?redirect=/products/:id',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final firstCompleter = Completer<ResponseBody>();
        final secondCompleter = Completer<ResponseBody>();
        var pNewCalls = 0;

        final client = _buildFakeClient(
          tokenStorage: tokenStorage,
          handler: (options) async {
            if (options.path == '/products/p_old') {
              return firstCompleter.future;
            }
            if (options.path == '/products/p_new') {
              pNewCalls++;
              if (pNewCalls == 1) {
                return secondCompleter.future;
              }
              return _jsonResponse(<String, dynamic>{
                'data': _sampleDetail(id: 'p_new', priceVnd: 250000).toJson(),
              });
            }
            return _jsonResponse(<String, dynamic>{}, statusCode: 404);
          },
        );

        final repo = ProductRepository(apiClient: client);
        final auth = AuthProvider(
          repository: AuthRepository(
            apiClient: client,
            tokenStorage: tokenStorage,
          ),
          initialStatus: AuthStatus.unauthenticated,
        );
        final wishlist = WishlistProvider(
          repository: WishlistRepository(apiClient: client),
        );
        addTearDown(auth.dispose);
        addTearDown(wishlist.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: ProductDetailScreen(productId: 'p_old', repository: repo),
            ),
          ),
        );
        await tester.pump();

        // Đổi sang p_new trước khi p_old kịp trả về
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: ProductDetailScreen(productId: 'p_new', repository: repo),
            ),
          ),
        );
        await tester.pump();

        secondCompleter.complete(
          _jsonResponse(<String, dynamic>{
            'data': _sampleDetail(id: 'p_new', priceVnd: 250000).toJson(),
          }),
        );
        await tester.pumpAndSettle();

        firstCompleter.complete(
          _jsonResponse(<String, dynamic>{
            'data': _sampleDetail(id: 'p_old', priceVnd: 999999).toJson(),
          }),
        );
        await tester.pumpAndSettle();

        expect(find.text('250.000 đ'), findsOneWidget);
        expect(find.text('999.999 đ'), findsNothing);

        // Kiểm tra điều hướng khách bấm "Nhắn tin cho người bán" qua GoRouter
        final router = createAppRouter(
          auth,
          initialLocation: AppRoutes.productDetailPath('p_new'),
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<WishlistProvider>.value(value: wishlist),
              Provider<ProductRepository>.value(value: repo),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: router,
            ),
          ),
        );
        // p_new trả về ngay từ handler
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nhắn tin cho người bán'));
        await tester.pumpAndSettle();

        final loginFinder = find.byType(LoginScreen);
        expect(loginFinder, findsOneWidget);
        expect(
          tester.widget<LoginScreen>(loginFinder).redirectTo,
          '/products/p_new',
        );
      },
    );
  });
}
