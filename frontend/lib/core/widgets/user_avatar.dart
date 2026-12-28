import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_colors.dart';

/// Ảnh đại diện hình tròn, tự động hiển thị chữ cái đầu trên nền màu ổn định theo tên.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.displayName,
    this.imageUrl,
    this.radius = 22,
    this.borderColor,
    this.borderWidth = 0,
    this.semanticLabel,
  });

  final String displayName;
  final String? imageUrl;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = AppConfig.resolveImageUrl(imageUrl);
    final initials = _extractInitials(displayName);
    final bgColor = _colorFromName(displayName);
    final diameter = radius * 2;

    Widget content;
    if (resolvedUrl != null) {
      content = Image.network(
        resolvedUrl,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _InitialsFallback(
          initials: initials,
          backgroundColor: bgColor,
          radius: radius,
        ),
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return _InitialsFallback(
            initials: initials,
            backgroundColor: AppColors.skeleton,
            textColor: AppColors.textSecondary,
            radius: radius,
          );
        },
      );
    } else {
      content = _InitialsFallback(
        initials: initials,
        backgroundColor: bgColor,
        radius: radius,
      );
    }

    final hasBorder = borderWidth > 0 && borderColor != null;
    final avatarChild = hasBorder
        ? Container(
            width: diameter,
            height: diameter,
            padding: EdgeInsets.all(borderWidth),
            decoration: BoxDecoration(
              color: borderColor,
              shape: BoxShape.circle,
            ),
            child: ClipOval(child: content),
          )
        : SizedBox(
            width: diameter,
            height: diameter,
            child: ClipOval(child: content),
          );

    return Semantics(
      image: true,
      label:
          semanticLabel ??
          'Ảnh đại diện của ${displayName.trim().isEmpty ? 'người dùng' : displayName}',
      child: avatarChild,
    );
  }

  static String _extractInitials(String name) {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return 'U';
    final parts = cleaned.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.characters.first.toUpperCase();
    }
    final first = parts.first.characters.first.toUpperCase();
    final last = parts.last.characters.first.toUpperCase();
    return '$first$last';
  }

  static Color _colorFromName(String name) {
    final cleaned = name.trim().toLowerCase();
    if (cleaned.isEmpty) return AppColors.primary;
    var hash = 0;
    for (final codeUnit in cleaned.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return AppColors.avatarPalette[hash % AppColors.avatarPalette.length];
  }
}

class _InitialsFallback extends StatelessWidget {
  const _InitialsFallback({
    required this.initials,
    required this.backgroundColor,
    required this.radius,
    this.textColor = AppColors.surface,
  });

  final String initials;
  final Color backgroundColor;
  final double radius;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor,
      child: Center(
        child: Text(
          initials,
          style: TextStyle(
            color: textColor,
            fontSize: (radius * 0.68).clamp(11.0, 28.0),
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }
}
