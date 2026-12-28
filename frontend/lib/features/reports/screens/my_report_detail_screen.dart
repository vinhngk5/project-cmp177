import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/status_badge.dart';
import '../models/report_models.dart';
import '../services/report_repository.dart';

/// Màn hình xem chi tiết trạng thái và ghi chú xử lý cho một báo cáo đã gửi.
class MyReportDetailScreen extends StatefulWidget {
  const MyReportDetailScreen({
    super.key,
    required this.reportId,
    this.repository,
    this.initialDetail,
  });

  final String reportId;
  final ReportRepository? repository;
  final MyReportDetail? initialDetail;

  @override
  State<MyReportDetailScreen> createState() => _MyReportDetailScreenState();
}

class _MyReportDetailScreenState extends State<MyReportDetailScreen> {
  MyReportDetail? _detail;
  bool _isLoading = false;
  bool _isNotFound = false;
  String? _errorMessage;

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
    _detail = widget.initialDetail;
    if (_detail == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDetail();
      });
    }
  }

  Future<void> _loadDetail() async {
    final repo = _repository;
    if (repo == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Không thể khởi tạo dữ liệu báo cáo.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _isNotFound = false;
      _errorMessage = null;
    });

    try {
      final result = await repo.getMyReportDetail(widget.reportId);
      if (!mounted) return;
      setState(() {
        _detail = result;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isNotFound = error.statusCode == 404;
        _errorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Không thể tải chi tiết báo cáo. Vui lòng thử lại.';
      });
    }
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.myReports);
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
          'Chi tiết báo cáo',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _loadDetail,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final detail = _detail;
    if (_isLoading && detail == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const <Widget>[
          ShimmerSkeleton(width: double.infinity, height: 120, borderRadius: 16),
          SizedBox(height: 12),
          ShimmerSkeleton(width: double.infinity, height: 110, borderRadius: 16),
          SizedBox(height: 12),
          ShimmerSkeleton(width: double.infinity, height: 110, borderRadius: 16),
        ],
      );
    }

    if (_isNotFound && detail == null) {
      return ListView(
        children: <Widget>[
          SizedBox(
            height: 440,
            child: EmptyStateView(
              icon: Icons.search_off_rounded,
              title: 'Không tìm thấy báo cáo',
              description:
                  _errorMessage ?? 'Báo cáo có thể đã bị gỡ hoặc bạn không có quyền xem.',
              actionLabel: 'Quay lại danh sách',
              onAction: _handleBack,
            ),
          ),
        ],
      );
    }

    if (_errorMessage != null && detail == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          ErrorBanner(message: _errorMessage!, onRetry: _loadDetail),
        ],
      );
    }

    if (detail == null) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;
    final createdText = formatReportDateTime(detail.createdAt);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    StatusBadge(status: detail.rawStatus),
                    Text(
                      '#${shortReportCode(detail.id)}',
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      detail.reason.icon,
                      size: 22,
                      color: detail.reason.severityColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Lý do báo cáo',
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            detail.reason.label,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (createdText.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.schedule_rounded,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Gửi lúc $createdText',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Nội dung bạn đã gửi',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  detail.description ?? 'Bạn không nhập mô tả bổ sung.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: detail.description != null
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Kết quả xử lý',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (detail.status.isPending)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.warningContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Icon(
                          Icons.schedule_rounded,
                          size: 20,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Báo cáo của bạn đang chờ quản trị viên xem xét và phản hồi.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.warning,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Text(
                    detail.resolutionNote ??
                        (detail.status == ReportStatus.resolved
                            ? 'Báo cáo đã được xử lý.'
                            : 'Báo cáo không đủ căn cứ vi phạm và đã được đóng.'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.5,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (detail.productId.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () =>
                context.push(AppRoutes.productDetailPath(detail.productId)),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Xem tin đăng'),
          ),
        ],
      ],
    );
  }
}
