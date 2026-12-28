import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/condition_chip.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../reports/models/report_models.dart';
import '../models/admin_models.dart';
import '../services/admin_repository.dart';

/// Màn hình chi tiết báo cáo để quản trị viên xem bằng chứng và ra quyết định xử lý.
class AdminReportDetailScreen extends StatefulWidget {
  const AdminReportDetailScreen({
    super.key,
    required this.reportId,
    this.repository,
    this.initialDetail,
  });

  final String reportId;
  final AdminRepository? repository;
  final AdminReportDetail? initialDetail;

  @override
  State<AdminReportDetailScreen> createState() =>
      _AdminReportDetailScreenState();
}

class _AdminReportDetailScreenState extends State<AdminReportDetailScreen> {
  final TextEditingController _noteController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  AdminReportDetail? _detail;
  bool _isLoading = false;
  bool _isNotFound = false;
  bool _isSubmitting = false;
  bool _isRestoring = false;
  bool _hasMutated = false;
  String? _errorMessage;
  String? _actionErrorMessage;
  String? _noteError;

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
    _detail = widget.initialDetail;
    if (_detail == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDetail();
      });
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadDetail({bool preserveActionError = false}) async {
    final repo = _repository;
    if (repo == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Không thể khởi tạo dữ liệu quản trị.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _isNotFound = false;
      _errorMessage = null;
      if (!preserveActionError) {
        _actionErrorMessage = null;
      }
    });

    try {
      final result = await repo.getReportDetail(widget.reportId);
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

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _handleResolve(AdminResolveAction action) async {
    final detail = _detail;
    if (detail == null || !detail.isPending || _isSubmitting || _isRestoring) {
      return;
    }

    final noteValidation = validateAdminNote(_noteController.text);
    if (noteValidation != null) {
      setState(() {
        _noteError = noteValidation;
        _actionErrorMessage = null;
      });
      _scrollToBottom();
      return;
    }

    final note = _noteController.text.trim();
    final confirmColor = switch (action) {
      AdminResolveAction.rejectReport => AppColors.textSecondary,
      AdminResolveAction.removeProduct => AppColors.warning,
      AdminResolveAction.removeProductAndBanOwner => AppColors.danger,
    };

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(action.dialogTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(action.dialogHint),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Ghi chú xử lý',
                      style: Theme.of(dialogContext).textTheme.labelSmall
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note,
                      style: Theme.of(dialogContext).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: AppColors.surface,
              minimumSize: const Size(112, 44),
            ),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final repo = _repository;
    if (repo == null) return;

    setState(() {
      _isSubmitting = true;
      _noteError = null;
      _actionErrorMessage = null;
    });

    try {
      final result = await repo.resolveReport(
        reportId: detail.id,
        action: action,
        note: note,
      );
      if (!mounted) return;
      final nextProductStatus = result.productStatus.trim().isNotEmpty
          ? result.productStatus
          : detail.target.status;
      setState(() {
        _isSubmitting = false;
        _hasMutated = true;
        _detail = detail.copyWith(
          rawStatus: result.rawReportStatus,
          status: result.reportStatus,
          target: detail.target.copyWith(status: nextProductStatus),
        );
      });
      showAppSnackBar(
        context,
        'Đã xử lý báo cáo: ${action.label}.',
        type: AppSnackBarType.success,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      final isAlreadyResolved =
          error.code.toUpperCase() == 'REPORT_ALREADY_RESOLVED';
      setState(() {
        _isSubmitting = false;
        _actionErrorMessage = error.toUserMessage();
        if (isAlreadyResolved) {
          _hasMutated = true;
        }
      });
      if (isAlreadyResolved) {
        await _loadDetail(preserveActionError: true);
      }
      _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _actionErrorMessage =
            'Không thể hoàn tất xử lý báo cáo. Vui lòng thử lại.';
      });
      _scrollToBottom();
    }
  }

  Future<void> _handleRestoreProduct() async {
    final detail = _detail;
    if (detail == null || !detail.target.isBlocked || _isRestoring || _isSubmitting) {
      return;
    }

    final restoreNote = await showDialog<String>(
      context: context,
      builder: (_) => const _RestoreProductDialog(),
    );

    if (restoreNote == null || !mounted) return;

    final repo = _repository;
    if (repo == null) return;

    setState(() {
      _isRestoring = true;
      _actionErrorMessage = null;
    });

    try {
      final result = await repo.restoreProduct(
        productId: detail.target.id,
        note: restoreNote.isEmpty ? null : restoreNote,
      );
      if (!mounted) return;
      setState(() {
        _isRestoring = false;
        _hasMutated = true;
        _detail = detail.copyWith(
          target: detail.target.copyWith(status: result.status),
        );
      });
      showAppSnackBar(
        context,
        'Đã khôi phục tin đăng thành công.',
        type: AppSnackBarType.success,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      final upperCode = error.code.toUpperCase();
      final shouldSync =
          upperCode == 'ADMIN_ACTION_INVALID' || error.statusCode == 409;
      setState(() {
        _isRestoring = false;
        _actionErrorMessage = error.toUserMessage();
        if (shouldSync) {
          _hasMutated = true;
        }
      });
      if (shouldSync) {
        await _loadDetail(preserveActionError: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRestoring = false;
        _actionErrorMessage = 'Không thể khôi phục tin đăng lúc này.';
      });
    }
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop(_hasMutated);
    } else {
      context.go(AppRoutes.admin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final detail = _detail;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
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
          title: Text(
            'Chi tiết báo cáo',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.surface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: RefreshIndicator(
          color: AppColors.adminCharcoal,
          onRefresh: _loadDetail,
          child: _buildBody(context, detail),
        ),
        bottomNavigationBar: detail == null
            ? null
            : _ResolveActionBar(
                enabled: detail.isPending && !_isSubmitting && !_isRestoring,
                isSubmitting: _isSubmitting,
                onReject: () => _handleResolve(AdminResolveAction.rejectReport),
                onRemove: () =>
                    _handleResolve(AdminResolveAction.removeProduct),
                onRemoveAndBan: () => _handleResolve(
                  AdminResolveAction.removeProductAndBanOwner,
                ),
              ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AdminReportDetail? detail) {
    if (_isLoading && detail == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const <Widget>[
          ShimmerSkeleton(width: double.infinity, height: 84, borderRadius: 16),
          SizedBox(height: 12),
          ShimmerSkeleton(
            width: double.infinity,
            height: 168,
            borderRadius: 16,
          ),
          SizedBox(height: 12),
          ShimmerSkeleton(
            width: double.infinity,
            height: 112,
            borderRadius: 16,
          ),
          SizedBox(height: 12),
          ShimmerSkeleton(
            width: double.infinity,
            height: 120,
            borderRadius: 16,
          ),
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
              description: _errorMessage ?? 'Báo cáo này không còn tồn tại.',
              actionLabel: 'Về hàng đợi',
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
    final severityColor = detail.reason.severityColor;

    return ListView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      children: <Widget>[
        // Thẻ lý do & trạng thái báo cáo kèm dải màu mức độ nghiêm trọng
        Card(
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(width: 6, color: severityColor),
                Expanded(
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
                              Text(
                                'Mã báo cáo #${shortReportCode(detail.id)}',
                                style: textTheme.labelMedium?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              StatusBadge(status: detail.rawStatus),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Icon(
                              detail.reason.icon,
                              size: 22,
                              color: severityColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                detail.reason.label,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Bản lưu bằng chứng sản phẩm
        _EvidenceSnapshotCard(
          target: detail.target,
          snapshot: detail.snapshot,
          onOpenProduct:
              detail.target.type.trim().toUpperCase() == 'PRODUCT' &&
                  detail.target.id.trim().isNotEmpty
              ? () => context.push(AppRoutes.productDetailPath(detail.target.id))
              : null,
        ),
        const SizedBox(height: 12),

        // Người báo cáo & mô tả
        _ReporterCard(
          reporter: detail.reporter,
          description: detail.description,
        ),

        // Khôi phục tin đăng khi tin đang ở trạng thái BLOCKED
        if (detail.target.isBlocked) ...<Widget>[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.restore_rounded,
                        size: 20,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tin đăng đang bị gỡ',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Nếu tin này bị gỡ nhầm, bạn có thể khôi phục về trạng thái đang bán.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: (_isRestoring || _isSubmitting)
                        ? null
                        : _handleRestoreProduct,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: _isRestoring
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          )
                        : const Icon(Icons.restore_rounded, size: 18),
                    label: const Text('Khôi phục tin đăng'),
                  ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 12),

        // Ghi chú xử lý
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!detail.isPending) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Icon(
                          Icons.lock_outline_rounded,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Báo cáo này đã được xử lý nên các nút quyết định đã bị khóa.',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                AppTextField(
                  controller: _noteController,
                  enabled: detail.isPending && !_isSubmitting && !_isRestoring,
                  label: detail.isPending
                      ? 'Ghi chú xử lý (bắt buộc)'
                      : 'Ghi chú xử lý',
                  hintText: detail.isPending
                      ? 'Nhập lý do quyết định (tối thiểu 5 ký tự)...'
                      : 'Báo cáo đã hoàn tất xử lý.',
                  errorText: _noteError,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  showCounter: detail.isPending,
                  onChanged: (_) {
                    if (_noteError != null) {
                      setState(() => _noteError = null);
                    }
                  },
                ),
                if (_actionErrorMessage != null) ...<Widget>[
                  const SizedBox(height: 12),
                  ErrorBanner(message: _actionErrorMessage!),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EvidenceSnapshotCard extends StatelessWidget {
  const _EvidenceSnapshotCard({
    required this.target,
    required this.snapshot,
    this.onOpenProduct,
  });

  final AdminTargetSummary target;
  final AdminProductSnapshot snapshot;
  final VoidCallback? onOpenProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final resolvedUrl = AppConfig.resolveImageUrl(snapshot.coverImageUrl);
    final displayTitle = snapshot.title.isEmpty
        ? 'Không có tiêu đề trong bản lưu'
        : snapshot.title;

    return Card(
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
                  Text(
                    'Bằng chứng sản phẩm',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  StatusBadge(status: target.status, compact: true),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 76,
                    height: 76,
                    child: resolvedUrl != null
                        ? Image.network(
                            resolvedUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const _SnapshotImagePlaceholder(),
                          )
                        : const _SnapshotImagePlaceholder(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatVnd(snapshot.priceVnd),
                        style: textTheme.titleSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          if (snapshot.condition != null)
                            ConditionChip(
                              condition: snapshot.condition!,
                              compact: true,
                            ),
                          if (snapshot.area != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                snapshot.area!,
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (onOpenProduct != null) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onOpenProduct,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Xem tin đăng hiện tại'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SnapshotImagePlaceholder extends StatelessWidget {
  const _SnapshotImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.skeleton,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 26,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _ReporterCard extends StatelessWidget {
  const _ReporterCard({
    required this.reporter,
    this.description,
  });

  final AdminReporterSummary reporter;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final joinedText = formatReportDateTime(reporter.joinedAt);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Người báo cáo & mô tả',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                UserAvatar(displayName: reporter.displayName, radius: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        reporter.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (joinedText.isNotEmpty)
                        Text(
                          'Tham gia từ $joinedText',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                description ?? 'Người báo cáo không nhập mô tả bổ sung.',
                style: textTheme.bodyMedium?.copyWith(
                  color: description != null
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolveActionBar extends StatelessWidget {
  const _ResolveActionBar({
    required this.enabled,
    required this.isSubmitting,
    required this.onReject,
    required this.onRemove,
    required this.onRemoveAndBan,
  });

  final bool enabled;
  final bool isSubmitting;
  final VoidCallback onReject;
  final VoidCallback onRemove;
  final VoidCallback onRemoveAndBan;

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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final stackPair = constraints.maxWidth < 340 || textScale >= 1.35;

                final rejectButton = OutlinedButton(
                  onPressed: enabled ? onReject : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    disabledForegroundColor: AppColors.textSecondary.withValues(
                      alpha: 0.5,
                    ),
                    side: BorderSide(
                      color: enabled
                          ? AppColors.textSecondary
                          : AppColors.border,
                    ),
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text(
                    'Không vi phạm',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                  ),
                );

                final removeButton = FilledButton(
                  onPressed: enabled ? onRemove : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.warning,
                    foregroundColor: AppColors.surface,
                    disabledBackgroundColor: AppColors.skeleton,
                    disabledForegroundColor: AppColors.textSecondary,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text(
                    'Gỡ tin',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                  ),
                );

                final removeAndBanButton = FilledButton(
                  onPressed: enabled ? onRemoveAndBan : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: AppColors.surface,
                    disabledBackgroundColor: AppColors.skeleton,
                    disabledForegroundColor: AppColors.textSecondary,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.surface,
                          ),
                        )
                      : const Text(
                          'Gỡ tin & Khóa chủ tin',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                        ),
                );

                if (stackPair) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      rejectButton,
                      const SizedBox(height: 8),
                      removeButton,
                      const SizedBox(height: 8),
                      removeAndBanButton,
                    ],
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(child: rejectButton),
                        const SizedBox(width: 10),
                        Expanded(child: removeButton),
                      ],
                    ),
                    const SizedBox(height: 8),
                    removeAndBanButton,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RestoreProductDialog extends StatefulWidget {
  const _RestoreProductDialog();

  @override
  State<_RestoreProductDialog> createState() => _RestoreProductDialogState();
}

class _RestoreProductDialogState extends State<_RestoreProductDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Khôi phục tin đăng?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Tin đăng sẽ được mở lại ở trạng thái đang bán và hiển thị công khai trở lại.',
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _noteController,
              label: 'Ghi chú khôi phục (không bắt buộc)',
              hintText: 'Ví dụ: Đã kiểm tra lại, không vi phạm...',
              maxLines: 3,
              minLines: 2,
              maxLength: 1000,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_noteController.text.trim()),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.surface,
            minimumSize: const Size(112, 48),
          ),
          child: const Text('Khôi phục'),
        ),
      ],
    );
  }
}
