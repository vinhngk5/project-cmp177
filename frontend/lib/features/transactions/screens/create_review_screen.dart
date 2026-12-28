import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/user_avatar.dart';
import '../services/transaction_repository.dart';

/// Dữ liệu tóm tắt tùy chọn truyền qua route extra khi mở màn hình đánh giá.
class CreateReviewArgs {
  const CreateReviewArgs({
    required this.confirmationId,
    required this.productTitle,
    required this.sellerName,
    this.sellerId,
  });

  final String confirmationId;
  final String productTitle;
  final String sellerName;
  final String? sellerId;
}

const List<String> _quickReviewTags = <String>[
  'Đúng mô tả',
  'Giao dịch đúng giờ',
  'Thân thiện',
];

const Map<int, String> _ratingLabels = <int, String>{
  1: 'Chưa hài lòng',
  2: 'Cần cải thiện',
  3: 'Bình thường',
  4: 'Hài lòng',
  5: 'Tuyệt vời!',
};

/// Màn hình viết đánh giá người bán sau khi giao dịch được hai bên xác nhận hoàn tất.
class CreateReviewScreen extends StatefulWidget {
  const CreateReviewScreen({
    super.key,
    required this.confirmationId,
    this.args,
    this.repository,
    this.onSubmitted,
  });

  final String confirmationId;
  final CreateReviewArgs? args;
  final TransactionRepository? repository;
  final VoidCallback? onSubmitted;

  @override
  State<CreateReviewScreen> createState() => _CreateReviewScreenState();
}

class _CreateReviewScreenState extends State<CreateReviewScreen> {
  static const int _maxCommentLength = 500;

  final TextEditingController _commentController = TextEditingController();
  final Set<String> _selectedTags = <String>{};

  int _rating = 5;
  bool _isSubmitting = false;
  String? _errorMessage;

  TransactionRepository get _repository =>
      widget.repository ?? context.read<TransactionRepository>();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  void _toggleTag(String tag) {
    final currentText = _commentController.text.trim();
    if (_selectedTags.contains(tag)) {
      _selectedTags.remove(tag);
      final cleaned = currentText
          .split(',')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty && part != tag)
          .join(', ');
      _setCommentText(cleaned);
    } else {
      final nextText = currentText.isEmpty ? tag : '$currentText, $tag';
      if (nextText.length > _maxCommentLength) {
        showAppSnackBar(
          context,
          'Nhận xét đã đạt giới hạn 500 ký tự.',
          type: AppSnackBarType.warning,
        );
        return;
      }
      _selectedTags.add(tag);
      _setCommentText(nextText);
    }
    setState(() {});
  }

  void _setCommentText(String value) {
    _commentController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await _repository.createReview(
        confirmationId: widget.confirmationId,
        rating: _rating,
        comment: _commentController.text.trim(),
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Cảm ơn bạn đã gửi đánh giá!',
        type: AppSnackBarType.success,
      );
      if (widget.onSubmitted != null) {
        widget.onSubmitted!();
        return;
      }
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(AppRoutes.pendingReviews);
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể gửi đánh giá lúc này. Vui lòng thử lại.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final productTitle = widget.args?.productTitle.trim().isNotEmpty == true
        ? widget.args!.productTitle.trim()
        : 'Sản phẩm đã giao dịch';
    final sellerName = widget.args?.sellerName.trim().isNotEmpty == true
        ? widget.args!.sellerName.trim()
        : 'Người bán';
    final commentLength = _commentController.text.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Đánh giá người bán'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.successContainer,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.success.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.verified_rounded,
                      color: AppColors.success,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Giao dịch đã được hai bên xác nhận hoàn tất',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: <Widget>[
                      UserAvatar(displayName: sellerName, radius: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              productTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Người bán: $sellerName',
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
                ),
              ),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  child: Column(
                    children: <Widget>[
                      Text(
                        'Trải nghiệm giao dịch của bạn thế nào?',
                        textAlign: TextAlign.center,
                        style: textTheme.titleSmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 4,
                        children: List<Widget>.generate(5, (index) {
                          final starValue = index + 1;
                          final selected = starValue <= _rating;
                          return Semantics(
                            button: true,
                            label: 'Chọn $starValue sao',
                            selected: starValue == _rating,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _isSubmitting
                                  ? null
                                  : () => setState(() => _rating = starValue),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: AnimatedScale(
                                  scale: selected ? 1.08 : 1.0,
                                  duration: const Duration(milliseconds: 150),
                                  child: Icon(
                                    selected
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    size: 40,
                                    color: selected
                                        ? AppColors.accent
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _ratingLabels[_rating] ?? '',
                        style: textTheme.labelLarge?.copyWith(
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Gợi ý nhanh',
                style: textTheme.labelLarge?.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quickReviewTags.map((tag) {
                  final selected = _selectedTags.contains(tag);
                  return FilterChip(
                    label: Text(tag),
                    selected: selected,
                    onSelected: _isSubmitting ? null : (_) => _toggleTag(tag),
                    selectedColor: AppColors.primaryContainer,
                    checkmarkColor: AppColors.primary,
                    labelStyle: textTheme.bodySmall?.copyWith(
                      color: selected
                          ? AppColors.primary
                          : AppColors.textPrimary,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                    side: BorderSide(
                      color: selected ? AppColors.primary : AppColors.border,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Nhận xét chi tiết (không bắt buộc)',
                      style: textTheme.labelLarge?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$commentLength/$_maxCommentLength',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _commentController,
                enabled: !_isSubmitting,
                minLines: 4,
                maxLines: 6,
                maxLength: _maxCommentLength,
                onChanged: (value) {
                  _selectedTags.removeWhere((tag) => !value.contains(tag));
                  setState(() {});
                },
                decoration: const InputDecoration(
                  hintText:
                      'Chia sẻ ngắn gọn về chất lượng món đồ và sự đúng hẹn của người bán...',
                  counterText: '',
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 14),
                ErrorBanner(message: _errorMessage!),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _isSubmitting ? null : _handleSubmit,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.surface,
                        ),
                      )
                    : const Text('Gửi đánh giá'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
