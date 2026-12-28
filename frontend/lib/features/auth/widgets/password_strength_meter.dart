import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../utils/auth_validators.dart';

/// Thanh đo độ mạnh mật khẩu 3 nấc kèm dòng kiểm tra điều kiện cơ bản.
class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({
    super.key,
    required this.password,
  });

  final String password;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final strength = evaluatePasswordStrength(password);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: List<Widget>.generate(3, (index) {
            final isActive = strength.level > index;
            return Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(right: index < 2 ? 6 : 0),
                decoration: BoxDecoration(
                  color: isActive ? strength.color : AppColors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Độ mạnh: ${strength.label}',
                style: textTheme.labelSmall?.copyWith(
                  color: strength.level == 0
                      ? AppColors.textSecondary
                      : strength.color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            Icon(
              strength.meetsRequirement
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: strength.meetsRequirement
                  ? AppColors.success
                  : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '≥ 8 ký tự, có chữ và số',
                style: textTheme.bodySmall?.copyWith(
                  color: strength.meetsRequirement
                      ? AppColors.success
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
