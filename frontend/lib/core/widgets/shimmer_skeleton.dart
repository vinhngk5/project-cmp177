import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Khối khung xương có hiệu ứng chuyển sáng nhẹ khi đang tải dữ liệu.
class ShimmerSkeleton extends StatefulWidget {
  const ShimmerSkeleton({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = 8,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  State<ShimmerSkeleton> createState() => _ShimmerSkeletonState();
}

class _ShimmerSkeletonState extends State<ShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final stop = _controller.value * 2 - 0.5;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: <double>[
                  (stop - 0.35).clamp(0.0, 1.0),
                  stop.clamp(0.0, 1.0),
                  (stop + 0.35).clamp(0.0, 1.0),
                ],
                colors: const <Color>[
                  AppColors.skeleton,
                  AppColors.background,
                  AppColors.skeleton,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Khung xương mô phỏng một thẻ sản phẩm.
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Đang tải tin đăng',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: const <Widget>[
              AspectRatio(
                aspectRatio: 4 / 5,
                child: ShimmerSkeleton(
                  width: double.infinity,
                  height: double.infinity,
                  borderRadius: 12,
                ),
              ),
              SizedBox(height: 10),
              ShimmerSkeleton(width: double.infinity, height: 14),
              SizedBox(height: 6),
              ShimmerSkeleton(width: 104, height: 14),
              SizedBox(height: 10),
              ShimmerSkeleton(width: 88, height: 18),
              SizedBox(height: 10),
              Row(
                children: <Widget>[
                  ShimmerSkeleton(width: 60, height: 22, borderRadius: 999),
                  SizedBox(width: 8),
                  Expanded(child: ShimmerSkeleton(height: 12)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lưới khung xương sản phẩm 2 cột.
class ProductGridSkeleton extends StatelessWidget {
  const ProductGridSkeleton({
    super.key,
    this.itemCount = 6,
    this.crossAxisSpacing = 12,
    this.mainAxisSpacing = 12,
    this.padding = EdgeInsets.zero,
    this.shrinkWrap = false,
    this.physics,
  });

  final int itemCount;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalHorizontalPadding = padding
            .resolve(Directionality.of(context))
            .horizontal;
        final gridWidth = constraints.maxWidth.isFinite
            ? (constraints.maxWidth - totalHorizontalPadding)
            : 360.0;
        final cardWidth = ((gridWidth - crossAxisSpacing) / 2).clamp(
          100.0,
          400.0,
        );
        final imageHeight = cardWidth * 5 / 4;
        final estimatedHeight = imageHeight + 132;

        return GridView.builder(
          padding: padding,
          shrinkWrap: shrinkWrap,
          physics: physics,
          itemCount: itemCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: mainAxisSpacing,
            mainAxisExtent: estimatedHeight,
          ),
          itemBuilder: (context, index) => const ProductCardSkeleton(),
        );
      },
    );
  }
}
