import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_banner.dart';
import '../models/report_models.dart';
import '../services/report_repository.dart';

/// Bảng trượt chọn lý do và gửi báo cáo vi phạm cho một tin đăng.
class ReportProductSheet extends StatefulWidget {
  const ReportProductSheet({
    super.key,
    required this.productId,
    required this.productTitle,
    required this.priceVnd,
    this.coverImageUrl,
    this.repository,
    this.onViewMyReports,
  });

  final String productId;
  final String productTitle;
  final int priceVnd;
  final String? coverImageUrl;
  final ReportRepository? repository;
  final VoidCallback? onViewMyReports;

  /// Mở bảng báo cáo tin đăng dưới dạng modal bottom sheet.
  static Future<ReportCreated?> show(
    BuildContext context, {
    required String productId,
    required String productTitle,
    required int priceVnd,
    String? coverImageUrl,
    ReportRepository? repository,
    VoidCallback? onViewMyReports,
  }) {
    ReportRepository? resolvedRepo = repository;
    if (resolvedRepo == null) {
      try {
        resolvedRepo = Provider.of<ReportRepository>(context, listen: false);
      } on ProviderNotFoundException {
        resolvedRepo = null;
      }
    }

    return showModalBottomSheet<ReportCreated>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => ReportProductSheet(
        productId: productId,
        productTitle: productTitle,
        priceVnd: priceVnd,
        coverImageUrl: coverImageUrl,
        repository: resolvedRepo,
        onViewMyReports: onViewMyReports,
      ),
    );
  }

  @override
  State<ReportProductSheet> createState() => _ReportProductSheetState();
}

class _ReportProductSheetState extends State<ReportProductSheet> {
  final TextEditingController _descriptionController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  ReportReason? _selectedReason;
  String? _reasonError;
  String? _descriptionError;
  String? _warningMessage;
  String? _errorMessage;
  bool _isSubmitting = false;
  ReportCreated? _createdReport;

