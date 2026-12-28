import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/time_ago.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/user_avatar.dart';
import '../models/chat_models.dart';
import '../providers/chat_provider.dart';

/// Màn hình danh sách hội thoại của người dùng (tab Tin nhắn).
class ConversationListScreen extends StatefulWidget {
  const ConversationListScreen({
    super.key,
    this.onOpenConversation,
    this.autoLoad = true,
  });

  final ValueChanged<ConversationSummary>? onOpenConversation;
  final bool autoLoad;

  @override
  State<ConversationListScreen> createState() => _ConversationListScreenState();
}

class _ConversationListScreenState extends State<ConversationListScreen> {
  final ScrollController _scrollController = ScrollController();

  ChatProvider? _tryReadProvider(BuildContext context) {
    try {
      return context.read<ChatProvider>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  ChatProvider? _tryWatchProvider(BuildContext context) {
    try {
      return context.watch<ChatProvider>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final chatProvider = _tryReadProvider(context);
        if (chatProvider != null) {
          unawaited(chatProvider.loadConversations(refresh: true));
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      final chatProvider = _tryReadProvider(context);
      if (chatProvider != null &&
          chatProvider.hasMore &&
          !chatProvider.isLoadingMore) {
        unawaited(chatProvider.loadMore());
      }
    }
  }

  Future<void> _handleRefresh() async {
    final chatProvider = _tryReadProvider(context);
    if (chatProvider == null) return;
    return chatProvider.loadConversations(refresh: true);
  }

  void _handleTapConversation(ConversationSummary item) {
    if (widget.onOpenConversation != null) {
      widget.onOpenConversation!(item);
      return;
    }
    context.push(AppRoutes.chatRoomPath(item.id), extra: item);
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = _tryWatchProvider(context);
    final items = chatProvider?.conversations ?? const <ConversationSummary>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tin nhắn'),
      ),
      body: chatProvider == null
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                const SizedBox(height: 48),
                EmptyStateView(
                  icon: Icons.forum_outlined,
                  title: 'Chưa có cuộc trò chuyện nào',
                  description:
                      'Hãy nhắn tin cho người bán từ trang chi tiết món đồ bạn quan tâm.',
                  actionLabel: 'Khám phá tin đăng',
                  onAction: () => context.go(AppRoutes.home),
                ),
              ],
            )
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _handleRefresh,
              child: _buildBody(context, chatProvider, items),
            ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ChatProvider chatProvider,
    List<ConversationSummary> items,
  ) {
    if (chatProvider.isLoading && !chatProvider.hasLoadedOnce) {
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const _ConversationSkeletonTile(),
      );
    }

    if (chatProvider.errorMessage != null && items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          ErrorBanner(
            message: chatProvider.errorMessage!,
            onRetry: _handleRefresh,
          ),
          const SizedBox(height: 24),
          EmptyStateView(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Chưa thể tải tin nhắn',
            description: 'Kiểm tra lại kết nối mạng và thử tải lại.',
            actionLabel: 'Thử lại',
            onAction: _handleRefresh,
          ),
        ],
      );
    }

    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const SizedBox(height: 48),
          EmptyStateView(
            icon: Icons.forum_outlined,
            title: 'Chưa có cuộc trò chuyện nào',
            description:
                'Hãy nhắn tin cho người bán từ trang chi tiết món đồ bạn quan tâm.',
            actionLabel: 'Khám phá tin đăng',
            onAction: () => context.go(AppRoutes.home),
          ),
        ],
      );
    }

    final showTopError = chatProvider.errorMessage != null;
    final totalCount =
        items.length + (showTopError ? 1 : 0) + (chatProvider.isLoadingMore ? 1 : 0);

    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: totalCount,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        var cursor = index;
        if (showTopError) {
          if (cursor == 0) {
            return ErrorBanner(
              message: chatProvider.errorMessage!,
              onRetry: _handleRefresh,
            );
          }
          cursor -= 1;
        }
        if (cursor < items.length) {
          return _ConversationTile(
            item: items[cursor],
            onTap: () => _handleTapConversation(items[cursor]),
          );
        }
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        );
      },
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.item,
    required this.onTap,
  });

  final ConversationSummary item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasUnread = item.unreadCount > 0;
    final lastMsg = item.lastMessage;
    final previewText = (lastMsg != null && lastMsg.text.trim().isNotEmpty)
        ? lastMsg.text.trim()
        : 'Chưa có tin nhắn nào. Bắt đầu trò chuyện ngay!';
    final timeLabel = lastMsg != null ? _formatCompactTime(lastMsg.createdAt) : '';
    final resolvedCover = AppConfig.resolveImageUrl(item.productCoverImageUrl);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 56,
                height: 56,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    UserAvatar(
                      displayName: item.otherParticipant.displayName,
                      radius: 24,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppColors.skeleton,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.surface,
                            width: 1.5,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: resolvedCover != null
                            ? Image.network(
                                resolvedCover,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.inventory_2_outlined,
                                  size: 13,
                                  color: AppColors.textSecondary,
                                ),
                              )
                            : const Icon(
                                Icons.inventory_2_outlined,
                                size: 13,
                                color: AppColors.textSecondary,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.otherParticipant.displayName.trim().isEmpty
                                ? 'Người dùng'
                                : item.otherParticipant.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: hasUnread
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (timeLabel.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          Text(
                            timeLabel,
                            maxLines: 1,
                            style: textTheme.bodySmall?.copyWith(
                              color: hasUnread
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                              fontWeight: hasUnread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.productTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (item.isProductSold) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.soldContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Đã bán',
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.sold,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              color: hasUnread
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontWeight: hasUnread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (hasUnread) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            constraints: const BoxConstraints(
                              minWidth: 22,
                              minHeight: 22,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.danger,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              item.unreadCount > 99
                                  ? '99+'
                                  : '${item.unreadCount}',
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.surface,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatCompactTime(DateTime dateTime) {
    final now = DateTime.now();
    final local = dateTime.toLocal();
    final isSameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (isSameDay) {
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    return timeAgo(local, now: now);
  }
}

class _ConversationSkeletonTile extends StatelessWidget {
  const _ConversationSkeletonTile();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: const <Widget>[
            ShimmerSkeleton(width: 52, height: 52, borderRadius: 999),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ShimmerSkeleton(width: 140, height: 14),
                  SizedBox(height: 6),
                  ShimmerSkeleton(width: 180, height: 12),
                  SizedBox(height: 6),
                  ShimmerSkeleton(width: double.infinity, height: 13),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
