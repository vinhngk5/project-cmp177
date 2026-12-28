import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/admin/screens/admin_queue_screen.dart';
import '../../features/admin/screens/admin_report_detail_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/screens/banned_screen.dart';
import '../../features/auth/screens/forgot_reset_password_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/auth/screens/splash_screen.dart';
import '../../features/auth/screens/verify_email_screen.dart';
import '../../features/chat/models/chat_models.dart';
import '../../features/chat/screens/chat_room_screen.dart';
import '../../features/chat/screens/conversation_list_screen.dart';
import '../../features/products/screens/home_screen.dart';
import '../../features/products/screens/product_detail_screen.dart';
import '../../features/profile/screens/edit_profile_screen.dart';
import '../../features/profile/screens/my_profile_screen.dart';
import '../../features/profile/screens/public_seller_profile_screen.dart';
import '../../features/reports/screens/my_report_detail_screen.dart';
import '../../features/reports/screens/my_reports_screen.dart';
import '../../features/seller/screens/my_products_screen.dart';
import '../../features/seller/screens/post_product_wizard_screen.dart';
import '../../features/shell/main_navigation_shell.dart';
import '../../features/transactions/screens/create_review_screen.dart';
import '../../features/transactions/screens/pending_reviews_screen.dart';
import '../../features/wishlist/screens/wishlist_screen.dart';
import '../widgets/empty_state_view.dart';

/// Danh sách đường dẫn chuẩn của toàn ứng dụng.
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/splash';
  static const String login = '/login';
  static const String register = '/register';
  static const String verifyEmail = '/verify-email';
  static const String forgotPassword = '/forgot-password';
  static const String banned = '/banned';
  static const String home = '/home';
  static const String post = '/post';
  static const String messages = '/messages';
  static const String chatRoom = '/chat/:conversationId';
  static const String profile = '/profile';
  static const String editProfile = '/profile/edit';
  static const String myProducts = '/my-products';
  static const String pendingReviews = '/pending-reviews';
  static const String createReview = '/reviews/create/:confirmationId';
  static const String myReports = '/my-reports';
  static const String myReportDetail = '/my-reports/:id';
  static const String wishlist = '/wishlist';
  static const String admin = '/admin';
  static const String adminReportDetail = '/admin/reports/:id';
  static const String productDetail = '/products/:id';
  static const String editProduct = '/products/:id/edit';
  static const String userProfile = '/users/:id';

  static String productDetailPath(String productId) => '/products/$productId';
  static String editProductPath(String productId) =>
      '/products/$productId/edit';
  static String userProfilePath(String userId) => '/users/$userId';
  static String chatRoomPath(String conversationId) => '/chat/$conversationId';
  static String createReviewPath(String confirmationId) =>
      '/reviews/create/$confirmationId';
  static String myReportDetailPath(String reportId) => '/my-reports/$reportId';
  static String adminReportDetailPath(String reportId) =>
      '/admin/reports/$reportId';
}

const Set<String> _authPaths = <String>{
  AppRoutes.login,
  AppRoutes.register,
  AppRoutes.verifyEmail,
  AppRoutes.forgotPassword,
};

const Set<String> _protectedPaths = <String>{
  AppRoutes.post,
  AppRoutes.messages,
  '/chat',
  '/reviews',
  AppRoutes.profile,
  AppRoutes.editProfile,
  AppRoutes.myProducts,
  AppRoutes.pendingReviews,
  AppRoutes.myReports,
  AppRoutes.wishlist,
};

const Set<String> _adminPaths = <String>{AppRoutes.admin};

final RegExp _editProductPathPattern = RegExp(r'^/products/[^/]+/edit/?$');

bool _matchesSection(String location, Set<String> prefixes) {
  for (final prefix in prefixes) {
    if (location == prefix || location.startsWith('$prefix/')) {
      return true;
    }
  }
  return false;
}

bool _isProtectedLocation(String location) {
  return _matchesSection(location, _protectedPaths) ||
      _editProductPathPattern.hasMatch(location);
}

String? _resolveSafeRedirect(String? rawRedirect, {required bool isAdmin}) {
  if (rawRedirect == null) return null;
  final trimmed = rawRedirect.trim();
  if (trimmed.isEmpty) return null;
  if (!trimmed.startsWith('/') || trimmed.startsWith('//')) return null;

  final parsed = Uri.tryParse(trimmed);
  if (parsed == null || parsed.hasScheme || parsed.hasAuthority) return null;

  final normalized = parsed.normalizePath();
  final path = normalized.path;
  if (!path.startsWith('/') || path.startsWith('//')) return null;
  if (path == AppRoutes.splash ||
      path == AppRoutes.banned ||
      _authPaths.contains(path)) {
    return null;
  }
  if (_matchesSection(path, _adminPaths) && !isAdmin) {
    return null;
  }
  return normalized.toString();
}