  ReportRepository? get _repository {
    if (widget.repository != null) return widget.repository;
    try {
      return Provider.of<ReportRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _selectReason(ReportReason reason) {
    setState(() {
      _selectedReason = reason;
      _reasonError = null;
      _warningMessage = null;
      _errorMessage = null;
      if (!reason.requiresDescription) {
        _descriptionError = null;
      }
    });
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;

    final reason = _selectedReason;
    if (reason == null) {
      setState(() {
        _reasonError = 'Vui lòng chọn một lý do báo cáo.';
        _warningMessage = null;
        _errorMessage = null;
      });
      _scrollToTop();
      return;
    }

    final descError = validateReportDescription(
      reason,
      _descriptionController.text,
    );
    if (descError != null) {
      setState(() {
        _descriptionError = descError;
        _warningMessage = null;
        _errorMessage = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      });
      return;
    }

    final repo = _repository;
    if (repo == null) {
      setState(() {
        _errorMessage = 'Chưa thể gửi báo cáo lúc này. Vui lòng thử lại sau.';
      });
      _scrollToTop();
      return;
    }

    setState(() {
      _isSubmitting = true;
      _reasonError = null;
      _descriptionError = null;
      _warningMessage = null;
      _errorMessage = null;
    });

    try {
      final created = await repo.createProductReport(
        productId: widget.productId,
        reason: reason,
        description: _descriptionController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _createdReport = created;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      final upperCode = error.code.toUpperCase();
      final isWarning =
          error.statusCode == 409 ||
          error.statusCode == 429 ||
          upperCode == 'REPORT_ALREADY_PENDING' ||
          upperCode == 'DUPLICATE_PENDING_REPORT' ||
          upperCode == 'REPORT_RATE_LIMITED';

      final message =
          (error.statusCode == 429 || upperCode == 'REPORT_RATE_LIMITED')
          ? _formatRateLimitedMessage(error)
          : error.toUserMessage();

      setState(() {
        _isSubmitting = false;
        if (isWarning) {
          _warningMessage = message;
        } else {
          _errorMessage = message;
        }
      });
      _scrollToTop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Không thể gửi báo cáo lúc này. Vui lòng thử lại.';
      });
      _scrollToTop();
    }
  }

  String _formatRateLimitedMessage(ApiException error) {
    final seconds = error.retryAfterSeconds;
    if (seconds != null && seconds >= 3600) {
      final hours = seconds ~/ 3600;
      final remainingMinutes = (seconds % 3600) ~/ 60;
      final durationText = remainingMinutes > 0
          ? '$hours giờ $remainingMinutes phút'
          : '$hours giờ';
      return 'Bạn đã gửi quá số lượt báo cáo cho phép. Vui lòng thử lại sau $durationText.';
    }
    final wait = error.formatRetryAfter();
    if (wait != null) {
      return 'Bạn đã gửi quá số lượt báo cáo cho phép. Vui lòng thử lại sau $wait.';
    }
    return error.toUserMessage();
  }

  void _openMyReports() {
    final created = _createdReport;
    Navigator.of(context).pop(created);
    if (widget.onViewMyReports != null) {
      widget.onViewMyReports!();
      return;
    }
    context.push(AppRoutes.myReports);
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final availableHeight = (screenHeight - viewInsets.bottom) * 0.92;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: availableHeight > 120 ? availableHeight : 120,
        ),
        child: Material(
          color: AppColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: _createdReport != null
              ? _buildSuccessView(context, _createdReport!)
              : _buildFormView(context),
        ),
      ),
    );
  }

  Widget _buildSuccessView(BuildContext context, ReportCreated created) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _SheetHandle(),
            const SizedBox(height: 16),
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppColors.successContainer,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: AppColors.success,
                size: 40,
                semanticLabel: 'Gửi báo cáo thành công',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Đã gửi báo cáo thành công',
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Cảm ơn bạn đã góp phần giữ cộng đồng an toàn. Đội ngũ quản trị sẽ xem xét báo cáo #${shortReportCode(created.id)} sớm nhất có thể.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(created),
              child: const Text('Đóng'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _openMyReports,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Xem báo cáo của tôi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormView(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selected = _selectedReason;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
          child: Column(
            children: <Widget>[
              _SheetHandle(),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.flag_outlined,
                    color: AppColors.danger,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Báo cáo tin đăng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Flexible(
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _ProductSummaryBanner(
                  title: widget.productTitle,
                  priceVnd: widget.priceVnd,
                  coverImageUrl: widget.coverImageUrl,
                ),
                if (_warningMessage != null) ...<Widget>[
                  const SizedBox(height: 12),
                  _WarningBanner(message: _warningMessage!),
                ],
                if (_errorMessage != null) ...<Widget>[
                  const SizedBox(height: 12),
                  ErrorBanner(message: _errorMessage!),
                ],
                const SizedBox(height: 16),
                Text(
                  'Chọn lý do báo cáo',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_reasonError != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _reasonError!,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                ...ReportReason.values.map(
                  (reason) => _ReasonRadioTile(
                    reason: reason,
                    selected: selected == reason,
                    enabled: !_isSubmitting,
                    onTap: () => _selectReason(reason),
                  ),
                ),
                if (selected != null) ...<Widget>[
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _descriptionController,
                    enabled: !_isSubmitting,
                    label: selected.requiresDescription
                        ? 'Mô tả chi tiết (bắt buộc *)'
                        : 'Mô tả bổ sung (không bắt buộc)',
                    hintText: selected.requiresDescription
                        ? 'Mô tả rõ vấn đề bạn phát hiện (tối thiểu 10 ký tự)...'
                        : 'Thêm thông tin giúp quản trị viên xác minh nhanh hơn...',
                    errorText: _descriptionError,
                    minLines: 3,
                    maxLines: 5,
                    maxLength: 500,
                    showCounter: true,
                    onChanged: (_) {
                      if (_descriptionError != null) {
                        setState(() => _descriptionError = null);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: FilledButton(
                onPressed: _isSubmitting ? null : _handleSubmit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: AppColors.surface,
                  disabledBackgroundColor: AppColors.danger.withValues(
                    alpha: 0.45,
                  ),
                  disabledForegroundColor: AppColors.surface,
                  minimumSize: const Size.fromHeight(52),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.surface,
                        ),
                      )
                    : const Text('Gửi báo cáo'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SheetHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: AppColors.border,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

class _ProductSummaryBanner extends StatelessWidget {
  const _ProductSummaryBanner({
    required this.title,
    required this.priceVnd,
    this.coverImageUrl,
  });

  final String title;
  final int priceVnd;
  final String? coverImageUrl;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final resolvedUrl = AppConfig.resolveImageUrl(coverImageUrl);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: resolvedUrl != null
                  ? Image.network(
                      resolvedUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const _ProductThumbFallback(),
                    )
                  : const _ProductThumbFallback(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title.trim().isEmpty ? 'Tin đăng' : title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatVnd(priceVnd),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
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

class _ProductThumbFallback extends StatelessWidget {
  const _ProductThumbFallback();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.skeleton,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 22,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      label: 'Cảnh báo: $message',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.warningContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.warning.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.warning,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReasonRadioTile extends StatelessWidget {
  const _ReasonRadioTile({
    required this.reason,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final ReportReason reason;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final activeColor = reason.severity == ReportSeverity.high
        ? AppColors.danger
        : AppColors.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: reason.label,
        child: Material(
          color: selected
              ? (reason.severity == ReportSeverity.high
                    ? AppColors.dangerContainer
                    : AppColors.primaryContainer)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? activeColor : AppColors.border,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    reason.icon,
                    size: 20,
                    color: selected ? activeColor : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      reason.label,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    size: 22,
                    color: selected ? activeColor : AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
