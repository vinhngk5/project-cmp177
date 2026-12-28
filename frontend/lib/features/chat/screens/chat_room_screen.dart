import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../transactions/models/transaction_models.dart';
import '../../transactions/screens/create_review_screen.dart';
import '../../transactions/services/transaction_repository.dart';
import '../models/chat_models.dart';
import '../providers/chat_provider.dart';
import '../services/chat_repository.dart';
import '../services/chat_socket_service.dart';

const List<String> _buyerQuickReplies = <String>[
  'Món này còn không bạn?',
  'Giá có thương lượng được không?',
  'Mình có thể xem trực tiếp ở đâu?',
  'Món này còn bảo hành / có lỗi gì không?',
  'Mình lấy được hôm nay không?',
];

const List<String> _sellerQuickReplies = <String>[
  'Món này vẫn còn bạn nhé.',
  'Giá này mình để hợp lý rồi bạn ạ.',
  'Bạn tiện gặp lúc nào?',
  'Xin lỗi, món này đã có người hỏi trước.',
];

/// Màn hình phòng chat thời gian thực kèm thanh sản phẩm, xác nhận giao dịch và gợi ý nhanh.
class ChatRoomScreen extends StatefulWidget {
  const ChatRoomScreen({
    super.key,
    required this.conversationId,
    this.initialConversation,
    this.initialRef,
    this.chatRepository,
    this.transactionRepository,
    this.socketService,
    this.chatProvider,
    this.currentUserId,
  });

  final String conversationId;
  final ConversationSummary? initialConversation;
  final ConversationRef? initialRef;
  final ChatRepository? chatRepository;
  final TransactionRepository? transactionRepository;
  final ChatSocketService? socketService;
  final ChatProvider? chatProvider;
  final String? currentUserId;

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  ChatRepository? _chatRepo;
  TransactionRepository? _txnRepo;
  ChatSocketService? _socket;
  ChatProvider? _chatProvider;
  StreamSubscription<WsEvent>? _socketSub;

  String? _userId;
  ConversationSummary? _conversation;
  List<ChatMessage> _messages = const <ChatMessage>[];
  List<PurchaseConfirmationItem> _confirmations =
      const <PurchaseConfirmationItem>[];

