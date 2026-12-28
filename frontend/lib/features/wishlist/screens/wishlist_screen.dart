import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../models/wishlist_models.dart';
import '../providers/wishlist_provider.dart';

/// Màn hình danh sách sản phẩm yêu thích của người dùng.
class WishlistScreen extends StatefulWidget {
  const WishlistScreen({
    super.key,
    this.onOpenProduct,
    this.onExplore,
    this.autoLoad = true,
  });

  final ValueChanged<WishlistItem>? onOpenProduct;
  final VoidCallback? onExplore;
  final bool autoLoad;

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  final ScrollController _scrollController = ScrollController();
  final Set<String> _removingIds = <String>{};
  bool _pendingInitialLoad = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    if (widget.autoLoad) {
      _pendingInitialLoad = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pendingInitialLoad = false;
        final wishlist = _tryRead<WishlistProvider>(context);
        if (wishlist != null && !wishlist.hasLoadedOnce && !wishlist.isLoading) {
          unawaited(wishlist.loadInitial());
        } else {
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 320) {
      final wishlist = _tryRead<WishlistProvider>(context);
      if (wishlist != null &&
          wishlist.hasMore &&
          !wishlist.isLoadingMore &&
          !wishlist.isLoading &&
          wishlist.loadMoreErrorMessage == null) {
        unawaited(wishlist.loadMore());
      }
    }
  }

  Future<void> _handleRemove(WishlistProvider wishlist, WishlistItem item) async {
    if (_removingIds.contains(item.productId)) return;
    setState(() => _removingIds.add(item.productId));

    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;

    if (!wishlist.isFavorite(item.productId)) {
      setState(() => _removingIds.remove(item.productId));
      return;
    }

    final outcome = await wishlist.removeFavorite(item.productId);
    if (!mounted) return;

    setState(() => _removingIds.remove(item.productId));

    if (!outcome.success) {
      showAppSnackBar(
        context,
        outcome.errorMessage ?? 'Không thể bỏ yêu thích lúc này.',
        type: AppSnackBarType.error,
      );
      return;
    }

    showAppSnackBar(
      context,
      'Đã bỏ "${item.title}" khỏi yêu thích.',
      type: AppSnackBarType.info,
      duration: const Duration(seconds: 4),
      actionLabel: 'Hoàn tác',
      onAction: () {
        unawaited(
          wishlist.restoreFavorite(item).then((restoreOutcome) {
            if (!mounted) return;
            if (!restoreOutcome.success && restoreOutcome.errorMessage != null) {
              showAppSnackBar(
                context,
                restoreOutcome.errorMessage!,
                type: AppSnackBarType.error,
              );
            }
          }),
        );
      },
    );
  }

  void _openProduct(WishlistItem item) {
    if (widget.onOpenProduct != null) {
      widget.onOpenProduct!(item);
      return;
    }
    context.push(AppRoutes.productDetailPath(item.productId));
  }

