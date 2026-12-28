import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Bao bọc giao diện ứng dụng trong khung điện thoại 430×900 khi mở trên màn hình rộng.
///
/// Khi bề rộng cửa sổ <= 520px, hiển thị toàn màn hình bình thường.
class MobileFrameWrapper extends StatelessWidget {
  const MobileFrameWrapper({
    super.key,
    required this.child,
    this.breakpoint = 520,
    this.frameWidth = 430,
    this.frameHeight = 900,
    this.frameBorderRadius = 28,
  });

  final Widget child;
  final double breakpoint;
  final double frameWidth;
  final double frameHeight;
  final double frameBorderRadius;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final windowSize = mediaQuery.size;

    if (windowSize.width <= breakpoint) {
      return child;
    }

    const verticalMargin = 24.0;
    const horizontalMargin = 24.0;
    const borderWidth = 1.5;
    final maxAllowedWidth = (windowSize.width - horizontalMargin * 2) > 0
        ? windowSize.width - horizontalMargin * 2
        : windowSize.width;
    final maxAllowedHeight = (windowSize.height - verticalMargin * 2) > 0
        ? windowSize.height - verticalMargin * 2
        : windowSize.height;

    final innerWidth = maxAllowedWidth < frameWidth
        ? maxAllowedWidth
        : frameWidth;
    final innerHeight = maxAllowedHeight < frameHeight
        ? maxAllowedHeight
        : frameHeight;

    final horizontalGap = ((windowSize.width - innerWidth) / 2).clamp(
      0.0,
      double.infinity,
    );
    final verticalGap = ((windowSize.height - innerHeight) / 2).clamp(
      0.0,
      double.infinity,
    );

    EdgeInsets subtractGap(EdgeInsets insets) {
      return EdgeInsets.fromLTRB(
        (insets.left - horizontalGap).clamp(0.0, double.infinity),
        (insets.top - verticalGap).clamp(0.0, double.infinity),
        (insets.right - horizontalGap).clamp(0.0, double.infinity),
        (insets.bottom - verticalGap).clamp(0.0, double.infinity),
      );
    }

    final innerMediaQuery = mediaQuery.copyWith(
      size: Size(innerWidth, innerHeight),
      padding: subtractGap(mediaQuery.padding),
      viewPadding: subtractGap(mediaQuery.viewPadding),
      viewInsets: subtractGap(mediaQuery.viewInsets),
    );

    return ColoredBox(
      color: AppColors.skeleton,
      child: Center(
        child: Container(
          width: innerWidth,
          height: innerHeight,
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(frameBorderRadius),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.10),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(frameBorderRadius),
            border: Border.all(
              color: AppColors.border,
              width: borderWidth,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(frameBorderRadius),
            child: MediaQuery(
              data: innerMediaQuery,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