/// Hàm tính toán chuyển hướng theo trạng thái phiên xác thực, tránh vòng lặp vô hạn.
String? resolveAuthRedirect(AuthProvider authProvider, GoRouterState state) {
  final location = state.matchedLocation;

  if (authProvider.isInitializing) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (authProvider.isBanned) {
    return location == AppRoutes.banned ? null : AppRoutes.banned;
  }

  if (location == AppRoutes.banned) {
    return authProvider.isAuthenticated ? AppRoutes.home : AppRoutes.login;
  }

  if (location == AppRoutes.splash) {
    return authProvider.isAuthenticated ? AppRoutes.home : AppRoutes.login;
  }

  if (location == '/') {
    return AppRoutes.home;
  }

  if (!authProvider.isAuthenticated) {
    if (_isProtectedLocation(location) ||
        _matchesSection(location, _adminPaths)) {
      return Uri(
        path: AppRoutes.login,
        queryParameters: <String, String>{'redirect': state.uri.toString()},
      ).toString();
    }
    return null;
  }

  if (_matchesSection(location, _adminPaths) && !authProvider.isAdmin) {
    return AppRoutes.home;
  }

  if (location == AppRoutes.login || location == AppRoutes.register) {
    final safeRedirect = _resolveSafeRedirect(
      state.uri.queryParameters['redirect'],
      isAdmin: authProvider.isAdmin,
    );
    return safeRedirect ?? AppRoutes.home;
  }

  return null;
}

/// Tạo đối tượng điều hướng `GoRouter` gắn chặt với [AuthProvider].
GoRouter createAppRouter(
  AuthProvider authProvider, {
  String initialLocation = AppRoutes.splash,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: authProvider,
    redirect: (context, state) => resolveAuthRedirect(authProvider, state),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => LoginScreen(
          redirectTo: state.uri.queryParameters['redirect'],
        ),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (context, state) => VerifyEmailScreen(
          initialEmail: state.uri.queryParameters['email'],
        ),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (context, state) => const ForgotResetPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.banned,
        builder: (context, state) => const BannedScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainNavigationShell(
            currentIndex: navigationShell.currentIndex,
            onSelectTab: (index) {
              navigationShell.goBranch(
                index,
                initialLocation: index == navigationShell.currentIndex,
              );
            },
            child: navigationShell,
          );
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.post,
                builder: (context, state) => const PostProductWizardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.messages,
                builder: (context, state) => const ConversationListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.profile,
                builder: (context, state) => const MyProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.productDetail,
        builder: (context, state) => ProductDetailScreen(
          productId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.editProduct,
        builder: (context, state) => PostProductWizardScreen(
          productId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.myProducts,
        builder: (context, state) {
          final rawTab = state.uri.queryParameters['tab']?.toUpperCase() ?? '';
          final initialStatus = switch (rawTab) {
            'HIDDEN' => 'HIDDEN',
            'SOLD' => 'SOLD',
            _ => 'AVAILABLE',
          };
          return MyProductsScreen(initialStatus: initialStatus);
        },
      ),
      GoRoute(
        path: AppRoutes.editProfile,
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.wishlist,
        builder: (context, state) => const WishlistScreen(),
      ),
      GoRoute(
        path: AppRoutes.chatRoom,
        builder: (context, state) {
          final extra = state.extra;
          return ChatRoomScreen(
            conversationId: state.pathParameters['conversationId'] ?? '',
            initialConversation: extra is ConversationSummary ? extra : null,
            initialRef: extra is ConversationRef ? extra : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.pendingReviews,
        builder: (context, state) => const PendingReviewsScreen(),
      ),
      GoRoute(
        path: AppRoutes.createReview,
        builder: (context, state) {
          final extra = state.extra;
          return CreateReviewScreen(
            confirmationId: state.pathParameters['confirmationId'] ?? '',
            args: extra is CreateReviewArgs ? extra : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.myReports,
        builder: (context, state) => const MyReportsScreen(),
      ),
      GoRoute(
        path: AppRoutes.myReportDetail,
        builder: (context, state) => MyReportDetailScreen(
          reportId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.userProfile,
        builder: (context, state) => PublicSellerProfileScreen(
          userId: state.pathParameters['id'] ?? '',
          initialTab: state.uri.queryParameters['tab'] ?? 'products',
        ),
      ),
      GoRoute(
        path: AppRoutes.admin,
        builder: (context, state) => const AdminQueueScreen(),
      ),
      GoRoute(
        path: AppRoutes.adminReportDetail,
        builder: (context, state) => AdminReportDetailScreen(
          reportId: state.pathParameters['id'] ?? '',
        ),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('Không tìm thấy trang')),
      body: EmptyStateView(
        icon: Icons.search_off_rounded,
        title: 'Trang bạn tìm không tồn tại',
        description: 'Có thể đường dẫn đã thay đổi hoặc bạn gõ nhầm địa chỉ.',
        actionLabel: 'Về trang chủ',
        onAction: () => context.go(AppRoutes.home),
      ),
    ),
  );
}
