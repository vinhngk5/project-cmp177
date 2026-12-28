import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../seller/screens/my_products_screen.dart';
import '../../seller/services/seller_repository.dart';
import '../providers/profile_provider.dart';

/// Màn hình Hồ sơ cá nhân của người dùng hiện tại kèm thống kê, lối vào nhanh và quản lý tin.
class MyProfileScreen extends StatefulWidget {
  const MyProfileScreen({
    super.key,
    this.profileProvider,
    this.sellerRepository,
  });

  final ProfileProvider? profileProvider;
  final SellerRepository? sellerRepository;

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  String _activeStatusTab = 'AVAILABLE';
  int _listRefreshCounter = 0;

  ProfileProvider? get _profileProvider =>
      widget.profileProvider ?? _tryRead<ProfileProvider>(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = _profileProvider;
      if (provider != null && provider.profile == null) {
        provider.loadMyProfile();
      } else {
        provider?.refreshStats();
      }
    });
  }

  Future<void> _handleRefresh() async {
    final provider = _profileProvider;
    if (provider != null) {
      await provider.loadMyProfile(force: true);
    }
    if (mounted) {
      setState(() => _listRefreshCounter++);
    }
  }

  Future<void> _confirmLogout(AuthProvider auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đăng xuất tài khoản?'),
        content: const Text(
          'Bạn sẽ cần đăng nhập lại để nhắn tin, đăng tin và quản lý hồ sơ.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.surface,
              minimumSize: const Size(104, 44),
            ),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final profileProvider =
        widget.profileProvider ?? _tryWatch<ProfileProvider>(context);
    final profile = profileProvider?.profile;
    final user = auth.user;

    final displayName = profile?.displayName.isNotEmpty == true
        ? profile!.displayName
        : (user?.displayName ?? 'Người dùng');
    final school = profile?.school?.trim();
    final area = profile?.defaultArea?.trim();
    final avatarUrl = profile?.avatarUrl;
    final reviewAvg = profileProvider?.reviewAverage ?? 0;
    final reviewCount = profileProvider?.reviewCount ?? 0;
    final availableCount = profileProvider?.availableCount ?? 0;
    final soldCount = profileProvider?.soldCount ?? 0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _handleRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: <Widget>[
            _ProfileGradientHeader(
              displayName: displayName,
              school: school,
              area: area,
              avatarUrl: avatarUrl,
              reviewAverage: reviewAvg,
              reviewCount: reviewCount,
              onEditProfile: () async {
                await context.push(AppRoutes.editProfile);
                if (mounted) {
                  await _profileProvider?.refreshStats();
                }
              },
              onOpenPublicProfile: () {
                final uid = profile?.id ?? user?.id;
                if (uid != null && uid.isNotEmpty) {
                  context.push(AppRoutes.userProfilePath(uid));
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (profileProvider?.errorMessage != null &&
                      profile == null) ...<Widget>[
                    ErrorBanner(
                      message: profileProvider!.errorMessage!,
                      onRetry: _handleRefresh,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _StatsRowCard(
                    availableCount: availableCount,
                    soldCount: soldCount,
                    reviewCount: reviewCount,
                    onTapAvailable: () {
                      context.push('${AppRoutes.myProducts}?tab=available');
                    },
                    onTapSold: () {
                      context.push('${AppRoutes.myProducts}?tab=sold');
                    },
                    onTapReviews: () {
                      final uid = profile?.id ?? user?.id;
                      if (uid != null && uid.isNotEmpty) {
                        context.push(
                          '${AppRoutes.userProfilePath(uid)}?tab=reviews',
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Column(
                      children: <Widget>[
                        _QuickLinkTile(
                          icon: Icons.favorite_border_rounded,
                          iconColor: AppColors.danger,
                          title: 'Yêu thích',
                          subtitle: 'Các món bạn đã lưu để xem lại sau',
                          onTap: () => context.push(AppRoutes.wishlist),
                        ),
                        const Divider(height: 1),
                        _QuickLinkTile(
                          icon: Icons.rate_review_outlined,
                          iconColor: AppColors.warning,
                          title: 'Chờ đánh giá',
                          subtitle: 'Đánh giá người bán sau giao dịch hoàn tất',
                          onTap: () => context.push(AppRoutes.pendingReviews),
                        ),
                        const Divider(height: 1),
                        _QuickLinkTile(
                          icon: Icons.flag_outlined,
                          iconColor: AppColors.info,
                          title: 'Báo cáo của tôi',
                          subtitle: 'Theo dõi trạng thái các báo cáo đã gửi',
                          onTap: () => context.push(AppRoutes.myReports),
                        ),
                        if (auth.isAdmin) ...<Widget>[
                          const Divider(height: 1),
                          _QuickLinkTile(
                            icon: Icons.admin_panel_settings_outlined,
                            iconColor: AppColors.adminCharcoal,
                            title: 'Quản trị',
                            subtitle: 'Hàng đợi báo cáo và quản lý hệ thống',
                            onTap: () => context.push(AppRoutes.admin),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Quản lý tin của tôi',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await context.push(AppRoutes.myProducts);
                          if (mounted) {
                            await _handleRefresh();
                          }
                        },
                        child: const Text('Xem tất cả'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _InlineStatusTabs(
                    activeStatus: _activeStatusTab,
                    onChanged: (status) {
                      setState(() => _activeStatusTab = status);
                    },
                  ),
                  const SizedBox(height: 12),
                  MyProductsStatusList(
                    key: ValueKey<String>(
                      'profile_tab_$_activeStatusTab',
                    ),
                    status: _activeStatusTab,
                    repository: widget.sellerRepository,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    refreshTrigger: _listRefreshCounter,
                    onDataChanged: () {
                      _profileProvider?.refreshStats();
                    },
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: auth.isBusy ? null : () => _confirmLogout(auth),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: AppColors.danger),
                      ),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Đăng xuất'),
                    ),
                  ),
                  const SizedBox(height: 28),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileGradientHeader extends StatelessWidget {
  const _ProfileGradientHeader({
    required this.displayName,
    required this.school,
    required this.area,
    required this.avatarUrl,
    required this.reviewAverage,
    required this.reviewCount,
    required this.onEditProfile,
    required this.onOpenPublicProfile,
  });

  final String displayName;
  final String? school;
  final String? area;
  final String? avatarUrl;
  final double reviewAverage;
  final int reviewCount;
  final VoidCallback onEditProfile;
  final VoidCallback onOpenPublicProfile;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final subParts = <String>[
      if (school != null && school!.isNotEmpty) school!,
      if (area != null && area!.isNotEmpty) area!,
    ];

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppColors.primary,
            Color(0xFF065E53),
          ],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  UserAvatar(
                    displayName: displayName,
                    imageUrl: avatarUrl,
                    radius: 36,
                    borderColor: AppColors.surface,
                    borderWidth: 3,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge?.copyWith(
                            color: AppColors.surface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subParts.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            subParts.join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.surface.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: onOpenPublicProfile,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  flex: 0,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: RatingStars(
                                      rating: reviewAverage,
                                      size: 16,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    reviewCount > 0
                                        ? '${reviewAverage.toStringAsFixed(1)} ($reviewCount)'
                                        : 'Chưa có đánh giá',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: AppColors.surface,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final stackButtons = constraints.maxWidth < 310 || textScale >= 1.4;
                  final editButton = SizedBox(
                    height: 44,
                    width: stackButtons ? double.infinity : null,
                    child: FilledButton.icon(
                      onPressed: onEditProfile,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text(
                        'Sửa hồ sơ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                  final publicButton = SizedBox(
                    height: 44,
                    width: stackButtons ? double.infinity : null,
                    child: OutlinedButton(
                      onPressed: onOpenPublicProfile,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.surface,
                        side: BorderSide(
                          color: AppColors.surface.withValues(alpha: 0.7),
                        ),
                        minimumSize: const Size(48, 44),
                      ),
                      child: const Text(
                        'Trang công khai',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );

                  if (stackButtons) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        editButton,
                        const SizedBox(height: 8),
                        publicButton,
                      ],
                    );
                  }

                  return Row(
                    children: <Widget>[
                      Expanded(child: editButton),
                      const SizedBox(width: 10),
                      publicButton,
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsRowCard extends StatelessWidget {
  const _StatsRowCard({
    required this.availableCount,
    required this.soldCount,
    required this.reviewCount,
    required this.onTapAvailable,
    required this.onTapSold,
    required this.onTapReviews,
  });

  final int availableCount;
  final int soldCount;
  final int reviewCount;
  final VoidCallback onTapAvailable;
  final VoidCallback onTapSold;
  final VoidCallback onTapReviews;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: IntrinsicHeight(
        child: Row(
          children: <Widget>[
            Expanded(
              child: _StatTile(
                value: '$availableCount',
                label: 'Đang bán',
                onTap: onTapAvailable,
              ),
            ),
            const VerticalDivider(width: 1, indent: 12, endIndent: 12),
            Expanded(
              child: _StatTile(
                value: '$soldCount',
                label: 'Đã bán',
                onTap: onTapSold,
              ),
            ),
            const VerticalDivider(width: 1, indent: 12, endIndent: 12),
            Expanded(
              child: _StatTile(
                value: '$reviewCount',
                label: 'Đánh giá',
                onTap: onTapReviews,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.value,
    required this.label,
    required this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              value,
              style: textTheme.titleLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickLinkTile extends StatelessWidget {
  const _QuickLinkTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 56,
      leading: Icon(icon, color: iconColor),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textSecondary,
      ),
      onTap: onTap,
    );
  }
}

class _InlineStatusTabs extends StatelessWidget {
  const _InlineStatusTabs({
    required this.activeStatus,
    required this.onChanged,
  });

  final String activeStatus;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: MyProductsScreen.tabs.map((tab) {
          final selected = tab.status == activeStatus;
          return Expanded(
            child: InkWell(
              onTap: () => onChanged(tab.status),
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

T? _tryRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

T? _tryWatch<T>(BuildContext context) {
  try {
    return context.watch<T>();
  } catch (_) {
    return null;
  }
}
