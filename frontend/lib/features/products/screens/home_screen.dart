import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/product_card.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../auth/providers/auth_provider.dart';
import '../../wishlist/models/wishlist_models.dart';
import '../../wishlist/providers/wishlist_provider.dart';
import '../models/product_models.dart';
import '../providers/product_feed_provider.dart';
import '../services/search_history_storage.dart';
import '../widgets/filter_bottom_sheet.dart';

/// Màn hình Trang chủ duyệt danh mục, tìm kiếm và lưới sản phẩm.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.onOpenProduct,
    this.onOpenPost,
    this.onOpenWishlist,
    this.searchHistoryStorage,
    this.autoLoad = true,
  });

  final ValueChanged<ProductListItem>? onOpenProduct;
  final VoidCallback? onOpenPost;
  final VoidCallback? onOpenWishlist;
  final SearchHistoryStorage? searchHistoryStorage;
  final bool autoLoad;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _pendingInitialLoad = false;

  SearchHistoryStorage get _historyStorage =>
      widget.searchHistoryStorage ??
      _tryRead<SearchHistoryStorage>(context) ??
      SearchHistoryStorage();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    if (widget.autoLoad) {
      _pendingInitialLoad = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pendingInitialLoad = false;
        final feed = _tryRead<ProductFeedProvider>(context);
        if (feed != null && !feed.hasLoadedOnce && !feed.isLoading) {
          unawaited(feed.loadInitial());
        } else if (feed != null &&
            feed.categories.isEmpty &&
            !feed.isLoadingCategories) {
          unawaited(feed.loadCategories());
          setState(() {});
        } else {
          setState(() {});
        }
        if (feed != null && _searchController.text != feed.filter.query) {
          _searchController.text = feed.filter.query;
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 320) {
      final feed = _tryRead<ProductFeedProvider>(context);
      if (feed != null &&
          feed.hasMore &&
          !feed.isLoadingMore &&
          !feed.isLoading &&
          !feed.isRefreshing &&
          feed.loadMoreErrorMessage == null) {
        unawaited(feed.loadMore());
      }
    }
  }

  Future<void> _submitSearch(ProductFeedProvider feed, String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) {
      unawaited(_historyStorage.add(trimmed));
    }
    await feed.submitQuery(raw);
  }

  Future<void> _openFilterSheet(ProductFeedProvider feed) async {
    final recent = await _historyStorage.load();
    if (!mounted) return;
    final result = await FilterBottomSheet.show(
      context,
      initialFilter: feed.filter,
      categories: feed.categories,
      recentSearches: recent,
      onRemoveRecentSearch: (term) => _historyStorage.remove(term),
    );
    if (result == null || !mounted) return;

    if (_searchController.text != result.filter.query) {
      _searchController.text = result.filter.query;
    }
    if (result.didSelectHistoryQuery &&
        result.filter.normalizedQuery.isNotEmpty) {
      unawaited(_historyStorage.add(result.filter.normalizedQuery));
    }
    await feed.applyFilter(result.filter);
  }

  Future<void> _handleToggleFavorite(ProductListItem item) async {
    final auth = _tryRead<AuthProvider>(context);
    if (auth == null || !auth.isAuthenticated) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Vui lòng đăng nhập để lưu tin yêu thích.',
          type: AppSnackBarType.info,
        );
        context.push(
          Uri(
            path: AppRoutes.login,
            queryParameters: const <String, String>{'redirect': AppRoutes.home},
          ).toString(),
        );
      }
      return;
    }

    final wishlist = _tryRead<WishlistProvider>(context);
    if (wishlist == null) return;

    final outcome = await wishlist.toggleFavorite(
      item.id,
      fallbackItem: WishlistItem.fromProductListItem(item),
    );
    if (!mounted) return;

    if (!outcome.success && outcome.errorMessage != null) {
      showAppSnackBar(
        context,
        outcome.errorMessage!,
        type: AppSnackBarType.error,
      );
    }
  }

  void _openProduct(ProductListItem item) {
    if (widget.onOpenProduct != null) {
      widget.onOpenProduct!(item);
      return;
    }
    context.push(AppRoutes.productDetailPath(item.id));
  }

  void _openPost() {
    if (widget.onOpenPost != null) {
      widget.onOpenPost!();
      return;
    }
    context.go(AppRoutes.post);
  }

  void _openWishlist() {
    if (widget.onOpenWishlist != null) {
      widget.onOpenWishlist!();
      return;
    }
    context.push(AppRoutes.wishlist);
  }

  @override
  Widget build(BuildContext context) {
    final auth = _tryWatch<AuthProvider>(context);
    final feed = _tryWatch<ProductFeedProvider>(context);
    final wishlist = _tryWatch<WishlistProvider>(context);

    final textTheme = Theme.of(context).textTheme;
    final user = auth?.user;
    final isAuthenticated = auth?.isAuthenticated ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: feed == null
            ? _buildMissingFeedFallback(textTheme, isAuthenticated, user?.displayName)
            : RefreshIndicator(
                color: AppColors.primary,
                backgroundColor: AppColors.surface,
                onRefresh: feed.refresh,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: <Widget>[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: _HomeHeader(
                          displayName: isAuthenticated ? user?.displayName : null,
                          isAuthenticated: isAuthenticated,
                          onTapWishlist: _openWishlist,
                          onTapLogin: () => context.push(AppRoutes.login),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: _SearchAndFilterBar(
                          controller: _searchController,
                          hasActiveFilters: feed.filter.hasActiveFilters,
                          activeFilterCount: feed.filter.activeFilterCount,
                          onChanged: (value) {
                            setState(() {});
                            feed.updateQuery(value);
                          },
                          onSubmitted: (value) => _submitSearch(feed, value),
                          onClear: () {
                            _searchController.clear();
                            setState(() {});
                            unawaited(feed.submitQuery(''));
                          },
                          onOpenFilter: () => _openFilterSheet(feed),
                        ),
                      ),
                    ),
                    if (feed.categories.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: _CategoryStrip(
                            categories: feed.categories,
                            selectedCategoryId: feed.filter.categoryId,
                            onSelectCategory: (id) => feed.selectCategory(id),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: _SortStrip(
                          selectedSort: feed.filter.sort,
                          totalItems: feed.hasLoadedOnce ? feed.meta.totalItems : null,
                          hasActiveFilters: feed.filter.hasActiveFilters,
                          onSelectSort: (sort) => feed.selectSort(sort),
                          onClearFilters: () => feed.clearFilters(keepQuery: true),
                        ),
                      ),
                    ),
                    if (feed.errorMessage != null && feed.items.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: ErrorBanner(
                            message: feed.errorMessage!,
                            onRetry: () => feed.loadInitial(),
                          ),
                        ),
                      ),
                    ..._buildFeedContentSlivers(feed, wishlist),
                    if (feed.isLoadingMore)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (feed.loadMoreErrorMessage != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                          child: ErrorBanner(
                            message: feed.loadMoreErrorMessage!,
                            onRetry: () => feed.loadMore(),
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildMissingFeedFallback(
    TextTheme textTheme,
    bool isAuthenticated,
    String? displayName,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _HomeHeader(
          displayName: isAuthenticated ? displayName : null,
          isAuthenticated: isAuthenticated,
          onTapWishlist: _openWishlist,
          onTapLogin: () => context.push(AppRoutes.login),
        ),
        const SizedBox(height: 24),
        const EmptyStateView(
          icon: Icons.storefront_rounded,
          title: 'Chợ Đồ Cũ Sinh Viên',
          description: 'Khám phá đồ dùng học tập và đời sống từ bạn bè cùng trường.',
        ),
      ],
    );
  }

  List<Widget> _buildFeedContentSlivers(
    ProductFeedProvider feed,
    WishlistProvider? wishlist,
  ) {
    if ((feed.isLoading || _pendingInitialLoad) &&
        feed.items.isEmpty &&
        feed.errorMessage == null) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: ProductGridSkeleton(
              itemCount: 6,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
            ),
          ),
        ),
      ];
    }

    if (feed.errorMessage != null && feed.items.isEmpty) {
      return <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: ErrorBanner(
              message: feed.errorMessage!,
              onRetry: () => feed.loadInitial(),
            ),
          ),
        ),
      ];
    }

    if (feed.items.isEmpty) {
      final hasQuery = feed.filter.normalizedQuery.isNotEmpty;
      final hasFilter = feed.filter.hasActiveFilters;
      final title = hasQuery
          ? 'Không tìm thấy "${feed.filter.normalizedQuery}"'
          : hasFilter
          ? 'Không có món phù hợp với bộ lọc'
          : 'Chưa có món nào ở đây';
      final description = (hasQuery || hasFilter)
          ? 'Thử đổi từ khóa hoặc xóa bớt bộ lọc để xem thêm tin đăng nhé.'
          : 'Hãy là người đăng món đồ đầu tiên cho bạn bè cùng trường!';

      return <Widget>[
        SliverToBoxAdapter(
          child: EmptyStateView(
            icon: (hasQuery || hasFilter)
                ? Icons.search_off_rounded
                : Icons.inventory_2_outlined,
            title: title,
            description: description,
            actionLabel: (hasQuery || hasFilter) ? 'Xóa bộ lọc' : 'Đăng tin',
            onAction: () {
              if (hasQuery || hasFilter) {
                _searchController.clear();
                setState(() {});
                unawaited(feed.clearFilters(keepQuery: false));
              } else {
                _openPost();
              }
            },
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.crossAxisExtent;
            final cardWidth = ((width - 12) / 2).clamp(110.0, 400.0);
            final imageWidth = (cardWidth - 16).clamp(90.0, 384.0);
            final imageHeight = imageWidth * 5 / 4;
            final textScale = MediaQuery.textScalerOf(context)
                .scale(1.0)
                .clamp(1.0, 3.0);
            final mainAxisExtent = imageHeight + 46 + (78 * textScale);

            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent: mainAxisExtent,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = feed.items[index];
                  final isFav = wishlist?.isFavorite(item.id) ?? false;
                  return ProductCard(
                    title: item.title,
                    priceVnd: item.priceVnd,
                    condition: item.condition,
                    status: item.status,
                    area: item.area,
                    imageUrl: item.coverImageUrl,
                    isFavorite: isFav,
                    heroTag: 'product-image-${item.id}',
                    onTap: () => _openProduct(item),
                    onToggleFavorite: () => _handleToggleFavorite(item),
                  );
                },
                childCount: feed.items.length,
              ),
            );
          },
        ),
      ),
    ];
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.displayName,
    required this.isAuthenticated,
    required this.onTapWishlist,
    required this.onTapLogin,
  });

  final String? displayName;
  final bool isAuthenticated;
  final VoidCallback onTapWishlist;
  final VoidCallback onTapLogin;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cleanName = displayName?.trim() ?? '';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (cleanName.isNotEmpty) ...<Widget>[
                Text(
                  'Xin chào, $cleanName!',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                'Hôm nay bạn tìm gì?',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.headlineSmall?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (isAuthenticated)
          IconButton(
            tooltip: 'Tin yêu thích',
            style: IconButton.styleFrom(
              backgroundColor: AppColors.surface,
              side: const BorderSide(color: AppColors.border),
              minimumSize: const Size(48, 48),
            ),
            onPressed: onTapWishlist,
            icon: const Icon(
              Icons.favorite_border_rounded,
              color: AppColors.textPrimary,
            ),
          )
        else
          TextButton(
            onPressed: onTapLogin,
            style: TextButton.styleFrom(
              backgroundColor: AppColors.primaryContainer,
              foregroundColor: AppColors.primary,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
            ),
            child: const Text(
              'Đăng nhập',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}

class _SearchAndFilterBar extends StatelessWidget {
  const _SearchAndFilterBar({
    required this.controller,
    required this.hasActiveFilters,
    required this.activeFilterCount,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onOpenFilter,
  });

  final TextEditingController controller;
  final bool hasActiveFilters;
  final int activeFilterCount;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onOpenFilter;

  @override
  Widget build(BuildContext context) {
    final hasText = controller.text.trim().isNotEmpty;

    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            maxLength: ProductFilter.maxQueryLength,
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    null,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              hintText: 'Tìm sách, laptop, xe đạp...',
              filled: true,
              fillColor: AppColors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: AppColors.textSecondary,
              ),
              suffixIcon: hasText
                  ? IconButton(
                      tooltip: 'Xóa từ khóa',
                      onPressed: onClear,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Semantics(
          button: true,
          label: hasActiveFilters
              ? 'Bộ lọc, đang áp dụng $activeFilterCount tiêu chí'
              : 'Mở bộ lọc tìm kiếm',
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              IconButton(
                tooltip: 'Bộ lọc',
                onPressed: onOpenFilter,
                style: IconButton.styleFrom(
                  backgroundColor: hasActiveFilters
                      ? AppColors.primaryContainer
                      : AppColors.surface,
                  foregroundColor: hasActiveFilters
                      ? AppColors.primary
                      : AppColors.textPrimary,
                  side: BorderSide(
                    color: hasActiveFilters
                        ? AppColors.primary
                        : AppColors.border,
                  ),
                  minimumSize: const Size(48, 48),
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.tune_rounded),
              ),
              if (hasActiveFilters)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.surface,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelectCategory,
  });

  final List<CategoryItem> categories;
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 3.0);
    final stripHeight = 58 + (30 * textScale);

    return SizedBox(
      height: stripHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final category = categories[index];
          final selected = selectedCategoryId == category.id;

          return Semantics(
            button: true,
            selected: selected,
            label: category.name,
            child: InkWell(
              onTap: () => onSelectCategory(category.id),
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 72,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: <Widget>[
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primary
                            : AppColors.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        category.icon,
                        size: 24,
                        color: selected
                            ? AppColors.surface
                            : AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        height: 1.2,
                        color: selected
                            ? AppColors.primary
                            : AppColors.textPrimary,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SortStrip extends StatelessWidget {
  const _SortStrip({
    required this.selectedSort,
    required this.totalItems,
    required this.hasActiveFilters,
    required this.onSelectSort,
    required this.onClearFilters,
  });

  final ProductSort selectedSort;
  final int? totalItems;
  final bool hasActiveFilters;
  final ValueChanged<ProductSort> onSelectSort;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ProductSort.values.map((sort) {
              final selected = selectedSort == sort;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(sort.label),
                  selected: selected,
                  selectedColor: AppColors.primaryContainer,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: selected ? AppColors.primary : AppColors.border,
                  ),
                  labelStyle: textTheme.labelMedium?.copyWith(
                    color: selected ? AppColors.primary : AppColors.textPrimary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => onSelectSort(sort),
                ),
              );
            }).toList(),
          ),
        ),
        if (totalItems != null || hasActiveFilters) ...<Widget>[
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              if (totalItems != null)
                Expanded(
                  child: Text(
                    '$totalItems tin đăng',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (hasActiveFilters)
                TextButton(
                  onPressed: onClearFilters,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Xóa lọc'),
                ),
            ],
          ),
        ],
      ],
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
