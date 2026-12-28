import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../products/models/product_models.dart';
import '../models/transaction_models.dart';
import '../services/transaction_repository.dart';
import 'create_review_screen.dart';

/// Màn hình danh sách giao dịch đã hoàn tất đang chờ người mua đánh giá.
class PendingReviewsScreen extends StatefulWidget {
  const PendingReviewsScreen({
    super.key,
    this.repository,
    this.onOpenReview,
  });

  final TransactionRepository? repository;
  final ValueChanged<PendingReviewItem>? onOpenReview;

  @override
  State<PendingReviewsScreen> createState() => _PendingReviewsScreenState();
}

class _PendingReviewsScreenState extends State<PendingReviewsScreen> {
  final ScrollController _scrollController = ScrollController();

  List<PendingReviewItem> _items = const <PendingReviewItem>[];
  PaginationMeta _meta = const PaginationMeta();
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorMessage;

  TransactionRepository get _repository =>
      widget.repository ?? context.read<TransactionRepository>();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_loadFirstPage());
      }
    });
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
    if (position.pixels >= position.maxScrollExtent - 200 &&
        _meta.hasMore &&
        !_isLoading &&
        !_isLoadingMore) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadFirstPage() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final page = await _repository.getPendingReviews(page: 1, pageSize: 20);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _meta = page.meta;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể tải danh sách chờ đánh giá.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_meta.hasMore) return;
    setState(() {
      _isLoadingMore = true;
    });
    try {
      final page = await _repository.getPendingReviews(
        page: _meta.page + 1,
        pageSize: 20,
      );
      if (!mounted) return;
      final existingIds = _items.map((e) => e.confirmationId).toSet();
      setState(() {
        _items = <PendingReviewItem>[
          ..._items,
          ...page.items.where((e) => !existingIds.contains(e.confirmationId)),
        ];
        _meta = page.meta;
      });
    } catch (_) {
      // Giữ danh sách hiện tại nếu tải thêm lỗi.
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _handleOpenItem(PendingReviewItem item) async {
    if (widget.onOpenReview != null) {
      widget.onOpenReview!(item);
      return;
    }
    final result = await context.push<bool>(
      AppRoutes.createReviewPath(item.confirmationId),
      extra: CreateReviewArgs(
        confirmationId: item.confirmationId,
        productTitle: item.productTitle,
        sellerName: item.seller.displayName,
        sellerId: item.seller.id,
      ),
    );
    if (result == true && mounted) {
      unawaited(_loadFirstPage());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chờ đánh giá'),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _loadFirstPage,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _items.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Row(
              children: <Widget>[
                ShimmerSkeleton(width: 48, height: 48, borderRadius: 999),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ShimmerSkeleton(width: double.infinity, height: 14),
                      SizedBox(height: 8),
                      ShimmerSkeleton(width: 140, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_errorMessage != null && _items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          ErrorBanner(message: _errorMessage!, onRetry: _loadFirstPage),
          const SizedBox(height: 24),
          EmptyStateView(
            icon: Icons.rate_review_outlined,
            title: 'Chưa thể tải danh sách',
            description: 'Vui lòng thử lại sau ít giây.',
            actionLabel: 'Thử lại',
            onAction: _loadFirstPage,
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: 48),
          EmptyStateView(
            icon: Icons.star_border_rounded,
            title: 'Bạn chưa có giao dịch nào chờ đánh giá',
            description:
                'Sau khi giao dịch được hai bên xác nhận hoàn tất, bạn có thể đánh giá người bán tại đây.',
            actionLabel: 'Về trang chủ',
            onAction: () => context.go(AppRoutes.home),
          ),
        ],
      );
    }

    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _items.length + (_isLoadingMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index >= _items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          );
        }
        final item = _items[index];
        return _PendingReviewCard(
          item: item,
          onTap: () => _handleOpenItem(item),
        );
      },
    );
  }
}

class _PendingReviewCard extends StatelessWidget {
  const _PendingReviewCard({
    required this.item,
    required this.onTap,
  });

  final PendingReviewItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  UserAvatar(displayName: item.seller.displayName, radius: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.productTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Người bán: ${item.seller.displayName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Hoàn tất ${timeAgo(item.completedAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: onTap,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.star_rounded, size: 18),
                  label: const Text('Đánh giá 5 sao'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