  String? _nextCursor;
  bool _hasMore = false;
  bool _isLoadingMessages = true;
  bool _isLoadingMore = false;
  bool _isActionLoading = false;
  bool _showSafetyBanner = true;
  String? _messagesError;
  bool _dependenciesReady = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dependenciesReady) return;
    _dependenciesReady = true;

    _chatRepo = widget.chatRepository ?? _tryRead<ChatRepository>(context);
    _txnRepo =
        widget.transactionRepository ?? _tryRead<TransactionRepository>(context);
    _chatProvider = widget.chatProvider ?? _tryRead<ChatProvider>(context);
    _socket =
        widget.socketService ??
        _chatProvider?.socketService ??
        _tryRead<ChatSocketService>(context);
    _userId = widget.currentUserId ?? _tryRead<AuthProvider>(context)?.user?.id;

    _conversation =
        widget.initialConversation ??
        widget.initialRef?.toSummary(currentUserId: _userId) ??
        _chatProvider?.findById(widget.conversationId);

    _chatProvider?.setActiveConversation(widget.conversationId);

    _socket?.addListener(_handleSocketStateChanged);
    _socketSub = _socket?.events.listen(_handleWsEvent);
    if (_socket != null &&
        !_socket!.isConnected &&
        !_socket!.isConnecting &&
        _socket!.state != ChatSocketState.authFailed &&
        _socket!.state != ChatSocketState.banned) {
      unawaited(_socket!.connect());
    }

    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_initializeRoom());
    });
  }

  T? _tryRead<T>(BuildContext context) {
    try {
      return context.read<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void dispose() {
    _chatProvider?.setActiveConversation(null);
    _socket?.removeListener(_handleSocketStateChanged);
    unawaited(_socketSub?.cancel());
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _messageController.dispose();
    super.dispose();
  }

  bool get _isBuyer {
    final conv = _conversation;
    if (conv == null || _userId == null || _userId!.isEmpty) return false;
    if (conv.buyerId != null && conv.buyerId!.isNotEmpty) {
      return conv.buyerId == _userId;
    }
    return false;
  }

  bool get _isSeller {
    final conv = _conversation;
    if (conv == null || _userId == null || _userId!.isEmpty) return false;
    if (conv.sellerId != null && conv.sellerId!.isNotEmpty) {
      return conv.sellerId == _userId;
    }
    return false;
  }

  PurchaseConfirmationItem? get _activeConfirmation {
    for (final conf in _confirmations) {
      if (conf.isCompleted) return conf;
    }
    for (final conf in _confirmations) {
      if (conf.isPending) return conf;
    }
    return _confirmations.isNotEmpty ? _confirmations.first : null;
  }

  Future<void> _initializeRoom() async {
    if (_conversation == null && _chatProvider != null) {
      await _chatProvider!.loadConversations(refresh: true);
      if (!mounted) return;
      final found = _chatProvider!.findById(widget.conversationId);
      if (found != null) {
        setState(() => _conversation = found);
      }
    }

    await Future.wait(<Future<void>>[
      _loadMessages(initial: true),
      _loadConfirmations(),
      _markRead(),
    ]);
  }

  Future<void> _loadMessages({bool initial = false}) async {
    final repo = _chatRepo;
    if (repo == null) {
      setState(() => _isLoadingMessages = false);
      return;
    }

    if (initial) {
      setState(() {
        _isLoadingMessages = true;
        _messagesError = null;
      });
    } else {
      if (_isLoadingMore || !_hasMore || _nextCursor == null) return;
      setState(() => _isLoadingMore = true);
    }

    try {
      final page = await repo.getMessages(
        widget.conversationId,
        limit: 30,
        before: initial ? null : _nextCursor,
      );
      if (!mounted) return;
      setState(() {
        if (initial) {
          _messages = _mergeMessages(const <ChatMessage>[], page.items);
        } else {
          _messages = _mergeMessages(_messages, page.items);
        }
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      if (initial) {
        setState(() => _messagesError = error.toUserMessage());
      } else {
        showAppSnackBar(
          context,
          error.toUserMessage(),
          type: AppSnackBarType.error,
        );
      }
    } catch (_) {
      if (!mounted) return;
      if (initial) {
        setState(
          () => _messagesError = 'Không thể tải lịch sử tin nhắn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMessages = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _loadConfirmations() async {
    final txnRepo = _txnRepo;
    if (txnRepo == null) return;
    try {
      final page = await txnRepo.getMyPurchaseConfirmations(
        conversationId: widget.conversationId,
        pageSize: 20,
      );
      if (!mounted) return;
      setState(() {
        _confirmations = page.items;
        if (_conversation == null && page.items.isNotEmpty) {
          final first = page.items.first;
          final isCurrentBuyer = first.buyerId == _userId;
          _conversation = ConversationSummary(
            id: widget.conversationId,
            productId: first.productId,
            productTitle: first.productTitle,
            otherParticipant: ChatParticipantSummary(
              id: isCurrentBuyer ? first.sellerId : first.buyerId,
              displayName: isCurrentBuyer
                  ? first.sellerDisplayName
                  : first.buyerDisplayName,
            ),
            buyerId: first.buyerId,
            sellerId: first.sellerId,
          );
        }
      });
    } catch (_) {
      // Không chặn phòng chat nếu phần trạng thái xác nhận giao dịch tạm lỗi mạng.
    }
  }

  Future<void> _markRead() async {
    if (_chatProvider != null) {
      await _chatProvider!.markConversationRead(widget.conversationId);
      return;
    }
    final repo = _chatRepo;
    if (repo == null) return;
    try {
      await repo.markRead(widget.conversationId);
    } catch (_) {
      // Bỏ qua lỗi nền khi đánh dấu đã đọc.
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 160 &&
        _hasMore &&
        !_isLoadingMessages &&
        !_isLoadingMore) {
      unawaited(_loadMessages(initial: false));
    }
  }

  void _handleSocketStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _handleWsEvent(WsEvent event) {
    if (!mounted) return;

    if (event.event == 'message.ack') {
      final clientId = event.data['client_message_id']?.toString() ?? '';
      final messageId = event.data['message_id']?.toString() ?? '';
      final createdAt =
          DateTime.tryParse(event.data['created_at']?.toString() ?? '')
              ?.toLocal();
      if (clientId.isEmpty) return;

      final index = _messages.indexWhere((m) => m.clientMessageId == clientId);
      if (index != -1) {
        final updated = List<ChatMessage>.from(_messages);
        final current = updated[index];
        updated[index] = current.copyWith(
          id: messageId.isNotEmpty ? messageId : current.id,
          createdAt: createdAt ?? current.createdAt,
          deliveryStatus: current.isRead
              ? MessageDeliveryStatus.read
              : MessageDeliveryStatus.sent,
          clearError: true,
        );
        setState(() => _messages = updated);
        final ackTime = createdAt ?? current.createdAt;
        if (_chatProvider != null) {
          if (_chatProvider!.findById(widget.conversationId) != null) {
            _chatProvider!.updateLastMessageLocal(
              conversationId: widget.conversationId,
              text: current.text,
              createdAt: ackTime,
            );
          } else if (_conversation != null) {
            _chatProvider!.upsertConversation(
              _conversation!.copyWith(
                lastMessage: LastMessagePreview(
                  text: current.text,
                  createdAt: ackTime,
                ),
              ),
            );
          }
        }
      }
      return;
    }

    if (event.event == 'message.new') {
      final convId = event.data['conversation_id']?.toString() ?? '';
      if (convId != widget.conversationId) return;
      final msgRaw = event.data['message'];
      if (msgRaw is! Map) return;
      final msgMap = Map<String, dynamic>.from(msgRaw);
      final incoming = ChatMessage(
        id: (msgMap['id'] ?? '').toString(),
        conversationId: convId,
        senderId: (msgMap['sender_id'] ?? '').toString(),
        type: (msgMap['type'] ?? 'TEXT').toString().toUpperCase(),
        text: (msgMap['text'] ?? '').toString(),
        clientMessageId:
            (msgMap['client_message_id'] ?? msgMap['id'] ?? '').toString(),
        createdAt:
            DateTime.tryParse(msgMap['created_at']?.toString() ?? '')
                ?.toLocal() ??
            DateTime.now(),
        deliveryStatus: MessageDeliveryStatus.sent,
      );

      final alreadyExists = _messages.any(
        (m) =>
            (incoming.id.isNotEmpty && m.id == incoming.id) ||
            (incoming.clientMessageId.isNotEmpty &&
                m.clientMessageId == incoming.clientMessageId),
      );
      if (!alreadyExists) {
        setState(() {
          _messages = _mergeMessages(_messages, <ChatMessage>[incoming]);
        });
      }

      if (incoming.senderId != _userId) {
        unawaited(_markRead());
      }
      return;
    }

    if (event.event == 'error') {
      final errorMessage =
          event.data['message']?.toString().trim().isNotEmpty == true
          ? event.data['message'].toString().trim()
          : 'Không thể gửi tin nhắn.';
      final retryable = event.data['retryable'] == true;
      if (!retryable) {
        final failedIdx = _messages.lastIndexWhere(
          (m) => m.deliveryStatus == MessageDeliveryStatus.sending,
        );
        if (failedIdx != -1) {
          final updated = List<ChatMessage>.from(_messages);
          final target = updated[failedIdx];
          updated[failedIdx] = target.copyWith(
            deliveryStatus: MessageDeliveryStatus.failed,
            errorMessage: errorMessage,
          );
          _socket?.acknowledgeOutbox(target.clientMessageId);
          setState(() => _messages = updated);
        }
      }
      showAppSnackBar(context, errorMessage, type: AppSnackBarType.error);
    }
  }

  List<ChatMessage> _mergeMessages(
    List<ChatMessage> existing,
    List<ChatMessage> incoming,
  ) {
    final byClient = <String, ChatMessage>{};
    final byServerId = <String, String>{};

    void put(ChatMessage msg) {
      if (msg.id.isNotEmpty && byServerId.containsKey(msg.id)) {
        final key = byServerId[msg.id]!;
        byClient[key] = msg;
        return;
      }
      final key = msg.clientMessageId.isNotEmpty ? msg.clientMessageId : msg.id;
      byClient[key] = msg;
      if (msg.id.isNotEmpty) {
        byServerId[msg.id] = key;
      }
    }

    for (final msg in existing) {
      put(msg);
    }
    for (final msg in incoming) {
      put(msg);
    }

    final merged = byClient.values.toList()
      ..sort((a, b) {
        final cmp = b.createdAt.compareTo(a.createdAt);
        if (cmp != 0) return cmp;
        return b.id.compareTo(a.id);
      });
    return merged;
  }

  void _handleSend() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final senderId = _userId ?? '';
    final socket = _socket;
    final clientId =
        socket?.generateClientMessageId() ??
        'm-${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now();

    final dispatched =
        socket?.sendMessage(
          conversationId: widget.conversationId,
          clientMessageId: clientId,
          text: text,
        ) ??
        false;

    final optimistic = ChatMessage(
      id: '',
      conversationId: widget.conversationId,
      senderId: senderId,
      text: text,
      clientMessageId: clientId,
      createdAt: now,
      deliveryStatus: dispatched
          ? MessageDeliveryStatus.sending
          : MessageDeliveryStatus.failed,
      errorMessage: dispatched ? null : 'Chưa kết nối được máy chủ tin nhắn.',
    );

    _messageController.clear();
    setState(() {
      _messages = _mergeMessages(_messages, <ChatMessage>[optimistic]);
    });

    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _handleRetryMessage(ChatMessage msg) {
    final socket = _socket;
    if (socket == null) {
      showAppSnackBar(
        context,
        'Chưa kết nối được kênh trò chuyện.',
        type: AppSnackBarType.warning,
      );
      return;
    }

    final dispatched = socket.sendMessage(
      conversationId: msg.conversationId,
      clientMessageId: msg.clientMessageId,
      text: msg.text,
    );

    final index = _messages.indexWhere(
      (m) => m.clientMessageId == msg.clientMessageId,
    );
    if (index == -1) return;

    final updated = List<ChatMessage>.from(_messages);
    updated[index] = msg.copyWith(
      deliveryStatus: dispatched
          ? MessageDeliveryStatus.sending
          : MessageDeliveryStatus.failed,
      errorMessage: dispatched ? null : 'Đang mất kết nối. Vui lòng thử lại.',
      clearError: dispatched,
    );
    setState(() => _messages = updated);

    if (!dispatched) {
      unawaited(socket.connect());
    }
  }

  void _fillQuickReply(String text) {
    _messageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  Future<void> _handleRequestPurchaseConfirmation() async {
    final txnRepo = _txnRepo;
    final conv = _conversation;
    if (txnRepo == null || conv == null || _isActionLoading) return;

    setState(() => _isActionLoading = true);
    try {
      await txnRepo.createPurchaseConfirmation(
        productId: conv.productId,
        conversationId: widget.conversationId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Đã gửi yêu cầu xác nhận mua hàng tới người bán.',
        type: AppSnackBarType.success,
      );
      await _loadConfirmations();
    } on ApiException catch (error) {
      if (!mounted) return;
      final isUnavailable =
          error.statusCode == 409 &&
          error.code.toUpperCase() == 'PRODUCT_NOT_AVAILABLE';
      if (isUnavailable && _conversation != null) {
        setState(() {
          _conversation = _conversation!.copyWith(productStatus: 'SOLD');
        });
        _chatProvider?.updateProductStatusLocal(
          conversationId: widget.conversationId,
          productStatus: 'SOLD',
        );
      }
      showAppSnackBar(
        context,
        error.toUserMessage(),
        type: isUnavailable ? AppSnackBarType.warning : AppSnackBarType.error,
      );
      await _loadConfirmations();
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể gửi yêu cầu xác nhận lúc này.',
        type: AppSnackBarType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _isActionLoading = false);
      }
    }
  }

  Future<void> _handleSellerDecision(
    PurchaseConfirmationItem confirmation,
    String decision,
  ) async {
    final txnRepo = _txnRepo;
    if (txnRepo == null || _isActionLoading) return;

    setState(() => _isActionLoading = true);
    try {
      final result = await txnRepo.decidePurchaseConfirmation(
        confirmationId: confirmation.id,
        decision: decision,
      );
      if (!mounted) return;
      final isConfirm = decision == 'CONFIRM';
      if (_conversation != null && isConfirm) {
        setState(() {
          _conversation = _conversation!.copyWith(
            productStatus: result.productStatus,
          );
        });
        _chatProvider?.updateProductStatusLocal(
          conversationId: widget.conversationId,
          productStatus: result.productStatus,
        );
      }
      showAppSnackBar(
        context,
        isConfirm
            ? 'Đã xác nhận giao dịch thành công!'
            : 'Đã từ chối yêu cầu xác nhận.',
        type: isConfirm ? AppSnackBarType.success : AppSnackBarType.info,
      );
      await _loadConfirmations();
    } on ApiException catch (error) {
      if (!mounted) return;
      final isConflict = error.statusCode == 409;
      showAppSnackBar(
        context,
        isConflict
            ? 'Trạng thái giao dịch đã thay đổi trước đó. Đang cập nhật lại.'
            : error.toUserMessage(),
        type: isConflict ? AppSnackBarType.warning : AppSnackBarType.error,
      );
      await _loadConfirmations();
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể xử lý yêu cầu lúc này.',
        type: AppSnackBarType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _isActionLoading = false);
      }
    }
  }

  Future<void> _handleOpenReview(PurchaseConfirmationItem confirmation) async {
    final result = await context.push<bool>(
      AppRoutes.createReviewPath(confirmation.id),
      extra: CreateReviewArgs(
        confirmationId: confirmation.id,
        productTitle: confirmation.productTitle,
        sellerName: confirmation.sellerDisplayName,
        sellerId: confirmation.sellerId,
      ),
    );
    if (result == true && mounted) {
      await _loadConfirmations();
    }
  }

  String _connectionStatusText() {
    final socket = _socket;
    if (socket == null) return 'Ngoại tuyến';
    switch (socket.state) {
      case ChatSocketState.connected:
        return 'Đang trực tuyến';
      case ChatSocketState.connecting:
        return 'Đang kết nối...';
      case ChatSocketState.reconnecting:
        return 'Đang kết nối lại...';
      case ChatSocketState.authFailed:
        return 'Phiên hết hạn';
      case ChatSocketState.banned:
        return 'Tài khoản bị khóa';
      case ChatSocketState.disconnected:
        return 'Ngoại tuyến';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final otherName =
        _conversation?.otherParticipant.displayName.trim().isNotEmpty == true
        ? _conversation!.otherParticipant.displayName
        : 'Cuộc trò chuyện';
    final socket = _socket;
    final showReconnectBanner =
        socket != null && socket.state == ChatSocketState.reconnecting;
    final quickReplies = _isSeller ? _sellerQuickReplies : _buyerQuickReplies;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            UserAvatar(displayName: otherName, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    otherName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _connectionStatusText(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: socket?.isConnected == true
                          ? AppColors.success
                          : AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxTopHeaderHeight = (constraints.maxHeight * 0.45).clamp(
            120.0,
            340.0,
          );
          return Column(
            children: <Widget>[
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxTopHeaderHeight),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (showReconnectBanner)
                        Container(
                          width: double.infinity,
                          color: AppColors.warningContainer,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Row(
                            children: <Widget>[
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.warning,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Đang kết nối lại...',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.warning,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_conversation != null)
                        _StickyProductBar(
                          conversation: _conversation!,
                          isBuyer: _isBuyer,
                          isSeller: _isSeller,
                          activeConfirmation: _activeConfirmation,
                          isActionLoading: _isActionLoading,
                          onOpenProduct: () {
                            if (_conversation!.productId.isNotEmpty) {
                              context.push(
                                AppRoutes.productDetailPath(
                                  _conversation!.productId,
                                ),
                              );
                            }
                          },
                          onRequestConfirmation:
                              _handleRequestPurchaseConfirmation,
                          onConfirmSale: (conf) =>
                              _handleSellerDecision(conf, 'CONFIRM'),
                          onRejectSale: (conf) =>
                              _handleSellerDecision(conf, 'REJECT'),
                          onOpenReview: _handleOpenReview,
                        ),
                      if (_showSafetyBanner)
                        Container(
                          width: double.infinity,
                          color: AppColors.primaryContainer,
                          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.verified_user_outlined,
                                size: 18,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Mẹo an toàn: Gặp nơi công cộng, kiểm tra kỹ đồ trước khi trả tiền và không chuyển cọc.',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Đóng mẹo an toàn',
                                onPressed: () =>
                                    setState(() => _showSafetyBanner = false),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _buildMessagesArea(context),
              ),
              _QuickReplyBar(
                suggestions: quickReplies,
                onSelected: _fillQuickReply,
              ),
              _MessageInputBar(
                controller: _messageController,
                onSend: _handleSend,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMessagesArea(BuildContext context) {
    if (_isLoadingMessages && _messages.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: ShimmerSkeleton(width: 210, height: 42, borderRadius: 16),
          ),
          SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: ShimmerSkeleton(width: 190, height: 42, borderRadius: 16),
          ),
          SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ShimmerSkeleton(width: 240, height: 54, borderRadius: 16),
          ),
        ],
      );
    }

    if (_messagesError != null && _messages.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            ErrorBanner(
              message: _messagesError!,
              onRetry: () => _loadMessages(initial: true),
            ),
          ],
        ),
      );
    }

    if (_messages.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Hãy gửi lời chào đầu tiên hoặc chọn nhanh một gợi ý bên dưới.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      itemCount: _messages.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _messages.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final msg = _messages[index];
        final isMine = _userId != null && msg.senderId == _userId;
        return _MessageBubble(
          message: msg,
          isMine: isMine,
          onRetry: () => _handleRetryMessage(msg),
        );
      },
    );
  }
}

class _StickyProductBar extends StatelessWidget {
  const _StickyProductBar({
    required this.conversation,
    required this.isBuyer,
    required this.isSeller,
    required this.activeConfirmation,
    required this.isActionLoading,
    required this.onOpenProduct,
    required this.onRequestConfirmation,
    required this.onConfirmSale,
    required this.onRejectSale,
    required this.onOpenReview,
  });

  final ConversationSummary conversation;
  final bool isBuyer;
  final bool isSeller;
  final PurchaseConfirmationItem? activeConfirmation;
  final bool isActionLoading;
  final VoidCallback onOpenProduct;
  final VoidCallback onRequestConfirmation;
  final ValueChanged<PurchaseConfirmationItem> onConfirmSale;
  final ValueChanged<PurchaseConfirmationItem> onRejectSale;
  final ValueChanged<PurchaseConfirmationItem> onOpenReview;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final resolvedCover = AppConfig.resolveImageUrl(
      conversation.productCoverImageUrl,
    );
    final actionWidget = _buildActionWidget(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            onTap: onOpenProduct,
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.skeleton,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: resolvedCover != null
                      ? Image.network(
                          resolvedCover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.inventory_2_outlined,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                        )
                      : const Icon(
                          Icons.inventory_2_outlined,
                          size: 20,
                          color: AppColors.textSecondary,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        conversation.productTitle.trim().isNotEmpty
                            ? conversation.productTitle
                            : 'Sản phẩm đang trao đổi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatVnd(conversation.productPriceVnd),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelMedium?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
          if (actionWidget != null) ...<Widget>[
            const SizedBox(height: 8),
            actionWidget,
          ],
        ],
      ),
    );
  }

  Widget? _buildActionWidget(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final conf = activeConfirmation;

    if (conf != null && conf.isPending) {
      if (isBuyer) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.warningContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.hourglass_top_rounded,
                size: 16,
                color: AppColors.warning,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Đang chờ người bán xác nhận',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      if (isSeller) {
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: <Widget>[
            OutlinedButton(
              onPressed: isActionLoading ? null : () => onRejectSale(conf),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: AppColors.danger),
              ),
              child: const Text('Từ chối'),
            ),
            FilledButton(
              onPressed: isActionLoading ? null : () => onConfirmSale(conf),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: const Text('Xác nhận đã bán'),
            ),
          ],
        );
      }
    }

    if (conf != null && conf.isCompleted) {
      if (isBuyer && !conf.hasReview) {
        return Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: isActionLoading ? null : () => onOpenReview(conf),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onAccent,
            ),
            icon: const Icon(Icons.star_rounded, size: 18),
            label: const Text('Đánh giá 5 sao'),
          ),
        );
      }
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.successContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.check_circle_outline_rounded,
              size: 16,
              color: AppColors.success,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                isBuyer && conf.hasReview
                    ? 'Giao dịch hoàn tất · Đã đánh giá'
                    : 'Giao dịch đã hoàn tất',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (isBuyer && conversation.isProductAvailable) {
      return Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: isActionLoading ? null : onRequestConfirmation,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: isActionLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.surface,
                  ),
                )
              : const Text('Tôi đã mua món này'),
        ),
      );
    }

    if (conversation.isProductSold) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.soldContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.sell_outlined,
              size: 16,
              color: AppColors.sold,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Sản phẩm đã bán',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.sold,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return null;
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.onRetry,
  });

  final ChatMessage message;
  final bool isMine;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final maxBubbleWidth = (MediaQuery.sizeOf(context).width * 0.74).clamp(
      180.0,
      340.0,
    );
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');
    final clockText = '$hh:$mm';

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: isMine ? AppColors.primary : AppColors.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(isMine ? 16 : 4),
          bottomRight: Radius.circular(isMine ? 4 : 16),
        ),
        border: isMine
            ? null
            : Border.all(color: AppColors.border, width: 1),
      ),
      child: Text(
        message.text,
        style: textTheme.bodyMedium?.copyWith(
          color: isMine ? AppColors.surface : AppColors.textPrimary,
        ),
      ),
    );

    final isFailed =
        isMine && message.deliveryStatus == MessageDeliveryStatus.failed;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: <Widget>[
          GestureDetector(
            onTap: isFailed ? onRetry : null,
            child: bubble,
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                clockText,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                ),
              ),
              if (isMine) _buildStatusIndicator(context),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    switch (message.deliveryStatus) {
      case MessageDeliveryStatus.sending:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.schedule_rounded,
              size: 13,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 2),
            Text(
              'Đang gửi',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        );
      case MessageDeliveryStatus.sent:
        return const Icon(
          Icons.check_rounded,
          size: 14,
          color: AppColors.textSecondary,
          semanticLabel: 'Đã gửi',
        );
      case MessageDeliveryStatus.read:
        return const Icon(
          Icons.done_all_rounded,
          size: 15,
          color: AppColors.primary,
          semanticLabel: 'Đã đọc',
        );
      case MessageDeliveryStatus.failed:
        return InkWell(
          onTap: onRetry,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.error_outline_rounded,
                size: 14,
                color: AppColors.danger,
              ),
              const SizedBox(width: 3),
              Text(
                'Lỗi · Chạm gửi lại',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.danger,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _QuickReplyBar extends StatelessWidget {
  const _QuickReplyBar({
    required this.suggestions,
    required this.onSelected,
  });

  final List<String> suggestions;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      color: AppColors.background,
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: suggestions.map((text) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                label: Text(
                  text,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                backgroundColor: AppColors.surface,
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                onPressed: () => onSelected(text),
              ),
            );
          }).toList(growable: false),
        ),
      ),
    );
  }
}

class _MessageInputBar extends StatelessWidget {
  const _MessageInputBar({
    required this.controller,
    required this.onSend,
  });

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: const InputDecoration(
                    hintText: 'Nhập tin nhắn...',
                    counterText: '',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton.filled(
                  tooltip: 'Gửi tin nhắn',
                  onPressed: onSend,
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
