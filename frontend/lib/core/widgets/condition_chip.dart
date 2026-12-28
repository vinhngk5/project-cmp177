import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Trả về nhãn tiếng Việt tương ứng với mã tình trạng sản phẩm.
String labelForCondition(String condition) {
  switch (condition.trim().toUpperCase()) {
    case 'NEW':
      return 'Mới';
    case 'LIKE_NEW':
      return 'Như mới';
    case 'GOOD':
      return 'Tốt';
    case 'FAIR':
      return 'Khá';
    case 'POOR':
      return 'Cũ / có lỗi';
    default:
      return condition.trim().isEmpty ? 'Chưa rõ' : condition;
  }
}

/// Nhãn hiển thị tình trạng sản phẩm kết hợp màu sắc, biểu tượng và chữ.
class ConditionChip extends StatelessWidget {
  const ConditionChip({
    super.key,
    required this.condition,
    this.compact = false,
  });

  final String condition;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = _styleForCondition(condition);
    final label = labelForCondition(condition);

    return Semantics(
      label: 'Tình trạng: $label',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: style.background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              style.icon,
              size: compact ? 12 : 14,
              color: style.foreground,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: style.foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _ConditionStyle _styleForCondition(String value) {
    switch (value.trim().toUpperCase()) {
      case 'NEW':
        return const _ConditionStyle(
          background: AppColors.successContainer,
          foreground: AppColors.success,
          icon: Icons.auto_awesome_rounded,
        );
      case 'LIKE_NEW':
        return const _ConditionStyle(
          background: AppColors.primaryContainer,
          foreground: AppColors.primary,
          icon: Icons.verified_rounded,
        );
      case 'GOOD':
        return const _ConditionStyle(
          background: AppColors.infoContainer,
          foreground: AppColors.info,
          icon: Icons.thumb_up_alt_rounded,
        );
      case 'FAIR':
        return const _ConditionStyle(
          background: AppColors.warningContainer,
          foreground: AppColors.warning,
          icon: Icons.info_outline_rounded,
        );
      case 'POOR':
        return const _ConditionStyle(
          background: AppColors.soldContainer,
          foreground: AppColors.sold,
          icon: Icons.handyman_rounded,
        );
      default:
        return const _ConditionStyle(
          background: AppColors.skeleton,
          foreground: AppColors.textSecondary,
          icon: Icons.label_outline_rounded,
        );
    }
  }
}

class _ConditionStyle {
  const _ConditionStyle({
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
}
