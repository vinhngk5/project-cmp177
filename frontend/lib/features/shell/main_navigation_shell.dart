import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import 'badge_provider.dart';

/// Khung điều hướng chính 4 tab ở đáy màn hình.
///
/// Thứ tự tab: Trang chủ · Đăng tin (nút nổi vàng) · Tin nhắn · Cá nhân.
class MainNavigationShell extends StatelessWidget {
  const MainNavigationShell({
    super.key,
    required this.currentIndex,
    required this.onSelectTab,
    required this.child,
    this.unreadChatCount,
  });

  final int currentIndex;
  final ValueChanged<int> onSelectTab;
  final Widget child;

  /// Cho phép truyền trực tiếp số tin chưa đọc (ưu tiên hơn [BadgeProvider]).
  final int? unreadChatCount;

  int _resolveUnreadCount(BuildContext context) {
    if (unreadChatCount != null) {
      return unreadChatCount! < 0 ? 0 : unreadChatCount!;
    }
    try {
      return context.watch<BadgeProvider>().unreadChatCount;
    } on ProviderNotFoundException {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = _resolveUnreadCount(context);
    final hasDarkHeader = currentIndex == 3;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            hasDarkHeader ? Brightness.light : Brightness.dark,
        statusBarBrightness:
            hasDarkHeader ? Brightness.dark : Brightness.light,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: child,
        bottomNavigationBar: _MarketBottomBar(
          currentIndex: currentIndex,
          unreadChatCount: unread,
          onSelectTab: onSelectTab,
        ),
      ),
    );
  }
}

class _MarketBottomBar extends StatelessWidget {
  const _MarketBottomBar({
    required this.currentIndex,
    required this.unreadChatCount,
    required this.onSelectTab,
  });

  final int currentIndex;
  final int unreadChatCount;
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: const Border(
            top: BorderSide(color: AppColors.border, width: 1),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppColors.textPrimary.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 70),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: _NavTabItem(
                    label: 'Trang chủ',
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    selected: currentIndex == 0,
                    onTap: () => onSelectTab(0),
                  ),
                ),
                Expanded(
                  child: _PostNavButton(
                    selected: currentIndex == 1,
                    onTap: () => onSelectTab(1),
                  ),
                ),
                Expanded(
                  child: _NavTabItem(
                    label: 'Tin nhắn',
                    icon: Icons.chat_bubble_outline_rounded,
                    selectedIcon: Icons.chat_bubble_rounded,
                    selected: currentIndex == 2,
                    badgeCount: unreadChatCount,
                    onTap: () => onSelectTab(2),
                  ),
                ),
                Expanded(
                  child: _NavTabItem(
                    label: 'Cá nhân',
                    icon: Icons.person_outline_rounded,
                    selectedIcon: Icons.person_rounded,
                    selected: currentIndex == 3,
                    onTap: () => onSelectTab(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final foreground = selected ? AppColors.primary : AppColors.textSecondary;
    final semanticLabel = badgeCount > 0
        ? '$label, $badgeCount tin chưa đọc'
        : label;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Icon(
                        selected ? selectedIcon : icon,
                        size: 22,
                        color: foreground,
                      ),
                      if (badgeCount > 0)
                        Positioned(
                          top: -6,
                          right: -10,
                          child: _UnreadBadge(count: badgeCount),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PostNavButton extends StatelessWidget {
  const _PostNavButton({
    required this.selected,
    required this.onTap,
  });

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Đăng tin',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    border: selected
                        ? Border.all(color: AppColors.onAccent, width: 1.5)
                        : null,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    size: 24,
                    color: AppColors.onAccent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Đăng tin',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    final clampedScaler = MediaQuery.textScalerOf(context).clamp(
      minScaleFactor: 1.0,
      maxScaleFactor: 1.25,
    );
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.danger,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.surface, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        textScaler: clampedScaler,
        style: const TextStyle(
          color: AppColors.surface,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );
  }
}
