import 'dart:convert';

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

String? _nullableString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _parseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

/// Thông tin rút gọn của người đối thoại trong một cuộc trò chuyện.
class ChatParticipantSummary {
  const ChatParticipantSummary({
    required this.id,
    required this.displayName,
  });

  final String id;
  final String displayName;

  factory ChatParticipantSummary.fromJson(Map<String, dynamic> json) {
    return ChatParticipantSummary(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'display_name': displayName,
  };
}

/// Bản xem trước tin nhắn gần nhất trong danh sách hội thoại.
class LastMessagePreview {
  const LastMessagePreview({
    required this.text,
    required this.createdAt,
  });

  final String text;
  final DateTime createdAt;

  factory LastMessagePreview.fromJson(Map<String, dynamic> json) {
    return LastMessagePreview(
      text: (json['text'] ?? '').toString(),
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'text': text,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

/// Một dòng hội thoại trong danh sách tin nhắn.
class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.productId,
    required this.productTitle,
    required this.otherParticipant,
    this.lastMessage,
    this.unreadCount = 0,
    this.productCoverImageUrl,
    this.productPriceVnd = 0,
    this.productStatus = 'AVAILABLE',
    this.buyerId,
    this.sellerId,
  });

  final String id;
  final String productId;
  final String productTitle;
  final ChatParticipantSummary otherParticipant;
  final LastMessagePreview? lastMessage;
  final int unreadCount;
  final String? productCoverImageUrl;
  final int productPriceVnd;
  final String productStatus;
  final String? buyerId;
  final String? sellerId;

  bool get isProductAvailable =>
      productStatus.trim().toUpperCase() == 'AVAILABLE';
  bool get isProductSold => productStatus.trim().toUpperCase() == 'SOLD';

  bool isBuyer(String? userId) =>
      userId != null && userId.isNotEmpty && buyerId == userId;

  bool isSeller(String? userId) =>
      userId != null && userId.isNotEmpty && sellerId == userId;

  ConversationSummary copyWith({
    String? productTitle,
    ChatParticipantSummary? otherParticipant,
    LastMessagePreview? lastMessage,
    bool clearLastMessage = false,
    int? unreadCount,
    String? productCoverImageUrl,
    int? productPriceVnd,
    String? productStatus,
    String? buyerId,
    String? sellerId,
  }) {
    return ConversationSummary(
      id: id,
      productId: productId,
      productTitle: productTitle ?? this.productTitle,
      otherParticipant: otherParticipant ?? this.otherParticipant,
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
      unreadCount: unreadCount ?? this.unreadCount,
      productCoverImageUrl: productCoverImageUrl ?? this.productCoverImageUrl,
      productPriceVnd: productPriceVnd ?? this.productPriceVnd,
      productStatus: productStatus ?? this.productStatus,
      buyerId: buyerId ?? this.buyerId,
      sellerId: sellerId ?? this.sellerId,
    );
  }

