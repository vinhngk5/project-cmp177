import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/chat_models.dart';

/// Kết quả danh sách tin nhắn có phân trang ngược theo con trỏ.
class MessagePage {
  const MessagePage({
    required this.items,
    this.nextCursor,
    this.hasMore = false,
  });

  final List<ChatMessage> items;
  final String? nextCursor;
  final bool hasMore;
}

/// Kết quả danh sách hội thoại có phân trang theo số trang.
class ConversationPage {
  const ConversationPage({
    required this.items,
    this.meta = const PaginationMeta(),
  });

  final List<ConversationSummary> items;
  final PaginationMeta meta;
}

/// Lớp gọi các REST API liên quan đến hội thoại và tin nhắn.
class ChatRepository {
  ChatRepository({required this._apiClient});

  final ApiClient _apiClient;

  Future<ConversationPage> getConversations({
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get<List<ConversationSummary>>(
      '/conversations',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is! List) return const <ConversationSummary>[];
        return json
            .whereType<Map>()
            .map(
              (item) => ConversationSummary.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false);
      },
    );
    return ConversationPage(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  Future<ConversationRef> createOrFindConversation(String productId) async {
    final response = await _apiClient.post<ConversationRef>(
      '/conversations',
      data: <String, dynamic>{'product_id': productId},
      fromJson: (json) =>
          ConversationRef.fromJson(Map<String, dynamic>.from(json as Map)),
    );
    return response.data;
  }

  Future<MessagePage> getMessages(
    String conversationId, {
    int limit = 30,
    String? before,
  }) async {
    final query = <String, dynamic>{'limit': limit};
    if (before != null && before.trim().isNotEmpty) {
      query['before'] = before.trim();
    }
    final response = await _apiClient.get<List<ChatMessage>>(
      '/conversations/$conversationId/messages',
      queryParameters: query,
      fromJson: (json) {
        if (json is! List) return const <ChatMessage>[];
        return json
            .whereType<Map>()
            .map(
              (item) => ChatMessage.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );
    final nextCursorRaw = response.meta['next_cursor'];
    final nextCursor =
        (nextCursorRaw != null && nextCursorRaw.toString().trim().isNotEmpty)
        ? nextCursorRaw.toString().trim()
        : null;
    final hasMore = response.meta['has_more'] == true;
    return MessagePage(
      items: response.data,
      nextCursor: nextCursor,
      hasMore: hasMore,
    );
  }

  Future<ReadReceipt> markRead(String conversationId) async {
    final response = await _apiClient.post<ReadReceipt>(
      '/conversations/$conversationId/read',
      fromJson: (json) =>
          ReadReceipt.fromJson(Map<String, dynamic>.from(json as Map)),
    );
    return response.data;
  }
}
