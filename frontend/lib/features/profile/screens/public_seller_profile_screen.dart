import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/product_card.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/user_avatar.dart';
import '../models/profile_models.dart';
import '../services/profile_repository.dart';

/// Màn hình hồ sơ công khai của người bán gồm 2 tab: Đang bán và Đánh giá.
class PublicSellerProfileScreen extends StatefulWidget {
  const PublicSellerProfileScreen({
    super.key,
    required this.userId,
    this.initialTab = 'products',
    this.repository,
  });

  final String userId;
  final String initialTab;
  final ProfileRepository? repository;

  @override
  State<PublicSellerProfileScreen> createState() =>
      _PublicSellerProfileScreenState();
}

class _PublicSellerProfileScreenState extends State<PublicSellerProfileScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  PublicProfile? _profile;
  List<SellerPublicProduct> _products = const <SellerPublicProduct>[];
  List<PublicReviewItem> _reviews = const <PublicReviewItem>[];
  int _productsTotalCount = 0;
  double _reviewAverage = 0;
  int _reviewCount = 0;

  bool _isLoadingProfile = false;
  bool _isLoadingProducts = false;
  bool _isLoadingReviews = false;
  bool _isLoadingMoreProducts = false;
  bool _isLoadingMoreReviews = false;
  bool _hasMoreProducts = false;
  bool _hasMoreReviews = false;
  int _productsPage = 1;
  int _reviewsPage = 1;
  int _profileLoadSeq = 0;
  int _productsLoadSeq = 0;
  int _reviewsLoadSeq = 0;

  String? _profileError;
  String? _productsError;
  String? _reviewsError;
  bool _isNotFound = false;

  ProfileRepository? get _repository =>
      widget.repository ?? _tryRead<ProfileRepository>(context);

  @override
  void initState() {
    super.initState();
    final startOnReviews = widget.initialTab.trim().toLowerCase() == 'reviews';
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: startOnReviews ? 1 : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadAll();
      }
    });
  }

  @override
  void didUpdateWidget(covariant PublicSellerProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      setState(() {
        _profile = null;
        _products = const <SellerPublicProduct>[];
        _reviews = const <PublicReviewItem>[];
        _productsTotalCount = 0;
        _reviewAverage = 0;
        _reviewCount = 0;
        _profileError = null;
        _productsError = null;
        _reviewsError = null;
        _isNotFound = false;
      });
      _loadAll();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait(<Future<void>>[
      _loadProfile(),
      _loadProducts(page: 1),
      _loadReviews(page: 1),
    ]);
  }

  Future<void> _loadProfile() async {
    final repo = _repository;
    if (repo == null) return;
    final seq = ++_profileLoadSeq;
    setState(() {
      _isLoadingProfile = true;
      _profileError = null;
      _isNotFound = false;
    });
    try {
      final profile = await repo.getPublicProfile(widget.userId);
      if (!mounted || seq != _profileLoadSeq) return;
      setState(() {
        _profile = profile;
        _reviewAverage = profile.reviewAverage;
        _reviewCount = profile.reviewCount;
        _isLoadingProfile = false;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _profileLoadSeq) return;
      setState(() {
        _isLoadingProfile = false;
        _isNotFound = error.statusCode == 404;
        _profileError = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted || seq != _profileLoadSeq) return;
      setState(() {
        _isLoadingProfile = false;
        _profileError = 'Không thể tải hồ sơ người bán. Vui lòng thử lại.';
      });
    }
  }

  Future<void> _loadProducts({required int page}) async {
    final repo = _repository;
    if (repo == null) return;
    final seq = ++_productsLoadSeq;
    setState(() {
      if (page == 1) {
        _isLoadingProducts = true;
        _productsError = null;
      } else {
        _isLoadingMoreProducts = true;
      }
    });
    try {
      final result = await repo.getSellerProducts(
        widget.userId,
        page: page,
        pageSize: 20,
      );
      if (!mounted || seq != _productsLoadSeq) return;
      setState(() {
        if (page == 1) {
          _products = result.items;
        } else {
          final seen = _products.map((item) => item.id).toSet();
          _products = <SellerPublicProduct>[
            ..._products,
            ...result.items.where((item) => seen.add(item.id)),
          ];
        }
        _productsTotalCount = result.meta.totalItems >= _products.length
            ? result.meta.totalItems
            : _products.length;
        _productsPage = result.meta.page;
        _hasMoreProducts = result.meta.hasMore;
        _isLoadingProducts = false;
        _isLoadingMoreProducts = false;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _productsLoadSeq) return;
      setState(() {
        _isLoadingProducts = false;
        _isLoadingMoreProducts = false;
        if (page == 1) _productsError = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted || seq != _productsLoadSeq) return;
      setState(() {
        _isLoadingProducts = false;
        _isLoadingMoreProducts = false;
        if (page == 1) {
          _productsError = 'Không thể tải danh sách tin đăng.';
        }
      });
    }
  }

  Future<void> _loadReviews({required int page}) async {
    final repo = _repository;
    if (repo == null) return;
    final seq = ++_reviewsLoadSeq;
    setState(() {
      if (page == 1) {
        _isLoadingReviews = true;
        _reviewsError = null;
      } else {
        _isLoadingMoreReviews = true;
      }
    });
    try {
      final result = await repo.getSellerReviews(
        widget.userId,
        page: page,
        pageSize: 20,
      );
      if (!mounted || seq != _reviewsLoadSeq) return;
      setState(() {
        _reviewAverage = result.averageRating;
        _reviewCount = result.reviewCount;
        if (page == 1) {
          _reviews = result.items;
        } else {
          final seen = _reviews.map((item) => item.id).toSet();
          _reviews = <PublicReviewItem>[
            ..._reviews,
            ...result.items.where((item) => seen.add(item.id)),
          ];
        }
        _reviewsPage = result.meta.page;
        _hasMoreReviews = result.meta.hasMore;
        _isLoadingReviews = false;
        _isLoadingMoreReviews = false;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _reviewsLoadSeq) return;
      setState(() {
        _isLoadingReviews = false;
        _isLoadingMoreReviews = false;
        if (page == 1) _reviewsError = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted || seq != _reviewsLoadSeq) return;
      setState(() {
        _isLoadingReviews = false;
        _isLoadingMoreReviews = false;
        if (page == 1) {
          _reviewsError = 'Không thể tải danh sách đánh giá.';
        }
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

  @override
  Widget build(BuildContext context) {
    if (_isNotFound && _profile == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Quay lại',
            onPressed: _handleBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text('Hồ sơ người bán'),
        ),
        body: EmptyStateView(
          icon: Icons.person_off_outlined,
          title: 'Không tìm thấy người bán',
          description:
              _profileError ??
              'Tài khoản này không còn khả dụng hoặc đường dẫn không đúng.',
          actionLabel: 'Về trang chủ',
          onAction: () => context.go(AppRoutes.home),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: _handleBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Hồ sơ người bán'),
      ),
      body: _isLoadingProfile && _profile == null
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : _profileError != null && _profile == null
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ErrorBanner(
                  message: _profileError!,
                  onRetry: _loadAll,
                ),
              ),
            )
          : NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) {
                return <Widget>[
                  SliverToBoxAdapter(
                    child: _PublicSellerHeader(
                      profile: _profile,
                      reviewAverage: _reviewAverage,
                      reviewCount: _reviewCount,
                    ),
                  ),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _PinnedTabBarDelegate(
                      TabBar(
                        controller: _tabController,
                        labelColor: AppColors.primary,
                        unselectedLabelColor: AppColors.textSecondary,
                        indicatorColor: AppColors.primary,
                        tabs: <Tab>[
                          Tab(text: 'Đang bán ($_productsTotalCount)'),
                          Tab(text: 'Đánh giá ($_reviewCount)'),
                        ],
                      ),
                    ),
                  ),
                ];
              },
              body: TabBarView(
                controller: _tabController,
                children: <Widget>[
                  _buildProductsTab(),
                  _buildReviewsTab(),
                ],
              ),
            ),
    );
  }

  Widget _buildProductsTab() {
    if (_isLoadingProducts) {
      return const ProductGridSkeleton(
        itemCount: 4,
        padding: EdgeInsets.all(16),
      );
    }

    if (_productsError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErrorBanner(
          message: _productsError!,
          onRetry: () => _loadProducts(page: 1),
        ),
      );
    }

    if (_products.isEmpty) {
      return const EmptyStateView(
        icon: Icons.inventory_2_outlined,
        title: 'Chưa có tin đăng công khai',
        description: 'Người bán này hiện chưa có món đồ nào đang mở bán.',
      );
    }

    final profileProductMap = <String, PublicProfileProduct>{
      for (final item in (_profile?.products ?? const <PublicProfileProduct>[]))
        item.id: item,
    };

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _loadProducts(page: 1),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gridWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth - 32
              : 360.0;
          final cardWidth = ((gridWidth - 12) / 2).clamp(110.0, 400.0);
          final imageWidth = (cardWidth - 16).clamp(90.0, 384.0);
          final imageHeight = imageWidth * 5 / 4;
          final textScale = MediaQuery.textScalerOf(context)
              .scale(1.0)
              .clamp(1.0, 3.0);
          final mainAxisExtent = imageHeight + 46 + (78 * textScale);

          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: mainAxisExtent,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = _products[index];
                      final enriched = profileProductMap[item.id];
                      return ProductCard(
                        title: item.title,
                        priceVnd: item.priceVnd,
                        condition: enriched?.condition ?? 'GOOD',
                        status: item.status,
                        area: enriched?.area,
                        imageUrl: item.coverImageUrl,
                        heroTag: 'seller-product-${item.id}',
                        onTap: () {
                          context.push(AppRoutes.productDetailPath(item.id));
                        },
                      );
                    },
                    childCount: _products.length,
                  ),
                ),
              ),
              if (_hasMoreProducts)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: OutlinedButton(
                      onPressed: _isLoadingMoreProducts
                          ? null
                          : () => _loadProducts(page: _productsPage + 1),
                      child: _isLoadingMoreProducts
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            )
                          : const Text('Xem thêm tin'),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildReviewsTab() {
    if (_isLoadingReviews) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_reviewsError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErrorBanner(
          message: _reviewsError!,
          onRetry: () => _loadReviews(page: 1),
        ),
      );
    }

    if (_reviews.isEmpty) {
      return const EmptyStateView(
        icon: Icons.star_outline_rounded,
        title: 'Chưa có đánh giá nào',
        description:
            'Đánh giá từ người mua sau các giao dịch hoàn tất sẽ hiển thị ở đây.',
      );
    }

    final distribution = computeRatingDistribution(_reviews);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _loadReviews(page: 1),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _RatingBreakdownCard(
            averageRating: _reviewAverage,
            reviewCount: _reviewCount,
            distribution: distribution,
            loadedCount: _reviews.length,
          ),
          const SizedBox(height: 14),
          ..._reviews.map(
            (review) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ReviewTileCard(review: review),
            ),
          ),
          if (_hasMoreReviews)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: OutlinedButton(
                onPressed: _isLoadingMoreReviews
                    ? null
                    : () => _loadReviews(page: _reviewsPage + 1),
                child: _isLoadingMoreReviews
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      )
                    : const Text('Xem thêm đánh giá'),
              ),
            ),
        ],
      ),
    );
  }
}

