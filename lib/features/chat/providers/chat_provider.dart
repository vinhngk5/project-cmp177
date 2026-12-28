import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../products/models/product_models.dart';
import '../../shell/badge_provider.dart';
import '../models/chat_models.dart';
import '../services/chat_repository.dart';
import '../services/chat_socket_service.dart';

/// Quản lý danh sách hội thoại, số tin chưa đọc và đồng bộ thời gian thực qua WebSocket.
class ChatProvider extends ChangeNotifier {
  ChatProvider({
    required this._repository,
    this._socketService,
    this._badgeProvider,
    this.pageSize = 20,
  }) {
    _socketSub = _socketService?.events.listen(_handleWsEvent);
  }

  final ChatRepository _repository;
  final ChatSocketService? _socketService;
  final BadgeProvider? _badgeProvider;
  final int pageSize;

  StreamSubscription<WsEvent>? _socketSub;
  List<ConversationSummary> _conversations = const <ConversationSummary>[];
  PaginationMeta _meta = const PaginationMeta();
  String? _activeUserId;
  String? _activeConversationId;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  int _sessionGeneration = 0;
  bool _disposed = false;

  List<ConversationSummary> get conversations => _conversations;
  PaginationMeta get meta => _meta;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;
  bool get hasMore => _meta.hasMore && _conversations.isNotEmpty;
  String? get activeConversationId => _activeConversationId;
  ChatSocketService? get socketService => _socketService;

  int get totalUnreadCount {
    var total = 0;
    for (final conv in _conversations) {
      if (conv.unreadCount > 0) {
        total += conv.unreadCount;
      }
    }
    return total;
  }

  ConversationSummary? findById(String conversationId) {
    for (final conv in _conversations) {
      if (conv.id == conversationId) return conv;
    }
    return null;
  }

  void setActiveConversation(String? conversationId) {
    final normalized = (conversationId != null && conversationId.trim().isNotEmpty)
        ? conversationId.trim()
        : null;
    _activeConversationId = normalized;
  }

  /// Đồng bộ dữ liệu hội thoại và kết nối WebSocket theo người dùng hiện tại.
  void syncWithUser(String? userId, {bool autoConnectSocket = true}) {
    final normalized = (userId != null && userId.trim().isNotEmpty)
        ? userId.trim()
        : null;
    if (_activeUserId == normalized) return;

    final previousUserId = _activeUserId;
    _activeUserId = normalized;
    _sessionGeneration++;
    _conversations = const <ConversationSummary>[];
    _meta = const PaginationMeta();
    _activeConversationId = null;
    _isLoading = false;
    _isLoadingMore = false;
    _hasLoadedOnce = false;
    _errorMessage = null;
    _syncBadge();
    _safeNotify();

    final socket = _socketService;
    if (normalized == null) {
      if (socket != null) {
        unawaited(socket.disconnect(clearOutbox: true));
      }
    } else if (previousUserId != null && previousUserId != normalized) {
      if (socket != null) {
        unawaited(_switchSocketUser(socket, autoConnectSocket));
      } else if (autoConnectSocket) {
        unawaited(loadConversations());
      }
    } else if (autoConnectSocket) {
      unawaited(loadConversations());
      if (socket != null) {
        unawaited(socket.connect());
      }
    }
  }

  Future<void> _switchSocketUser(
    ChatSocketService socket,
    bool autoConnectSocket,
  ) async {
    final generation = _sessionGeneration;
    await socket.disconnect(clearOutbox: true);
    if (_disposed || generation != _sessionGeneration || !autoConnectSocket) {
      return;
    }
    unawaited(loadConversations());
    await socket.connect();
  }

