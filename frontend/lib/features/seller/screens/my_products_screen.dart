import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/status_badge.dart';
import '../models/seller_models.dart';
import '../services/seller_repository.dart';

/// Màn hình quản lý tin đăng của tôi gồm 3 tab: Đang bán, Đã ẩn, Đã bán.
class MyProductsScreen extends StatefulWidget {
  const MyProductsScreen({
    super.key,
    this.initialStatus = 'AVAILABLE',
    this.repository,
    this.onDataChanged,
  });

  final String initialStatus;
  final SellerRepository? repository;
  final VoidCallback? onDataChanged;

  static const List<({String status, String label})> tabs =
      <({String status, String label})>[
        (status: 'AVAILABLE', label: 'Đang bán'),
        (status: 'HIDDEN', label: 'Đã ẩn'),
        (status: 'SOLD', label: 'Đã bán'),
      ];

  @override
  State<MyProductsScreen> createState() => _MyProductsScreenState();
}

class _MyProductsScreenState extends State<MyProductsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    final initialIndex = MyProductsScreen.tabs.indexWhere(
      (tab) => tab.status == widget.initialStatus.trim().toUpperCase(),
    );
    _tabController = TabController(
      length: MyProductsScreen.tabs.length,
      vsync: this,
      initialIndex: initialIndex >= 0 ? initialIndex : 0,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.profile);
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Tin của tôi'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          tabs: MyProductsScreen.tabs
              .map((tab) => Tab(text: tab.label))
              .toList(growable: false),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: MyProductsScreen.tabs
            .map(
              (tab) => MyProductsStatusList(
                key: ValueKey<String>('my_products_${tab.status}'),
                status: tab.status,
                repository: widget.repository,
                onDataChanged: widget.onDataChanged,
              ),
            )
            .toList(growable: false),
      ),
    );
  }
}

/// Danh sách tin đăng của tôi theo một trạng thái cụ thể (tái sử dụng cho Hồ sơ cá nhân).
class MyProductsStatusList extends StatefulWidget {
  const MyProductsStatusList({
    super.key,
    required this.status,
    this.repository,
    this.shrinkWrap = false,
    this.physics,
    this.padding = const EdgeInsets.all(16),
    this.onDataChanged,
    this.refreshTrigger = 0,
  });

  final String status;
  final SellerRepository? repository;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onDataChanged;
  final int refreshTrigger;

  @override
  State<MyProductsStatusList> createState() => _MyProductsStatusListState();
}