class _PublicSellerHeader extends StatelessWidget {
  const _PublicSellerHeader({
    required this.profile,
    required this.reviewAverage,
    required this.reviewCount,
  });

  final PublicProfile? profile;
  final double reviewAverage;
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final data = profile;
    if (data == null) return const SizedBox.shrink();

    final joinedText = data.createdAt != null
        ? 'Tham gia ${timeAgo(data.createdAt!.toLocal())}'
        : '';

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              UserAvatar(
                displayName: data.displayName,
                imageUrl: data.avatarUrl,
                radius: 34,
                borderColor: AppColors.primaryContainer,
                borderWidth: 2,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      data.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: RatingStars(
                        rating: reviewAverage,
                        size: 16,
                        showValue: reviewCount > 0,
                        reviewCount: reviewCount,
                      ),
                    ),
                    if (joinedText.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        joinedText,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (data.school != null && data.school!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Icon(
                  Icons.school_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        data.school!,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        data.schoolDisclaimer,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (data.bio != null && data.bio!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              data.bio!,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.verified_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${data.completedConfirmationsCount} giao dịch đã xác nhận',
                    style: textTheme.labelMedium?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingBreakdownCard extends StatelessWidget {
  const _RatingBreakdownCard({
    required this.averageRating,
    required this.reviewCount,
    required this.distribution,
    required this.loadedCount,
  });

  final double averageRating;
  final int reviewCount;
  final Map<int, int> distribution;
  final int loadedCount;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final denominator = loadedCount > 0 ? loadedCount : 1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final stackLayout = constraints.maxWidth < 290 || textScale >= 1.6;
            final summaryColumn = Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  averageRating.toStringAsFixed(1),
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RatingStars(rating: averageRating, size: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  '$reviewCount đánh giá',
                  textAlign: TextAlign.center,
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            );

            final barsColumn = Column(
              children: List<Widget>.generate(5, (idx) {
                final star = 5 - idx;
                final count = distribution[star] ?? 0;
                final ratio = (count / denominator).clamp(0.0, 1.0);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: textScale >= 1.5 ? 42 : 26,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '$star★',
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 7,
                            backgroundColor: AppColors.skeleton,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.accent,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: textScale >= 1.5 ? 36 : 24,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            '$count',
                            textAlign: TextAlign.end,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            );

            if (stackLayout) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  summaryColumn,
                  const SizedBox(height: 12),
                  barsColumn,
                ],
              );
            }

            return Row(
              children: <Widget>[
                SizedBox(width: 96, child: summaryColumn),
                const SizedBox(width: 16),
                Expanded(child: barsColumn),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReviewTileCard extends StatelessWidget {
  const _ReviewTileCard({required this.review});

  final PublicReviewItem review;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dateText = review.createdAt != null
        ? timeAgo(review.createdAt!.toLocal())
        : '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                UserAvatar(
                  displayName: review.buyerDisplayName,
                  radius: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        review.buyerDisplayName,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          RatingStars(
                            rating: review.rating.toDouble(),
                            size: 14,
                          ),
                          if (dateText.isNotEmpty)
                            Text(
                              dateText,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (review.comment != null && review.comment!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                review.comment!,
                style: textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
            ],
            if (review.productTitle.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.shopping_bag_outlined,
                      size: 13,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        review.productTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PinnedTabBarDelegate extends SliverPersistentHeaderDelegate {
  _PinnedTabBarDelegate(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: AppColors.surface,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedTabBarDelegate oldDelegate) {
    return oldDelegate.tabBar != tabBar;
  }
}

T? _tryRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}
