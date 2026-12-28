import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/layout/mobile_frame_wrapper.dart';
import 'core/network/api_client.dart';
import 'core/network/token_storage.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/admin/services/admin_repository.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/services/auth_repository.dart';
import 'features/chat/providers/chat_provider.dart';
import 'features/chat/services/chat_repository.dart';
import 'features/chat/services/chat_socket_service.dart';
import 'features/products/providers/product_feed_provider.dart';
import 'features/products/services/product_repository.dart';
import 'features/products/services/search_history_storage.dart';
import 'features/profile/providers/profile_provider.dart';
import 'features/profile/services/profile_repository.dart';
import 'features/reports/services/report_repository.dart';
import 'features/seller/services/file_repository.dart';
import 'features/seller/services/seller_repository.dart';
import 'features/shell/badge_provider.dart';
import 'features/transactions/services/transaction_repository.dart';
import 'features/wishlist/providers/wishlist_provider.dart';
import 'features/wishlist/services/wishlist_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StudentMarketApp());
}

/// Ứng dụng chính của Chợ Đồ Cũ Sinh Viên.
class StudentMarketApp extends StatefulWidget {
  const StudentMarketApp({
    super.key,
    this.tokenStorage,
    this.apiClient,
    this.authRepository,
    this.authProvider,
    this.productRepository,
    this.productFeedProvider,
    this.wishlistRepository,
    this.wishlistProvider,
    this.fileRepository,
    this.sellerRepository,
    this.profileRepository,
    this.profileProvider,
    this.badgeProvider,
    this.chatRepository,
    this.chatSocketService,
    this.chatProvider,
    this.transactionRepository,
    this.reportRepository,
    this.adminRepository,
    this.searchHistoryStorage,
    this.router,
    this.autoBootstrap = true,
  });

  final TokenStorage? tokenStorage;
  final ApiClient? apiClient;
  final AuthRepository? authRepository;
  final AuthProvider? authProvider;
  final ProductRepository? productRepository;
  final ProductFeedProvider? productFeedProvider;
  final WishlistRepository? wishlistRepository;
  final WishlistProvider? wishlistProvider;
  final FileRepository? fileRepository;
  final SellerRepository? sellerRepository;
  final ProfileRepository? profileRepository;
  final ProfileProvider? profileProvider;
  final BadgeProvider? badgeProvider;
  final ChatRepository? chatRepository;
  final ChatSocketService? chatSocketService;
  final ChatProvider? chatProvider;
  final TransactionRepository? transactionRepository;
  final ReportRepository? reportRepository;
  final AdminRepository? adminRepository;
  final SearchHistoryStorage? searchHistoryStorage;
  final GoRouter? router;
  final bool autoBootstrap;

  @override
  State<StudentMarketApp> createState() => _StudentMarketAppState();
}

class _StudentMarketAppState extends State<StudentMarketApp> {
  late final TokenStorage _tokenStorage;
  late final ApiClient _apiClient;
  late final AuthRepository _authRepository;
  late final AuthProvider _authProvider;
  late final ProductRepository _productRepository;
  late final ProductFeedProvider _productFeedProvider;
  late final WishlistRepository _wishlistRepository;
  late final WishlistProvider _wishlistProvider;
  late final FileRepository _fileRepository;
  late final SellerRepository _sellerRepository;
  late final ProfileRepository _profileRepository;
  late final ProfileProvider _profileProvider;
  late final BadgeProvider _badgeProvider;
  late final ChatRepository _chatRepository;
  late final ChatSocketService _chatSocketService;
  late final ChatProvider _chatProvider;
  late final TransactionRepository _transactionRepository;
  late final ReportRepository _reportRepository;
  late final AdminRepository _adminRepository;
  late final SearchHistoryStorage _searchHistoryStorage;
  late final GoRouter _router;

  late final bool _ownsAuthProvider;
  late final bool _ownsProductFeedProvider;
  late final bool _ownsWishlistProvider;
  late final bool _ownsProfileProvider;
  late final bool _ownsBadgeProvider;
  late final bool _ownsChatSocketService;
  late final bool _ownsChatProvider;
  late final bool _ownsRouter;

