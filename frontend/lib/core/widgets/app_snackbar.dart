import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Phân loại thông báo nhanh hiển thị dưới dạng thanh nổi.
enum AppSnackBarType { info, success, warning, error }

/// Hiển thị thông báo nhanh nổi bo góc 14 kèm biểu tượng phù hợp.
void showAppSnackBar(
  BuildContext context,
  String message, {
  AppSnackBarType type = AppSnackBarType.info,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  final style = _styleForType(type);

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: duration,
        backgroundColor: style.background,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: style.borderColor, width: 1),
        ),
        content: Row(
          children: <Widget>[
            Icon(
              style.icon,
              color: style.foreground,
              size: 20,
              semanticLabel: style.semanticLabel,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: style.foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        action: actionLabel != null && onAction != null
            ? SnackBarAction(
                label: actionLabel,
                textColor: style.foreground,
                onPressed: onAction,
              )
            : null,
      ),
    );
}

_SnackBarStyle _styleForType(AppSnackBarType type) {
  switch (type) {
    case AppSnackBarType.info:
      return const _SnackBarStyle(
        background: AppColors.textPrimary,
        foreground: AppColors.surface,
        borderColor: AppColors.textPrimary,
        icon: Icons.info_outline_rounded,
        semanticLabel: 'Thông tin',
      );
    case AppSnackBarType.success:
      return const _SnackBarStyle(
        background: AppColors.successContainer,
        foreground: AppColors.success,
        borderColor: AppColors.success,
        icon: Icons.check_circle_outline_rounded,
        semanticLabel: 'Thành công',
      );
    case AppSnackBarType.warning:
      return const _SnackBarStyle(
        background: AppColors.warningContainer,
        foreground: AppColors.warning,
        borderColor: AppColors.warning,
        icon: Icons.warning_amber_rounded,
        semanticLabel: 'Cảnh báo',
      );
    case AppSnackBarType.error:
      return const _SnackBarStyle(
        background: AppColors.dangerContainer,
        foreground: AppColors.danger,
        borderColor: AppColors.danger,
        icon: Icons.error_outline_rounded,
        semanticLabel: 'Lỗi',
      );
  }
}

class _SnackBarStyle {
  const _SnackBarStyle({
    required this.background,
    required this.foreground,
    required this.borderColor,
    required this.icon,
    required this.semanticLabel,
  });

  final Color background;
  final Color foreground;
  final Color borderColor;
  final IconData icon;
  final String semanticLabel;
}