class _MyProductsStatusListState extends State<MyProductsStatusList>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  List<MyProductItem> _items = const <MyProductItem>[];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  int _loadSequence = 0;
  String? _errorMessage;
  String? _busyProductId;

  @override
  bool get wantKeepAlive => !widget.shrinkWrap;

  SellerRepository? get _repository =>
      widget.repository ?? _tryRead<SellerRepository>(context);

  @override
  void initState() {
    super.initState();
    if (!widget.shrinkWrap) {
      _scrollController.addListener(_onScroll);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _load(page: 1);
      }
    });
  }

  @override
  void didUpdateWidget(covariant MyProductsStatusList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.refreshTrigger != widget.refreshTrigger) {
      _load(page: 1);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoading || _isLoadingMore || !_hasMore) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      _load(page: _page + 1);
    }
  }

  Future<void> _load({required int page}) async {
    final repo = _repository;
    if (repo == null) {
      setState(() {
        _errorMessage = 'Không thể khởi tạo dữ liệu tin đăng.';
        _isLoading = false;
      });
      return;
    }

    final seq = ++_loadSequence;
    setState(() {
      if (page == 1) {
        _isLoading = true;
        _errorMessage = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final result = await repo.getMyProducts(
        status: widget.status,
        page: page,
        pageSize: widget.shrinkWrap ? 10 : 20,
      );
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        if (page == 1) {
          _items = result.items;
        } else {
          final seen = _items.map((item) => item.id).toSet();
          _items = <MyProductItem>[
            ..._items,
            ...result.items.where((item) => seen.add(item.id)),
          ];
        }
        _page = result.meta.page;
        _hasMore = result.meta.hasMore;
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        if (page == 1) {
          _errorMessage = error.toUserMessage();
        }
      });
    } catch (_) {
      if (!mounted || seq != _loadSequence) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        if (page == 1) {
          _errorMessage = 'Không thể tải danh sách tin đăng. Vui lòng thử lại.';
        }
      });
    }
  }

  Future<void> _handleAction(String action, MyProductItem item) async {
    switch (action) {
      case 'edit':
        await context.push(AppRoutes.editProductPath(item.id));
        if (mounted) {
          await _load(page: 1);
          widget.onDataChanged?.call();
        }
        return;
      case 'hide':
        await _runMutation(
          item,
          () => _repository!.hideProduct(item.id),
          successMessage: 'Đã ẩn tin đăng.',
        );
        return;
      case 'publish':
        await _runMutation(
          item,
          () => _repository!.publishProduct(item.id),
          successMessage: 'Đã hiện lại tin đăng.',
        );
        return;
      case 'sold':
        final confirmed = await _confirmAction(
          title: 'Đánh dấu đã bán?',
          message:
              'Tin "${item.title}" sẽ chuyển sang mục Đã bán và ngừng hiển thị trên trang chủ.',
          confirmLabel: 'Đánh dấu đã bán',
          confirmColor: AppColors.sold,
        );
        if (!confirmed || !mounted) return;
        await _runMutation(
          item,
          () => _repository!.markProductSold(item.id),
          successMessage: 'Đã đánh dấu tin là đã bán.',
        );
        return;
      case 'delete':
        final confirmed = await _confirmAction(
          title: 'Xóa tin đăng?',
          message:
              'Tin "${item.title}" sẽ bị xóa khỏi danh sách của bạn. Bạn chắc chắn muốn tiếp tục?',
          confirmLabel: 'Xóa tin',
          confirmColor: AppColors.danger,
        );
        if (!confirmed || !mounted) return;
        await _runMutation(
          item,
          () => _repository!.deleteProduct(item.id),
          successMessage: 'Đã xóa tin đăng.',
        );
        return;
    }
  }

  Future<void> _runMutation(
    MyProductItem item,
    Future<ProductStatusResult> Function() call, {
    required String successMessage,
  }) async {
    if (_repository == null) return;
    setState(() => _busyProductId = item.id);
    try {
      await call();
      if (!mounted) return;
      setState(() {
        _items = _items.where((entry) => entry.id != item.id).toList();
        _busyProductId = null;
      });
      showAppSnackBar(
        context,
        successMessage,
        type: AppSnackBarType.success,
      );
      widget.onDataChanged?.call();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _busyProductId = null);
      showAppSnackBar(
        context,
        error.toUserMessage(),
        type: AppSnackBarType.error,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyProductId = null);
      showAppSnackBar(
        context,
        'Không thể thực hiện thao tác lúc này.',
        type: AppSnackBarType.error,
      );
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: AppColors.surface,
              minimumSize: const Size(96, 44),
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_isLoading) {
      return Padding(
        padding: widget.padding,
        child: const Column(
          children: <Widget>[
            _MyProductSkeletonCard(),
            SizedBox(height: 12),
            _MyProductSkeletonCard(),
            SizedBox(height: 12),
            _MyProductSkeletonCard(),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: widget.padding,
        child: ErrorBanner(
          message: _errorMessage!,
          onRetry: () => _load(page: 1),
        ),
      );
    }

    if (_items.isEmpty) {
      final (icon, title, description) = _emptyCopyForStatus(widget.status);
      return EmptyStateView(
        icon: icon,
        title: title,
        description: description,
        actionLabel: widget.status == 'AVAILABLE' ? 'Đăng tin ngay' : null,
        onAction: widget.status == 'AVAILABLE'
            ? () => context.go(AppRoutes.post)
            : null,
      );
    }

    final listView = ListView.separated(
      controller: widget.shrinkWrap ? null : _scrollController,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics ?? const AlwaysScrollableScrollPhysics(),
      padding: widget.padding,
      itemCount: _items.length + (_isLoadingMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.primary,
                ),
              ),
            ),
          );
        }
        final item = _items[index];
        return _MyProductHorizontalCard(
          item: item,
          isBusy: _busyProductId == item.id,
          onTap: () async {
            await context.push(AppRoutes.productDetailPath(item.id));
            if (mounted) {
              await _load(page: 1);
            }
          },
          onSelected: (action) => _handleAction(action, item),
        );
      },
    );

    if (widget.shrinkWrap) {
      return listView;
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _load(page: 1),
      child: listView,
    );
  }

  (IconData, String, String) _emptyCopyForStatus(String status) {
    switch (status.trim().toUpperCase()) {
      case 'HIDDEN':
        return (
          Icons.visibility_off_outlined,
          'Chưa có tin nào đang ẩn',
          'Các tin bạn tạm ẩn khỏi trang chủ sẽ xuất hiện tại đây.',
        );
      case 'SOLD':
        return (
          Icons.sell_outlined,
          'Chưa món nào tìm được chủ mới',
          'Khi giao dịch hoàn tất hoặc bạn đánh dấu đã bán, tin sẽ chuyển vào đây.',
        );
      case 'AVAILABLE':
      default:
        return (
          Icons.inventory_2_outlined,
          'Bạn chưa có tin đăng nào',
          'Đăng món đồ cũ đầu tiên để chia sẻ với cộng đồng sinh viên.',
        );
    }
  }
}