  Future<void> loadConversations({bool refresh = false}) async {
    if (_disposed) return;
    if (_isLoading && !refresh) return;

    final generation = _sessionGeneration;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final page = await _repository.getConversations(
        page: 1,
        pageSize: pageSize,
      );
      if (_disposed || generation != _sessionGeneration) return;
      _conversations = List<ConversationSummary>.unmodifiable(page.items);
      _meta = page.meta;
      _hasLoadedOnce = true;
      _syncBadge();
    } on ApiException catch (error) {
      if (_disposed || generation != _sessionGeneration) return;
      _errorMessage = error.toUserMessage();
    } catch (_) {
      if (_disposed || generation != _sessionGeneration) return;
      _errorMessage = 'Không thể tải danh sách tin nhắn. Vui lòng thử lại.';
    } finally {
      if (!_disposed && generation == _sessionGeneration) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  Future<void> loadMore() async {
    if (_disposed || _isLoading || _isLoadingMore || !hasMore) return;

    final generation = _sessionGeneration;
    _isLoadingMore = true;
    _safeNotify();

    try {
      final nextPage = _meta.page + 1;
      final page = await _repository.getConversations(
        page: nextPage,
        pageSize: pageSize,
      );
      if (_disposed || generation != _sessionGeneration) return;
      final existingIds = _conversations.map((c) => c.id).toSet();
      final merged = <ConversationSummary>[
        ..._conversations,
        ...page.items.where((c) => !existingIds.contains(c.id)),
      ];
      _conversations = List<ConversationSummary>.unmodifiable(merged);
      _meta = page.meta;
      _syncBadge();
    } catch (_) {
      // Giữ nguyên danh sách hiện tại nếu tải trang sau bị gián đoạn.
    } finally {
      if (!_disposed && generation == _sessionGeneration) {
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  Future<void> markConversationRead(String conversationId) async {
    final generation = _sessionGeneration;
    markConversationReadLocal(conversationId);
    try {
      await _repository.markRead(conversationId);
      if (_disposed || generation != _sessionGeneration) return;
      markConversationReadLocal(conversationId);
    } catch (_) {
      // Không chặn trải nghiệm đọc tin nếu đánh dấu đã đọc tạm thời lỗi mạng.
    }
  }

  void markConversationReadLocal(String conversationId) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;
    final target = _conversations[index];
    if (target.unreadCount == 0) return;

    final updated = List<ConversationSummary>.from(_conversations);
    updated[index] = target.copyWith(unreadCount: 0);
    _conversations = List<ConversationSummary>.unmodifiable(updated);
    _syncBadge();
    _safeNotify();
  }

  void updateLastMessageLocal({
    required String conversationId,
    required String text,
    required DateTime createdAt,
    bool incrementUnread = false,
  }) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;

    final updated = List<ConversationSummary>.from(_conversations);
    final current = updated.removeAt(index);
    final nextUnread = incrementUnread
        ? current.unreadCount + 1
        : current.unreadCount;
    updated.insert(
      0,
      current.copyWith(
        lastMessage: LastMessagePreview(text: text, createdAt: createdAt),
        unreadCount: nextUnread,
      ),
    );
    _conversations = List<ConversationSummary>.unmodifiable(updated);
    _syncBadge();
    _safeNotify();
  }

  void updateProductStatusLocal({
    required String conversationId,
    required String productStatus,
  }) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;
    final updated = List<ConversationSummary>.from(_conversations);
    updated[index] = updated[index].copyWith(
      productStatus: productStatus.toUpperCase(),
    );
    _conversations = List<ConversationSummary>.unmodifiable(updated);
    _safeNotify();
  }

  void upsertConversation(ConversationSummary summary) {
    final updated = List<ConversationSummary>.from(_conversations);
    final index = updated.indexWhere((c) => c.id == summary.id);
    if (index != -1) {
      updated[index] = summary;
    } else {
      updated.insert(0, summary);
    }
    _conversations = List<ConversationSummary>.unmodifiable(updated);
    _syncBadge();
    _safeNotify();
  }

  void _handleWsEvent(WsEvent event) {
    if (_disposed) return;
    if (event.event != 'message.new') return;

    final conversationId = event.data['conversation_id']?.toString() ?? '';
    final msgRaw = event.data['message'];
    if (conversationId.isEmpty || msgRaw is! Map) return;

    final msgMap = Map<String, dynamic>.from(msgRaw);
    final text = (msgMap['text'] ?? '').toString();
    final senderId = (msgMap['sender_id'] ?? '').toString();
    final createdAt =
        DateTime.tryParse(msgMap['created_at']?.toString() ?? '')?.toLocal() ??
        DateTime.now();

    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) {
      if (_activeUserId != null && !_isLoading) {
        unawaited(loadConversations(refresh: true));
      }
      return;
    }

    final isFromSelf = _activeUserId != null && senderId == _activeUserId;
    final isViewingRoom = _activeConversationId == conversationId;
    updateLastMessageLocal(
      conversationId: conversationId,
      text: text,
      createdAt: createdAt,
      incrementUnread: !isFromSelf && !isViewingRoom,
    );
  }

  void _syncBadge() {
    _badgeProvider?.setUnreadChatCount(totalUnreadCount);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_socketSub?.cancel());
    super.dispose();
  }
}
