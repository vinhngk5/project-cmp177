import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/condition_chip.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../chat/services/chat_repository.dart';
import '../../reports/widgets/report_product_sheet.dart';
import '../../wishlist/models/wishlist_models.dart';
import '../../wishlist/providers/wishlist_provider.dart';
import '../models/product_models.dart';
import '../services/product_repository.dart';

const List<String> _safetyTips = <String>[
  'Gặp trực tiếp tại nơi công cộng trong khuôn viên trường hoặc khu vực đông người.',
  'Kiểm tra kỹ món đồ trước khi thanh toán và không chuyển cọc trước khi nhận hàng.',
  'Giữ toàn bộ trao đổi trong ứng dụng để dễ dàng đối chiếu khi cần hỗ trợ.',
  'Nếu thấy giá rẻ bất thường hoặc dấu hiệu lừa đảo, hãy báo cáo tin đăng ngay.',
];

/// Màn hình chi tiết sản phẩm đầy đủ ảnh phóng to, thông tin người bán và hành động theo ngữ cảnh.
class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.productId,
    this.repository,
    this.initialProduct,
    this.onChatWithSeller,
    this.onOpenSellerProfile,
    this.onReportProduct,
    this.onEditProduct,
    this.onManageProduct,
  });

  final String productId;
  final ProductRepository? repository;
  final ProductDetail? initialProduct;
  final ValueChanged<ProductDetail>? onChatWithSeller;
  final ValueChanged<ProductSellerDetail>? onOpenSellerProfile;
  final ValueChanged<ProductDetail>? onReportProduct;
  final ValueChanged<ProductDetail>? onEditProduct;
  final ValueChanged<ProductDetail>? onManageProduct;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final PageController _pageController = PageController();

  ProductDetail? _detail;
  bool _isLoading = false;
  bool _isNotFound = false;
  bool _isSharing = false;
  bool _isDescriptionExpanded = false;
  bool _showAllTips = false;
  String? _errorMessage;
  int _currentImageIndex = 0;
  int _loadSequence = 0;

  ProductRepository? get _repository =>
      widget.repository ?? _tryRead<ProductRepository>(context);

  @override
  void initState() {
    super.initState();
    _detail = widget.initialProduct;
    if (_detail == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadDetail();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ProductDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      _loadSequence++;
      _detail = widget.initialProduct;
      _currentImageIndex = 0;
      _isDescriptionExpanded = false;
      _showAllTips = false;
      _isNotFound = false;
      _errorMessage = null;
      _isLoading = false;
      if (_detail == null) {
        _loadDetail();
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    final repo = _repository;
    if (repo == null) {
      setState(() {
        _errorMessage = 'Không thể khởi tạo dữ liệu sản phẩm.';
        _isLoading = false;
      });
      return;
    }

    final seq = ++_loadSequence;
    setState(() {
      _isLoading = true;
      _isNotFound = false;
      _errorMessage = null;
    });

    try {
      final result = await repo.getProductDetail(widget.productId);
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _detail = result;
        _isLoading = false;
        _currentImageIndex = 0;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _isNotFound = error.statusCode == 404;
        _errorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Không thể tải thông tin sản phẩm. Vui lòng thử lại.';
      });
    }
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  void _redirectToLogin() {
    final target = AppRoutes.productDetailPath(widget.productId);
    context.push(
      Uri(
        path: AppRoutes.login,
        queryParameters: <String, String>{'redirect': target},
      ).toString(),
    );
  }

  Future<void> _handleShare() async {
    if (_isSharing) return;
    final repo = _repository;
    if (repo == null) return;

    setState(() => _isSharing = true);
    try {
      final metadata = await repo.getShareMetadata(widget.productId);
      final url = metadata.canonicalUrl.trim();
      if (url.isEmpty) {
        if (!mounted) return;
        showAppSnackBar(
          context,
          'Chưa có liên kết chia sẻ cho tin đăng này.',
          type: AppSnackBarType.error,
        );
        return;
      }
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Đã sao chép liên kết chia sẻ sản phẩm.',
        type: AppSnackBarType.success,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        error.toUserMessage(),
        type: AppSnackBarType.error,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể tạo liên kết chia sẻ lúc này.',
        type: AppSnackBarType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  Future<void> _handleToggleFavorite() async {
    final auth = _tryRead<AuthProvider>(context);
    if (auth == null || !auth.isAuthenticated) {
      showAppSnackBar(
        context,
        'Vui lòng đăng nhập để lưu tin yêu thích.',
        type: AppSnackBarType.info,
      );
      _redirectToLogin();
      return;
    }

    final wishlist = _tryRead<WishlistProvider>(context);
    if (wishlist == null) return;

    final detail = _detail;
    final outcome = await wishlist.toggleFavorite(
      widget.productId,
      fallbackItem: detail != null
          ? WishlistItem.fromProductDetail(detail)
          : null,
    );
    if (!mounted) return;

    if (!outcome.success && outcome.errorMessage != null) {
      showAppSnackBar(
        context,
        outcome.errorMessage!,
        type: AppSnackBarType.error,
      );
    } else if (outcome.success) {
      showAppSnackBar(
        context,
        outcome.isFavorite
            ? 'Đã thêm vào danh sách yêu thích.'
            : 'Đã bỏ khỏi danh sách yêu thích.',
        type: AppSnackBarType.success,
      );
    }
  }

  bool _isStartingChat = false;

  Future<void> _handleChat(ProductDetail detail) async {
    final auth = _tryRead<AuthProvider>(context);
    if (auth == null || !auth.isAuthenticated) {
      _redirectToLogin();
      return;
    }
    if (widget.onChatWithSeller != null) {
      widget.onChatWithSeller!(detail);
      return;
    }
    final chatRepo = _tryRead<ChatRepository>(context);
    if (chatRepo == null) {
      showAppSnackBar(
        context,
        'Tính năng nhắn tin trực tiếp hiện chưa sẵn sàng.',
        type: AppSnackBarType.info,
      );
      return;
    }
    if (_isStartingChat) return;
    _isStartingChat = true;
    try {
      final ref = await chatRepo.createOrFindConversation(detail.id);
      if (!mounted) return;
      final enriched = ref.copyWith(
        productTitle: detail.title,
        productPriceVnd: detail.priceVnd,
        productCoverImageUrl: detail.coverImageUrl,
        productStatus: detail.status,
        otherParticipantId: detail.seller.id,
        otherParticipantName: detail.seller.displayName,
      );
      context.push(AppRoutes.chatRoomPath(enriched.id), extra: enriched);
    } on ApiException catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        error.toUserMessage(),
        type: AppSnackBarType.error,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể mở cuộc trò chuyện lúc này. Vui lòng thử lại.',
        type: AppSnackBarType.error,
      );
    } finally {
      _isStartingChat = false;
    }
  }

  void _handleOpenSellerProfile(ProductSellerDetail seller) {
    if (widget.onOpenSellerProfile != null) {
      widget.onOpenSellerProfile!(seller);
      return;
    }
    context.push(AppRoutes.userProfilePath(seller.id));
  }

  Future<void> _handleReport(ProductDetail detail) async {
    if (widget.onReportProduct != null) {
      widget.onReportProduct!(detail);
      return;
    }
    final auth = _tryRead<AuthProvider>(context);
    if (auth == null || !auth.isAuthenticated) {
      showAppSnackBar(
        context,
        'Vui lòng đăng nhập để báo cáo tin đăng.',
        type: AppSnackBarType.info,
      );
      _redirectToLogin();
      return;
    }
    final currentUserId = auth.user?.id;
    if (currentUserId != null &&
        currentUserId.isNotEmpty &&
        currentUserId == detail.sellerId) {
      showAppSnackBar(
        context,
        'Bạn không thể tự báo cáo tin đăng của chính mình.',
        type: AppSnackBarType.warning,
      );
      return;
    }
    await ReportProductSheet.show(
      context,
      productId: detail.id,
      productTitle: detail.title,
      priceVnd: detail.priceVnd,
      coverImageUrl: detail.coverImageUrl,
    );
  }

  void _handleEdit(ProductDetail detail) {
    if (widget.onEditProduct != null) {
      widget.onEditProduct!(detail);
      return;
    }
    context.push(AppRoutes.editProductPath(detail.id));
  }

  void _handleManage(ProductDetail detail) {
    if (widget.onManageProduct != null) {
      widget.onManageProduct!(detail);
      return;
    }
    context.push(AppRoutes.myProducts);
  }

  void _openFullScreenGallery(List<ProductImageItem> images, int initialIndex) {
    if (images.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _FullScreenImageViewer(
          images: images,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = _tryWatch<AuthProvider>(context);
    final wishlist = _tryWatch<WishlistProvider>(context);
    final isFavorite = wishlist?.isFavorite(widget.productId) ?? false;

    final detail = _detail;
    final currentUserId = auth?.user?.id;
    final isOwner =
        detail != null &&
        currentUserId != null &&
        currentUserId.isNotEmpty &&
        currentUserId == detail.sellerId;

    final showFallbackAppBar = detail == null && !_isLoading;

    return Scaffold(
      backgroundColor: detail == null
          ? AppColors.background
          : AppColors.surface,
      appBar: showFallbackAppBar
          ? AppBar(
              leading: IconButton(
                tooltip: 'Quay lại',
                onPressed: _handleBack,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              title: const Text('Chi tiết sản phẩm'),
            )
          : null,
      body: _buildBody(detail, isFavorite, isOwner: isOwner),
      bottomNavigationBar: detail == null
          ? null
          : _DetailBottomBar(
              detail: detail,
              isOwner: isOwner,
              isFavorite: isFavorite,
              onToggleFavorite: _handleToggleFavorite,
              onChat: () => _handleChat(detail),
              onEdit: () => _handleEdit(detail),
              onManage: () => _handleManage(detail),
            ),
    );
  }

  Widget _buildBody(
    ProductDetail? detail,
    bool isFavorite, {
    required bool isOwner,
  }) {
    if (_isLoading && detail == null) {
      return const _DetailLoadingSkeleton();
    }

    if (_isNotFound && detail == null) {
      return EmptyStateView(
        icon: Icons.inventory_2_outlined,
        title: 'Tin đăng không còn tồn tại',
        description:
            _errorMessage ??
            'Có thể người bán đã xóa hoặc tin này đã bị gỡ khỏi chợ.',
        actionLabel: 'Về trang chủ',
        onAction: () => context.go(AppRoutes.home),
      );
    }

    if (_errorMessage != null && detail == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            ErrorBanner(
              message: _errorMessage!,
              onRetry: _loadDetail,
            ),
          ],
        ),
      );
    }

    if (detail == null) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;
    final postedTime = detail.createdAt != null
        ? timeAgo(detail.createdAt!.toLocal())
        : '';
    final images = detail.images;
    final isSold = detail.isSold;
    final visibleTips = _showAllTips
        ? _safetyTips
        : _safetyTips.take(2).toList(growable: false);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _loadDetail,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _ImageGalleryHeader(
              productId: detail.id,
              title: detail.title,
              images: images,
              isSold: isSold,
              isFavorite: isFavorite,
              isSharing: _isSharing,
              currentIndex: _currentImageIndex,
              pageController: _pageController,
              onPageChanged: (index) {
                setState(() => _currentImageIndex = index);
              },
              onTapImage: (index) => _openFullScreenGallery(images, index),
              onBack: _handleBack,
              onShare: _handleShare,
              onToggleFavorite: _handleToggleFavorite,
            ),
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: detail.isFree
                              ? Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.accent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      'Cho tặng',
                                      style: TextStyle(
                                        color: AppColors.onAccent,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  formatVnd(detail.priceVnd),
                                  style: textTheme.headlineSmall?.copyWith(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    color: isSold
                                        ? AppColors.textSecondary
                                        : AppColors.primary,
                                    decoration: isSold
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                        ),
                        if (!detail.isAvailable)
                          StatusBadge(status: detail.status),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      detail.title,
                      style: textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        ConditionChip(condition: detail.condition),
                        if (detail.area != null &&
                            detail.area!.trim().isNotEmpty)
                          _MetaChip(
                            icon: Icons.location_on_outlined,
                            label: detail.area!,
                          ),
                        if (detail.negotiable && !detail.isFree)
                          const _MetaChip(
                            icon: Icons.handshake_outlined,
                            label: 'Thương lượng được',
                            backgroundColor: AppColors.primaryContainer,
                            foregroundColor: AppColors.primary,
                          ),
                        if (detail.category.name.isNotEmpty)
                          _MetaChip(
                            icon: Icons.label_outline_rounded,
                            label: detail.category.name,
                          ),
                      ],
                    ),
                    if (postedTime.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Đăng $postedTime',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    _SellerCard(
                      seller: detail.seller,
                      onViewProfile: () =>
                          _handleOpenSellerProfile(detail.seller),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Mô tả chi tiết',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ExpandableDescription(
                      text: detail.description.trim().isEmpty
                          ? 'Người bán chưa thêm mô tả chi tiết cho món đồ này.'
                          : detail.description,
                      expanded: _isDescriptionExpanded,
                      onToggle: () {
                        setState(() {
                          _isDescriptionExpanded = !_isDescriptionExpanded;
                        });
                      },
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              const Icon(
                                Icons.shield_outlined,
                                color: AppColors.primary,
                                size: 22,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Mẹo giao dịch an toàn',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...visibleTips.map(
                            (tip) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const Text(
                                    '• ',
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      tip,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: AppColors.textPrimary,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() => _showAllTips = !_showAllTips);
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              minimumSize: const Size(48, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              _showAllTips ? 'Thu gọn' : 'Xem thêm',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isOwner) ...<Widget>[
                      const SizedBox(height: 12),
                      Center(
                        child: TextButton.icon(
                          onPressed: () => _handleReport(detail),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(Icons.flag_outlined, size: 18),
                          label: const Text('Báo cáo tin này'),
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageGalleryHeader extends StatelessWidget {
  const _ImageGalleryHeader({
    required this.productId,
    required this.title,
    required this.images,
    required this.isSold,
    required this.isFavorite,
    required this.isSharing,
    required this.currentIndex,
    required this.pageController,
    required this.onPageChanged,
    required this.onTapImage,
    required this.onBack,
    required this.onShare,
    required this.onToggleFavorite,
  });

  final String productId;
  final String title;
  final List<ProductImageItem> images;
  final bool isSold;
  final bool isFavorite;
  final bool isSharing;
  final int currentIndex;
  final PageController pageController;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onTapImage;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final total = images.length;

    return AspectRatio(
      aspectRatio: 4 / 3,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (total == 0)
            Hero(
              tag: 'product-image-$productId',
              child: const ColoredBox(
                color: AppColors.skeleton,
                child: Center(
                  child: Icon(
                    Icons.image_outlined,
                    size: 56,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            )
          else
            PageView.builder(
              controller: pageController,
              itemCount: total,
              onPageChanged: onPageChanged,
              itemBuilder: (context, index) {
                final resolvedUrl = AppConfig.resolveImageUrl(images[index].url);
                final imageWidget = resolvedUrl != null
                    ? Image.network(
                        resolvedUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const ColoredBox(
                          color: AppColors.skeleton,
                          child: Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 48,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : const ColoredBox(
                        color: AppColors.skeleton,
                        child: Center(
                          child: Icon(
                            Icons.image_outlined,
                            size: 48,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      );

                return GestureDetector(
                  onTap: () => onTapImage(index),
                  child: index == 0
                      ? Hero(
                          tag: 'product-image-$productId',
                          child: imageWidget,
                        )
                      : imageWidget,
                );
              },
            ),
          if (isSold)
            IgnorePointer(
              child: ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.35),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.soldContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Đã bán',
                      style: TextStyle(
                        color: AppColors.sold,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Row(
                  children: <Widget>[
                    _OverlayCircleButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Quay lại',
                      onPressed: onBack,
                    ),
                    const Spacer(),
                    _OverlayCircleButton(
                      icon: Icons.share_rounded,
                      tooltip: 'Chia sẻ',
                      isBusy: isSharing,
                      onPressed: onShare,
                    ),
                    const SizedBox(width: 6),
                    _OverlayCircleButton(
                      icon: isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      iconColor: isFavorite
                          ? AppColors.danger
                          : AppColors.textPrimary,
                      tooltip: isFavorite
                          ? 'Bỏ khỏi yêu thích'
                          : 'Thêm vào yêu thích',
                      onPressed: onToggleFavorite,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (total > 0)
            Positioned(
              left: 16,
              right: 16,
              bottom: 34,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  if (total > 1)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List<Widget>.generate(total, (index) {
                        final active = index == currentIndex;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.only(right: 5),
                          width: active ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: active
                                ? AppColors.surface
                                : AppColors.surface.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        );
                      }),
                    )
                  else
                    const SizedBox.shrink(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${currentIndex + 1}/$total',
                      style: const TextStyle(
                        color: AppColors.surface,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 24,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayCircleButton extends StatelessWidget {
  const _OverlayCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconColor = AppColors.textPrimary,
    this.isBusy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color iconColor;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: isBusy ? null : onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.90),
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: AppColors.textPrimary.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: isBusy
                      ? const Padding(
                          padding: EdgeInsets.all(11),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : Icon(icon, size: 20, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    this.backgroundColor = AppColors.background,
    this.foregroundColor = AppColors.textSecondary,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: foregroundColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SellerCard extends StatelessWidget {
  const _SellerCard({
    required this.seller,
    required this.onViewProfile,
  });

  final ProductSellerDetail seller;
  final VoidCallback onViewProfile;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasSchool = seller.school != null && seller.school!.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          UserAvatar(
            displayName: seller.displayName,
            imageUrl: seller.avatarUrl,
            radius: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  seller.displayName.isEmpty
                      ? 'Người bán'
                      : seller.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (hasSchool) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    seller.school!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: RatingStars(
                    rating: seller.reviewAverage,
                    reviewCount: seller.reviewCount,
                    showValue: true,
                    size: 14,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onViewProfile,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              side: const BorderSide(color: AppColors.primary),
              foregroundColor: AppColors.primary,
            ),
            child: const Text(
              'Xem hồ sơ',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandableDescription extends StatelessWidget {
  const _ExpandableDescription({
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.bodyMedium?.copyWith(
      color: AppColors.textPrimary,
      height: 1.5,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final span = TextSpan(text: text, style: style);
        final painter = TextPainter(
          text: span,
          maxLines: 4,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              text,
              style: style,
              maxLines: expanded ? null : 4,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            if (overflows || expanded)
              TextButton(
                onPressed: onToggle,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 0),
                  minimumSize: const Size(48, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(expanded ? 'Thu gọn' : 'Xem thêm'),
              ),
          ],
        );
      },
    );
  }
}

class _DetailBottomBar extends StatelessWidget {
  const _DetailBottomBar({
    required this.detail,
    required this.isOwner,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onChat,
    required this.onEdit,
    required this.onManage,
  });

  final ProductDetail detail;
  final bool isOwner;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback onChat;
  final VoidCallback onEdit;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: const Border(top: BorderSide(color: AppColors.border)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppColors.textPrimary.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: isOwner
                ? Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onEdit,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Sửa tin',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: onManage,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Icon(Icons.inventory_2_outlined, size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Quản lý tin',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton(
                          onPressed: detail.isAvailable ? onChat : null,
                          style: FilledButton.styleFrom(
                            disabledBackgroundColor: AppColors.skeleton,
                            disabledForegroundColor: AppColors.textSecondary,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Icon(
                                detail.isAvailable
                                    ? Icons.chat_bubble_outline_rounded
                                    : Icons.sell_rounded,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  detail.isSold
                                      ? 'Tin đã bán'
                                      : detail.isAvailable
                                      ? 'Nhắn tin cho người bán'
                                      : 'Không còn khả dụng',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: OutlinedButton(
                          onPressed: onToggleFavorite,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(52, 52),
                            side: BorderSide(
                              color: isFavorite
                                  ? AppColors.danger
                                  : AppColors.border,
                            ),
                            backgroundColor: isFavorite
                                ? AppColors.dangerContainer
                                : AppColors.surface,
                          ),
                          child: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            semanticLabel: isFavorite
                                ? 'Bỏ khỏi yêu thích'
                                : 'Thêm vào yêu thích',
                            color: isFavorite
                                ? AppColors.danger
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _FullScreenImageViewer extends StatefulWidget {
  const _FullScreenImageViewer({
    required this.images,
    required this.initialIndex,
  });

  final List<ProductImageItem> images;
  final int initialIndex;

  @override
  State<_FullScreenImageViewer> createState() => _FullScreenImageViewerState();
}

class _FullScreenImageViewerState extends State<_FullScreenImageViewer> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: AppColors.surface,
        leading: IconButton(
          tooltip: 'Đóng xem ảnh',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(
          '${_index + 1}/${widget.images.length}',
          style: const TextStyle(color: AppColors.surface),
        ),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.images.length,
        onPageChanged: (value) => setState(() => _index = value),
        itemBuilder: (context, idx) {
          final url = AppConfig.resolveImageUrl(widget.images[idx].url);
          if (url == null) {
            return const Center(
              child: Icon(
                Icons.image_outlined,
                color: AppColors.surface,
                size: 64,
              ),
            );
          }
          return InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: Center(
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: AppColors.surface,
                  size: 64,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailLoadingSkeleton extends StatelessWidget {
  const _DetailLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const <Widget>[
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ShimmerSkeleton(
              width: double.infinity,
              height: double.infinity,
              borderRadius: 0,
            ),
          ),
          Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ShimmerSkeleton(width: 140, height: 28),
                SizedBox(height: 12),
                ShimmerSkeleton(width: double.infinity, height: 20),
                SizedBox(height: 8),
                ShimmerSkeleton(width: 220, height: 20),
                SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    ShimmerSkeleton(width: 80, height: 28, borderRadius: 999),
                    SizedBox(width: 8),
                    ShimmerSkeleton(width: 100, height: 28, borderRadius: 999),
                  ],
                ),
                SizedBox(height: 24),
                ShimmerSkeleton(
                  width: double.infinity,
                  height: 76,
                  borderRadius: 16,
                ),
                SizedBox(height: 20),
                ShimmerSkeleton(width: double.infinity, height: 14),
                SizedBox(height: 8),
                ShimmerSkeleton(width: double.infinity, height: 14),
                SizedBox(height: 8),
                ShimmerSkeleton(width: 180, height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

T? _tryRead<T>(BuildContext context) {
  try {
    return Provider.of<T>(context, listen: false);
  } on ProviderNotFoundException {
    return null;
  }
}

T? _tryWatch<T>(BuildContext context) {
  try {
    return Provider.of<T>(context, listen: true);
  } on ProviderNotFoundException {
    return null;
  }
}