class _MyProductHorizontalCard extends StatelessWidget {
  const _MyProductHorizontalCard({
    required this.item,
    required this.isBusy,
    required this.onTap,
    required this.onSelected,
  });

  final MyProductItem item;
  final bool isBusy;
  final VoidCallback onTap;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final resolvedCover = AppConfig.resolveImageUrl(item.coverImageUrl);
    final updatedText = item.updatedAt != null
        ? 'Cập nhật ${timeAgo(item.updatedAt!.toLocal())}'
        : '';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isBusy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 82,
                  height: 82,
                  child: resolvedCover != null
                      ? Image.network(
                          resolvedCover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const ColoredBox(
                            color: AppColors.skeleton,
                            child: Icon(
                              Icons.image_outlined,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        )
                      : const ColoredBox(
                          color: AppColors.skeleton,
                          child: Icon(
                            Icons.image_outlined,
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatVnd(item.priceVnd),
                      style: textTheme.titleSmall?.copyWith(
                        color: item.isSold
                            ? AppColors.textSecondary
                            : AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        StatusBadge(status: item.status, compact: true),
                        if (updatedText.isNotEmpty)
                          Text(
                            updatedText,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isBusy)
                const SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Thao tác tin đăng',
                  onSelected: onSelected,
                  itemBuilder: (ctx) => <PopupMenuEntry<String>>[
                    if (item.isAvailable || item.isHidden)
                      const PopupMenuItem<String>(
                        value: 'edit',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_outlined, size: 20),
                          title: Text('Sửa'),
                        ),
                      ),
                    if (item.isAvailable)
                      const PopupMenuItem<String>(
                        value: 'hide',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.visibility_off_outlined, size: 20),
                          title: Text('Ẩn tin'),
                        ),
                      ),
                    if (item.isHidden)
                      const PopupMenuItem<String>(
                        value: 'publish',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.visibility_outlined, size: 20),
                          title: Text('Hiện lại'),
                        ),
                      ),
                    if (item.isAvailable || item.isHidden)
                      const PopupMenuItem<String>(
                        value: 'sold',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.sell_outlined,
                            size: 20,
                            color: AppColors.sold,
                          ),
                          title: Text('Đánh dấu đã bán'),
                        ),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem<String>(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: AppColors.danger,
                        ),
                        title: Text(
                          'Xóa',
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ),
                    ),
                  ],
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      Icons.more_vert_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyProductSkeletonCard extends StatelessWidget {
  const _MyProductSkeletonCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(10),
        child: Row(
          children: <Widget>[
            ShimmerSkeleton(width: 82, height: 82, borderRadius: 12),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ShimmerSkeleton(width: double.infinity, height: 14),
                  SizedBox(height: 8),
                  ShimmerSkeleton(width: 100, height: 16),
                  SizedBox(height: 10),
                  ShimmerSkeleton(width: 72, height: 22, borderRadius: 999),
                ],
              ),
            ),
          ],
        ),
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