  @override
  void initState() {
    super.initState();
    _tokenStorage = widget.tokenStorage ?? TokenStorage();

    AuthProvider? providerRef;
    _apiClient =
        widget.apiClient ??
        ApiClient(
          tokenStorage: _tokenStorage,
          onAccountBannedWithReason: (reason) =>
              providerRef?.markBanned(reason),
          onSessionExpired: () => providerRef?.markSessionExpired(),
        );
    _authRepository =
        widget.authRepository ??
        AuthRepository(
          apiClient: _apiClient,
          tokenStorage: _tokenStorage,
        );
    _ownsAuthProvider = widget.authProvider == null;
    _authProvider =
        widget.authProvider ?? AuthProvider(repository: _authRepository);
    providerRef = _authProvider;

    _searchHistoryStorage =
        widget.searchHistoryStorage ?? SearchHistoryStorage();

    _productRepository =
        widget.productRepository ?? ProductRepository(apiClient: _apiClient);
    _ownsProductFeedProvider = widget.productFeedProvider == null;
    _productFeedProvider =
        widget.productFeedProvider ??
        ProductFeedProvider(repository: _productRepository);

    _wishlistRepository =
        widget.wishlistRepository ?? WishlistRepository(apiClient: _apiClient);
    _ownsWishlistProvider = widget.wishlistProvider == null;
    _wishlistProvider =
        widget.wishlistProvider ??
        WishlistProvider(repository: _wishlistRepository);

    _fileRepository =
        widget.fileRepository ?? FileRepository(apiClient: _apiClient);
    _sellerRepository =
        widget.sellerRepository ?? SellerRepository(apiClient: _apiClient);
    _profileRepository =
        widget.profileRepository ?? ProfileRepository(apiClient: _apiClient);
    _ownsProfileProvider = widget.profileProvider == null;
    _profileProvider =
        widget.profileProvider ??
        ProfileProvider(
          profileRepository: _profileRepository,
          sellerRepository: _sellerRepository,
        );

    _ownsBadgeProvider = widget.badgeProvider == null;
    _badgeProvider = widget.badgeProvider ?? BadgeProvider();

    _chatRepository =
        widget.chatRepository ?? ChatRepository(apiClient: _apiClient);
    _ownsChatSocketService = widget.chatSocketService == null;
    _chatSocketService =
        widget.chatSocketService ??
        ChatSocketService(
          tokenStorage: _tokenStorage,
          onAuthFailed: () => _authProvider.markSessionExpired(),
          onBanned: () => _authProvider.markBanned(null),
        );
    _ownsChatProvider = widget.chatProvider == null;
    _chatProvider =
        widget.chatProvider ??
        ChatProvider(
          repository: _chatRepository,
          socketService: _chatSocketService,
          badgeProvider: _badgeProvider,
        );
    _transactionRepository =
        widget.transactionRepository ??
        TransactionRepository(apiClient: _apiClient);
    _reportRepository =
        widget.reportRepository ?? ReportRepository(apiClient: _apiClient);
    _adminRepository =
        widget.adminRepository ?? AdminRepository(apiClient: _apiClient);

    _authProvider.addListener(_handleAuthChanged);
    _handleAuthChanged();

    _ownsRouter = widget.router == null;
    _router = widget.router ?? createAppRouter(_authProvider);

    if (widget.autoBootstrap) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_authProvider.bootstrap());
        }
      });
    }
  }

  void _handleAuthChanged() {
    if (_authProvider.isAuthenticated) {
      final userId = _authProvider.user?.id;
      _wishlistProvider.syncWithUser(userId);
      _profileProvider.syncWithUser(userId);
      _chatProvider.syncWithUser(userId, autoConnectSocket: widget.autoBootstrap);
    } else if (!_authProvider.isInitializing) {
      _wishlistProvider.syncWithUser(null);
      _profileProvider.syncWithUser(null);
      _chatProvider.syncWithUser(null);
      _badgeProvider.reset();
    }
  }

  @override
  void dispose() {
    _authProvider.removeListener(_handleAuthChanged);
    if (_ownsRouter) {
      _router.dispose();
    }
    if (_ownsChatProvider) {
      _chatProvider.dispose();
    }
    if (_ownsChatSocketService) {
      _chatSocketService.dispose();
    }
    if (_ownsBadgeProvider) {
      _badgeProvider.dispose();
    }
    if (_ownsProfileProvider) {
      _profileProvider.dispose();
    }
    if (_ownsWishlistProvider) {
      _wishlistProvider.dispose();
    }
    if (_ownsProductFeedProvider) {
      _productFeedProvider.dispose();
    }
    if (_ownsAuthProvider) {
      _authProvider.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<TokenStorage>.value(value: _tokenStorage),
        Provider<ApiClient>.value(value: _apiClient),
        Provider<AuthRepository>.value(value: _authRepository),
        ChangeNotifierProvider<AuthProvider>.value(value: _authProvider),
        Provider<SearchHistoryStorage>.value(value: _searchHistoryStorage),
        Provider<ProductRepository>.value(value: _productRepository),
        ChangeNotifierProvider<ProductFeedProvider>.value(
          value: _productFeedProvider,
        ),
        Provider<WishlistRepository>.value(value: _wishlistRepository),
        ChangeNotifierProvider<WishlistProvider>.value(
          value: _wishlistProvider,
        ),
        Provider<FileRepository>.value(value: _fileRepository),
        Provider<SellerRepository>.value(value: _sellerRepository),
        Provider<ProfileRepository>.value(value: _profileRepository),
        ChangeNotifierProvider<ProfileProvider>.value(
          value: _profileProvider,
        ),
        ChangeNotifierProvider<BadgeProvider>.value(value: _badgeProvider),
        Provider<ChatRepository>.value(value: _chatRepository),
        ChangeNotifierProvider<ChatSocketService>.value(
          value: _chatSocketService,
        ),
        ChangeNotifierProvider<ChatProvider>.value(value: _chatProvider),
        Provider<TransactionRepository>.value(value: _transactionRepository),
        Provider<ReportRepository>.value(value: _reportRepository),
        Provider<AdminRepository>.value(value: _adminRepository),
      ],
      child: MaterialApp.router(
        title: 'Chợ Đồ Cũ Sinh Viên',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        routerConfig: _router,
        builder: (context, child) {
          return MobileFrameWrapper(
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}
