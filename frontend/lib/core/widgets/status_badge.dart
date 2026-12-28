import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Trả về nhãn tiếng Việt cho mã trạng thái tin đăng, giao dịch hoặc báo cáo.
String labelForStatus(String status) {
  switch (status.trim().toUpperCase()) {
    case 'AVAILABLE':
      return 'Đang bán';
    case 'SOLD':
      return 'Đã bán';
    case 'HIDDEN':
      return 'Đã ẩn';
    case 'BLOCKED':
      return 'Bị gỡ';
    case 'PENDING':
      return 'Chờ xử lý';
    case 'COMPLETED':
      return 'Hoàn tất';
    case 'REJECTED':
      return 'Từ chối';
    case 'RESOLVED':
      return 'Đã xử lý';
    default:
      return status.trim().isEmpty ? 'Chưa rõ' : status;
  }
}

/// Nhãn trạng thái dùng chung kèm icon, màu nền và chữ để dễ nhận biết.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  final String status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = _styleForStatus(status);
    final label = labelForStatus(status);

    return Semantics(
      label: 'Trạng thái: $label',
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

  _StatusStyle _styleForStatus(String value) {
    switch (value.trim().toUpperCase()) {
      case 'AVAILABLE':
      case 'COMPLETED':
      case 'RESOLVED':
        return const _StatusStyle(
          background: AppColors.successContainer,
          foreground: AppColors.success,
          icon: Icons.check_circle_rounded,
        );
      case 'SOLD':
        return const _StatusStyle(
          background: AppColors.soldContainer,
          foreground: AppColors.sold,
          icon: Icons.sell_rounded,
        );
      case 'HIDDEN':
        return const _StatusStyle(
          background: AppColors.skeleton,
          foreground: AppColors.textSecondary,
          icon: Icons.visibility_off_rounded,
        );
      case 'BLOCKED':
        return const _StatusStyle(
          background: AppColors.dangerContainer,
          foreground: AppColors.danger,
          icon: Icons.block_rounded,
        );
      case 'PENDING':
        return const _StatusStyle(
          background: AppColors.warningContainer,
          foreground: AppColors.warning,
          icon: Icons.schedule_rounded,
        );
      case 'REJECTED':
        return const _StatusStyle(
          background: AppColors.skeleton,
          foreground: AppColors.textSecondary,
          icon: Icons.cancel_rounded,
        );
      default:
        return const _StatusStyle(
          background: AppColors.skeleton,
          foreground: AppColors.textSecondary,
          icon: Icons.info_outline_rounded,
        );
    }
  }
}

class _StatusStyle {
  const _StatusStyle({
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
}