  void _handleExplore() {
    if (widget.onExplore != null) {
      widget.onExplore!();
      return;
    }
    context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final wishlist = _tryWatch<WishlistProvider>(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Tin yêu thích'),
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.home);
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: wishlist == null
          ? EmptyStateView(
              icon: Icons.favorite_border_rounded,
              title: 'Chạm ♡ ở món bạn thích để lưu lại ở đây',
              actionLabel: 'Khám phá ngay',
              onAction: _handleExplore,
            )
          : RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.surface,
              onRefresh: wishlist.refresh,
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: <Widget>[
                  if (wishlist.errorMessage != null && wishlist.items.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: ErrorBanner(
                          message: wishlist.errorMessage!,
                          onRetry: wishlist.refresh,
                        ),
                      ),
                    ),
                  ..._buildContent(wishlist),
                  if (wishlist.isLoadingMore)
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
                  if (wishlist.loadMoreErrorMessage != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        child: ErrorBanner(
                          message: wishlist.loadMoreErrorMessage!,
                          onRetry: wishlist.loadMore,
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
    );
  }

  List<Widget> _buildContent(WishlistProvider wishlist) {
    if ((wishlist.isLoading || _pendingInitialLoad) &&
        wishlist.items.isEmpty &&
        wishlist.errorMessage == null) {
      return const <Widget>[
        SliverPadding(
          padding: EdgeInsets.all(16),
          sliver: SliverToBoxAdapter(
            child: ProductGridSkeleton(
              itemCount: 6,
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
            ),
          ),
        ),
      ];
    }

    if (wishlist.errorMessage != null && wishlist.items.isEmpty) {
      return <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorBanner(
              message: wishlist.errorMessage!,
              onRetry: wishlist.refresh,
            ),
          ),
        ),
      ];
    }

    if (wishlist.items.isEmpty) {
      return <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: EmptyStateView(
              icon: Icons.favorite_border_rounded,
              title: 'Chưa có món yêu thích nào',
              description: 'Chạm ♡ ở món bạn thích để lưu lại ở đây',
              actionLabel: 'Khám phá ngay',
              onAction: _handleExplore,
            ),
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = ((constraints.crossAxisExtent - 12) / 2).clamp(
              110.0,
              400.0,
            );
            final imageWidth = (cardWidth - 16).clamp(90.0, 384.0);
            final imageHeight = imageWidth * 5 / 4;
            final textScale = MediaQuery.textScalerOf(context)
                .scale(1.0)
                .clamp(1.0, 3.0);
            final mainAxisExtent = imageHeight + 42 + (80 * textScale);

            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent: mainAxisExtent,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = wishlist.items[index];
                  final isRemoving = _removingIds.contains(item.productId);
                  return AnimatedScale(
                    scale: isRemoving ? 0.88 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: isRemoving ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 180),
                      child: _WishlistCard(
                        item: item,
                        onTap: () => _openProduct(item),
                        onRemove: () => _handleRemove(wishlist, item),
                      ),
                    ),
                  );
                },
                childCount: wishlist.items.length,
              ),
            );
          },
        ),
      ),
    ];
  }
}

class _WishlistCard extends StatelessWidget {
  const _WishlistCard({
    required this.item,
    required this.onTap,
    required this.onRemove,
  });

  final WishlistItem item;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final resolvedUrl = AppConfig.resolveImageUrl(item.coverImageUrl);
    final unavailable = !item.isAvailable;
    final savedText = item.savedAt != null
        ? 'Lưu ${timeAgo(item.savedAt!.toLocal())}'
        : '';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AspectRatio(
                aspectRatio: 4 / 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      Opacity(
                        opacity: unavailable ? 0.55 : 1.0,
                        child: resolvedUrl != null
                            ? Image.network(
                                resolvedUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const _WishlistImagePlaceholder(),
                              )
                            : const _WishlistImagePlaceholder(),
                      ),
                      if (unavailable)
                        Positioned.fill(
                          child: ColoredBox(
                            color: AppColors.textPrimary.withValues(
                              alpha: 0.42,
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surface.withValues(
                                      alpha: 0.94,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'Không còn khả dụng',
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Semantics(
                          button: true,
                          label: 'Bỏ khỏi yêu thích',
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: onRemove,
                              customBorder: const CircleBorder(),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: Center(
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: AppColors.surface.withValues(
                                        alpha: 0.92,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.favorite_rounded,
                                      size: 18,
                                      color: AppColors.danger,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: unavailable
                      ? AppColors.textSecondary
                      : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              if (item.isFree)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: unavailable ? AppColors.skeleton : AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Cho tặng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: unavailable
                          ? AppColors.textSecondary
                          : AppColors.onAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                )
              else
                Text(
                  formatVnd(item.priceVnd),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: unavailable
                        ? AppColors.textSecondary
                        : AppColors.primary,
                    decoration: unavailable ? TextDecoration.lineThrough : null,
                  ),
                ),
              if (savedText.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  savedText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WishlistImagePlaceholder extends StatelessWidget {
  const _WishlistImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.skeleton,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 34,
          color: AppColors.textSecondary,
        ),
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