  factory ConversationSummary.fromJson(Map<String, dynamic> json) {
    final otherMap = json['other_participant'] is Map
        ? Map<String, dynamic>.from(json['other_participant'] as Map)
        : const <String, dynamic>{};
    final lastMsgRaw = json['last_message'];
    return ConversationSummary(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      productTitle: (json['product_title'] ?? '').toString(),
      otherParticipant: ChatParticipantSummary.fromJson(otherMap),
      lastMessage: lastMsgRaw is Map
          ? LastMessagePreview.fromJson(Map<String, dynamic>.from(lastMsgRaw))
          : null,
      unreadCount: _parseInt(json['unread_count']),
      productCoverImageUrl: _nullableString(json['product_cover_image_url']),
      productPriceVnd: _parseInt(json['product_price_vnd']),
      productStatus: (json['product_status'] ?? 'AVAILABLE')
          .toString()
          .toUpperCase(),
      buyerId: _nullableString(json['buyer_id']),
      sellerId: _nullableString(json['seller_id']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'product_id': productId,
    'product_title': productTitle,
    'other_participant': otherParticipant.toJson(),
    'last_message': lastMessage?.toJson(),
    'unread_count': unreadCount,
    'product_cover_image_url': productCoverImageUrl,
    'product_price_vnd': productPriceVnd,
    'product_status': productStatus,
    'buyer_id': buyerId,
    'seller_id': sellerId,
  };
}

/// Tham chiếu hội thoại vừa tạo hoặc vừa tìm thấy, kèm thông tin sản phẩm tùy chọn khi điều hướng.
class ConversationRef {
  const ConversationRef({
    required this.id,
    required this.productId,
    required this.buyerId,
    required this.sellerId,
    this.createdAt,
    this.isNew = false,
    this.productTitle,
    this.productPriceVnd,
    this.productCoverImageUrl,
    this.productStatus,
    this.otherParticipantId,
    this.otherParticipantName,
  });

  final String id;
  final String productId;
  final String buyerId;
  final String sellerId;
  final DateTime? createdAt;
  final bool isNew;
  final String? productTitle;
  final int? productPriceVnd;
  final String? productCoverImageUrl;
  final String? productStatus;
  final String? otherParticipantId;
  final String? otherParticipantName;

  ConversationSummary toSummary({required String? currentUserId}) {
    final isCurrentBuyer =
        currentUserId != null &&
        currentUserId.isNotEmpty &&
        currentUserId == buyerId;
    final resolvedOtherId =
        otherParticipantId ?? (isCurrentBuyer ? sellerId : buyerId);
    final resolvedOtherName = (otherParticipantName ?? '').trim().isNotEmpty
        ? otherParticipantName!.trim()
        : (isCurrentBuyer ? 'Người bán' : 'Người mua');

    return ConversationSummary(
      id: id,
      productId: productId,
      productTitle: productTitle ?? '',
      otherParticipant: ChatParticipantSummary(
        id: resolvedOtherId,
        displayName: resolvedOtherName,
      ),
      productCoverImageUrl: productCoverImageUrl,
      productPriceVnd: productPriceVnd ?? 0,
      productStatus: (productStatus ?? 'AVAILABLE').toUpperCase(),
      buyerId: buyerId,
      sellerId: sellerId,
    );
  }

  ConversationRef copyWith({
    String? productTitle,
    int? productPriceVnd,
    String? productCoverImageUrl,
    String? productStatus,
    String? otherParticipantId,
    String? otherParticipantName,
  }) {
    return ConversationRef(
      id: id,
      productId: productId,
      buyerId: buyerId,
      sellerId: sellerId,
      createdAt: createdAt,
      isNew: isNew,
      productTitle: productTitle ?? this.productTitle,
      productPriceVnd: productPriceVnd ?? this.productPriceVnd,
      productCoverImageUrl: productCoverImageUrl ?? this.productCoverImageUrl,
      productStatus: productStatus ?? this.productStatus,
      otherParticipantId: otherParticipantId ?? this.otherParticipantId,
      otherParticipantName: otherParticipantName ?? this.otherParticipantName,
    );
  }

  factory ConversationRef.fromJson(Map<String, dynamic> json) {
    return ConversationRef(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      buyerId: (json['buyer_id'] ?? '').toString(),
      sellerId: (json['seller_id'] ?? '').toString(),
      createdAt: _parseDateTime(json['created_at']),
      isNew: json['is_new'] == true,
      productTitle: _nullableString(json['product_title']),
      productPriceVnd: json['product_price_vnd'] == null
          ? null
          : _parseInt(json['product_price_vnd']),
      productCoverImageUrl: _nullableString(json['product_cover_image_url']),
      productStatus: _nullableString(json['product_status'])?.toUpperCase(),
      otherParticipantId: _nullableString(json['other_participant_id']),
      otherParticipantName: _nullableString(json['other_participant_name']),
    );
  }
}

/// Trạng thái gửi/nhận cục bộ của một tin nhắn trong phòng chat.
enum MessageDeliveryStatus {
  sending,
  sent,
  read,
  failed,
}

/// Một tin nhắn trong hội thoại.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    this.type = 'TEXT',
    required this.text,
    required this.clientMessageId,
    required this.createdAt,
    this.readAt,
    this.deliveryStatus = MessageDeliveryStatus.sent,
    this.errorMessage,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String type;
  final String text;
  final String clientMessageId;
  final DateTime createdAt;
  final DateTime? readAt;
  final MessageDeliveryStatus deliveryStatus;
  final String? errorMessage;

  bool get isRead => readAt != null || deliveryStatus == MessageDeliveryStatus.read;

  ChatMessage copyWith({
    String? id,
    String? text,
    DateTime? createdAt,
    DateTime? readAt,
    MessageDeliveryStatus? deliveryStatus,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      conversationId: conversationId,
      senderId: senderId,
      type: type,
      text: text ?? this.text,
      clientMessageId: clientMessageId,
      createdAt: createdAt ?? this.createdAt,
      readAt: readAt ?? this.readAt,
      deliveryStatus: deliveryStatus ?? this.deliveryStatus,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final readAt = _parseDateTime(json['read_at']);
    final id = (json['id'] ?? '').toString();
    final clientMessageId = (json['client_message_id'] ?? id).toString();
    return ChatMessage(
      id: id,
      conversationId: (json['conversation_id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      type: (json['type'] ?? 'TEXT').toString().toUpperCase(),
      text: (json['text'] ?? '').toString(),
      clientMessageId: clientMessageId,
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
      readAt: readAt,
      deliveryStatus: readAt != null
          ? MessageDeliveryStatus.read
          : MessageDeliveryStatus.sent,
    );
  }
}

/// Kết quả phản hồi sau khi đánh dấu hội thoại đã đọc.
class ReadReceipt {
  const ReadReceipt({
    required this.conversationId,
    required this.unreadCount,
    required this.lastReadAt,
  });

  final String conversationId;
  final int unreadCount;
  final DateTime lastReadAt;

  factory ReadReceipt.fromJson(Map<String, dynamic> json) {
    return ReadReceipt(
      conversationId: (json['conversation_id'] ?? '').toString(),
      unreadCount: _parseInt(json['unread_count']),
      lastReadAt: _parseDateTime(json['last_read_at']) ?? DateTime.now(),
    );
  }
}

/// Gói sự kiện JSON truyền qua kênh WebSocket trò chuyện.
class WsEvent {
  const WsEvent({
    required this.event,
    this.data = const <String, dynamic>{},
  });

  final String event;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'event': event,
    'data': data,
  };

  String toJsonString() => jsonEncode(toJson());

  static WsEvent? tryParse(dynamic raw) {
    Map<String, dynamic>? map;
    if (raw is String) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        return null;
      }
    } else if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    }
    if (map == null) return null;

    final eventName = map['event']?.toString().trim() ?? '';
    if (eventName.isEmpty) return null;

    final rawData = map['data'];
    final dataMap = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : const <String, dynamic>{};

    return WsEvent(event: eventName, data: dataMap);
  }
}
