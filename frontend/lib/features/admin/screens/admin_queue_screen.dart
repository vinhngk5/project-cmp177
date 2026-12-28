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
import '../../reports/models/report_models.dart';
import '../models/admin_models.dart';
import '../services/admin_repository.dart';

/// Màn hình hàng đợi kiểm duyệt báo cáo vi phạm dành riêng cho quản trị viên.
class AdminQueueScreen extends StatefulWidget {
  const AdminQueueScreen({
    super.key,
    this.repository,
  });

  final AdminRepository? repository;

  @override
  State<AdminQueueScreen> createState() => _AdminQueueScreenState();
}

class _AdminQueueScreenState extends State<AdminQueueScreen> {
  final ScrollController _scrollController = ScrollController();

  // `PENDING` hoặc `null` (tất cả báo cáo)
  String? _activeStatusFilter = 'PENDING';
  List<AdminReportItem> _items = const <AdminReportItem>[];
  int _totalItems = 0;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNext = false;
  int _page = 1;
  String? _errorMessage;
  String? _loadMoreErrorMessage;
  int _loadSequence = 0;

  AdminRepository? get _repository {
    if (widget.repository != null) return widget.repository;
    try {
      return Provider.of<AdminRepository>(context, listen: false);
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
        _errorMessage = 'Không thể khởi tạo dữ liệu quản trị.';
      });
      return;
    }

    final seq = ++_loadSequence;
    final nextPage = reset ? 1 : _page + 1;
    final filterStatus = _activeStatusFilter;

    setState(() {
      if (reset) {
        _isLoading = true;
        _errorMessage = null;
        _loadMoreErrorMessage = null;
      } else {
        _isLoadingMore = true;
        _loadMoreErrorMessage = null;
      }
    });

    try {
      final result = await repo.getReports(
        status: filterStatus,
        page: nextPage,
        pageSize: 20,
      );
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _items = reset
            ? result.items
            : <AdminReportItem>[..._items, ...result.items];
        _totalItems = result.meta.totalItems > 0
            ? result.meta.totalItems
            : _items.length;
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
        const msg = 'Không thể tải hàng đợi báo cáo. Vui lòng thử lại.';
        if (reset) {
          _errorMessage = msg;
        } else {
          _loadMoreErrorMessage = msg;
        }
      });
    }
  }

  void _selectFilter(String? status) {
    if (_activeStatusFilter == status) return;
    setState(() {
      _activeStatusFilter = status;
      _items = const <AdminReportItem>[];
      _totalItems = 0;
      _page = 1;
      _hasNext = false;
      _errorMessage = null;
      _loadMoreErrorMessage = null;
    });
    _loadReports(reset: true);
  }

  Future<void> _openDetail(AdminReportItem item) async {
    final changed = await context.push<bool>(
      AppRoutes.adminReportDetailPath(item.id),
    );
    if (changed == true && mounted) {
      await _loadReports(reset: true);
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
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.adminCharcoal,
        foregroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: _handleBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            const Icon(
              Icons.admin_panel_settings_rounded,
              color: AppColors.accent,
              size: 22,
              semanticLabel: 'Khu vực quản trị',
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Kiểm duyệt báo cáo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(
                  color: AppColors.surface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: <Widget>[
          _AdminHeaderStrip(
            totalItems: (_isLoading && _items.isEmpty) ? null : _totalItems,
            isPendingFilter: _activeStatusFilter == 'PENDING',
          ),
          _FilterTabsBar(
            activeStatus: _activeStatusFilter,
            onSelected: _selectFilter,
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.adminCharcoal,
              onRefresh: () => _loadReports(reset: true),
              child: _buildList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_isLoading && _items.isEmpty) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: 5,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => const _AdminQueueSkeleton(),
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
      final isPending = _activeStatusFilter == 'PENDING';
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          SizedBox(
            height: 400,
            child: EmptyStateView(
              icon: isPending
                  ? Icons.verified_outlined
                  : Icons.inbox_outlined,
              title: isPending
                  ? 'Không có báo cáo chờ xử lý'
                  : 'Chưa có báo cáo nào',
              description: isPending
                  ? 'Tất cả báo cáo vi phạm hiện đã được xử lý xong.'
                  : 'Hệ thống chưa ghi nhận báo cáo nào từ người dùng.',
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
              child: CircularProgressIndicator(color: AppColors.adminCharcoal),
            ),
          );
        }
        final item = _items[itemIndex];
        return _AdminReportCard(
          item: item,
          onTap: () => _openDetail(item),
        );
      },
    );
  }
}

class _AdminHeaderStrip extends StatelessWidget {
  const _AdminHeaderStrip({
    required this.totalItems,
    required this.isPendingFilter,
  });

  final int? totalItems;
  final bool isPendingFilter;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      color: AppColors.adminCharcoal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Quản trị hệ thống',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.surface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (totalItems != null)
            Text(
              isPendingFilter
                  ? '$totalItems báo cáo chờ duyệt'
                  : 'Tổng cộng $totalItems báo cáo',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.surface.withValues(alpha: 0.85),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterTabsBar extends StatelessWidget {
  const _FilterTabsBar({
    required this.activeStatus,
    required this.onSelected,
  });

  final String? activeStatus;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      color: AppColors.background,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: _TabPillButton(
                label: 'Chờ xử lý',
                selected: activeStatus == 'PENDING',
                onTap: () => onSelected('PENDING'),
              ),
            ),
            Expanded(
              child: _TabPillButton(
                label: 'Tất cả',
                selected: activeStatus == null,
                onTap: () => onSelected(null),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabPillButton extends StatelessWidget {
  const _TabPillButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.adminCharcoal : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.surface : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminReportCard extends StatelessWidget {
  const _AdminReportCard({
    required this.item,
    required this.onTap,
  });

  final AdminReportItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final severityColor = item.reason.severityColor;
    final relativeTime = item.createdAt != null
        ? timeAgo(item.createdAt!.toLocal())
        : '';
    final exactTime = formatReportDateTime(item.createdAt);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                width: 5,
                color: severityColor,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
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
                            Text(
                              '#${shortReportCode(item.id)}',
                              style: textTheme.labelMedium?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            StatusBadge(status: item.rawStatus, compact: true),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(
                            item.reason.icon,
                            size: 18,
                            color: severityColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.reason.label,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.inventory_2_outlined,
                                size: 14,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  item.targetTypeLabel,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (relativeTime.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: 14,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    exactTime.isNotEmpty
                                        ? '$relativeTime · $exactTime'
                                        : relativeTime,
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
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminQueueSkeleton extends StatelessWidget {
  const _AdminQueueSkeleton();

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
                ShimmerSkeleton(width: 72, height: 16),
                ShimmerSkeleton(width: 84, height: 22, borderRadius: 999),
              ],
            ),
            SizedBox(height: 10),
            ShimmerSkeleton(width: 210, height: 18),
            SizedBox(height: 10),
            ShimmerSkeleton(width: 150, height: 13),
          ],
        ),
      ),
    );
  }
}
