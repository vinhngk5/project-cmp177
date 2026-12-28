import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Hiển thị điểm đánh giá sao vàng và hỗ trợ chọn số sao khi truyền [onChanged].
class RatingStars extends StatelessWidget {
  const RatingStars({
    super.key,
    required this.rating,
    this.maxStars = 5,
    this.size = 18,
    this.reviewCount,
    this.showValue = false,
    this.onChanged,
  });

  final double rating;
  final int maxStars;
  final double size;
  final int? reviewCount;
  final bool showValue;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final clamped = rating.clamp(0.0, maxStars.toDouble());
    final interactive = onChanged != null;

    if (interactive) {
      return Semantics(
        label: 'Chọn đánh giá, hiện tại ${clamped.round()} trên $maxStars sao',
        child: Wrap(
          spacing: 0,
          children: List<Widget>.generate(maxStars, (index) {
            final starValue = index + 1;
            final isFilled = starValue <= clamped.round();
            return IconButton(
              onPressed: () => onChanged!(starValue),
              tooltip: '$starValue sao',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              icon: AnimatedScale(
                scale: isFilled ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: Icon(
                  isFilled ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: size,
                  color: isFilled ? AppColors.accent : AppColors.textSecondary,
                ),
              ),
            );
          }),
        ),
      );
    }

    final semanticParts = <String>[
      'Đánh giá ${clamped.toStringAsFixed(1)} trên $maxStars sao',
    ];
    if (reviewCount != null) {
      semanticParts.add('$reviewCount lượt đánh giá');
    }

    return Semantics(
      label: semanticParts.join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ...List<Widget>.generate(maxStars, (index) {
            final starNumber = index + 1;
            IconData iconData;
            Color color;

            if (clamped >= starNumber - 0.25) {
              iconData = Icons.star_rounded;
              color = AppColors.accent;
            } else if (clamped >= starNumber - 0.75) {
              iconData = Icons.star_half_rounded;
              color = AppColors.accent;
            } else {
              iconData = Icons.star_outline_rounded;
              color = AppColors.border;
            }

            return Icon(iconData, size: size, color: color);
          }),
          if (showValue) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              clamped.toStringAsFixed(1),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
          if (reviewCount != null) ...<Widget>[
            const SizedBox(width: 3),
            Text(
              '($reviewCount)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
