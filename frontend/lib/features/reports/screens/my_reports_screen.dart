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
import '../../../core/widgets/status_badge.dart';
import '../models/report_models.dart';
import '../services/report_repository.dart';

/// Màn hình danh sách các báo cáo vi phạm do người dùng hiện tại đã gửi.
class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({
    super.key,
    this.repository,
  });

  final ReportRepository? repository;

  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  final ScrollController _scrollController = ScrollController();

  List<MyReportItem> _items = const <MyReportItem>[];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNext = false;
  int _page = 1;
  String? _errorMessage;
  String? _loadMoreErrorMessage;
  int _loadSequence = 0;

  ReportRepository? get _repository {
    if (widget.repository != null) return widget.repository;
    try {
      return Provider.of<ReportRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadReports(reset: true);
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients ||
        _isLoading ||
        _isLoadingMore ||
        !_hasNext ||
        _loadMoreErrorMessage != null) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      _loadReports(reset: false);
    }
  }

  Future<void> _loadReports({required bool reset}) async {
    final repo = _repository;
    if (repo == null) {
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = 'Không thể khởi tạo dữ liệu báo cáo.';
      });
      return;
    }

    final seq = ++_loadSequence;
    final nextPage = reset ? 1 : _page + 1;

    setState(() {
      if (reset) {
        _isLoading = _items.isEmpty;
        _errorMessage = null;
        _loadMoreErrorMessage = null;
      } else {
        _isLoadingMore = true;
        _loadMoreErrorMessage = null;
      }
    });

    try {
      final result = await repo.getMyReports(page: nextPage, pageSize: 20);
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _items = reset ? result.items : <MyReportItem>[..._items, ...result.items];
        _page = result.meta.page;
        _hasNext = result.meta.hasMore;
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
        _loadMoreErrorMessage = null;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        if (reset) {
          _errorMessage = error.toUserMessage();
        } else {
          _loadMoreErrorMessage = error.toUserMessage();
        }
      });
    } catch (_) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        const msg = 'Không thể tải danh sách báo cáo. Vui lòng thử lại.';
        if (reset) {
          _errorMessage = msg;
        } else {
          _loadMoreErrorMessage = msg;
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
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: _handleBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text(
          'Báo cáo của tôi',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _loadReports(reset: true),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _items.isEmpty) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => const _ReportCardSkeleton(),
      );
    }

    if (_errorMessage != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          ErrorBanner(
            message: _errorMessage!,
            onRetry: () => _loadReports(reset: true),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          SizedBox(
            height: 460,
            child: EmptyStateView(
              icon: Icons.flag_outlined,
              title: 'Bạn chưa gửi báo cáo nào',
              description:
                  'Nếu gặp tin đăng có dấu hiệu lừa đảo hoặc vi phạm, hãy báo cáo để đội ngũ quản trị hỗ trợ kịp thời.',
              actionLabel: 'Về trang chủ',
              onAction: () => context.go(AppRoutes.home),
            ),
          ),
        ],
      );
    }

    final hasFooter = _isLoadingMore || _loadMoreErrorMessage != null;
    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount:
          _items.length +
          (_errorMessage != null ? 1 : 0) +
          (hasFooter ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (_errorMessage != null && index == 0) {
          return ErrorBanner(
            message: _errorMessage!,
            onRetry: () => _loadReports(reset: true),
          );
        }
        final itemIndex = _errorMessage != null ? index - 1 : index;
        if (itemIndex >= _items.length) {
          if (_loadMoreErrorMessage != null) {
            return ErrorBanner(
              message: _loadMoreErrorMessage!,
              onRetry: () => _loadReports(reset: false),
            );
          }
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          );
        }
        final item = _items[itemIndex];
        return _MyReportCard(
          item: item,
          onTap: () => context.push(AppRoutes.myReportDetailPath(item.id)),
        );
      },
    );
  }
}

class _MyReportCard extends StatelessWidget {
  const _MyReportCard({
    required this.item,
    required this.onTap,
  });

  final MyReportItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final createdLabel = item.createdAt != null
        ? timeAgo(item.createdAt!.toLocal())
        : '';
    final resolvedLabel = item.resolvedAt != null
        ? formatReportDateTime(item.resolvedAt)
        : '';
    final title = item.productTitleSnapshot.trim().isEmpty
        ? 'Tin đăng đã báo cáo'
        : item.productTitleSnapshot;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    StatusBadge(status: item.rawStatus, compact: true),
                    Text(
                      '#${shortReportCode(item.id)}',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    item.reason.icon,
                    size: 16,
                    color: item.reason.severityColor,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.reason.label,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (createdLabel.isNotEmpty || resolvedLabel.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: <Widget>[
                    if (createdLabel.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.schedule_rounded,
                            size: 13,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Gửi $createdLabel',
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (resolvedLabel.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.task_alt_rounded,
                            size: 13,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Xử lý $resolvedLabel',
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportCardSkeleton extends StatelessWidget {
  const _ReportCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                ShimmerSkeleton(width: 88, height: 22, borderRadius: 999),
                ShimmerSkeleton(width: 64, height: 14),
              ],
            ),
            SizedBox(height: 12),
            ShimmerSkeleton(width: double.infinity, height: 18),
            SizedBox(height: 8),
            ShimmerSkeleton(width: 180, height: 14),
            SizedBox(height: 10),
            ShimmerSkeleton(width: 120, height: 12),
          ],
        ),
      ),
    );
  }
}
