DateTime? _parseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

/// Một bản ghi yêu cầu xác nhận giao dịch (`GET /me/purchase-confirmations`).
class PurchaseConfirmationItem {
  const PurchaseConfirmationItem({
    required this.id,
    required this.productId,
    required this.productTitle,
    required this.conversationId,
    required this.buyerId,
    required this.buyerDisplayName,
    required this.sellerId,
    required this.sellerDisplayName,
    required this.status,
    this.hasReview = false,
    required this.createdAt,
    this.decidedAt,
  });

  final String id;
  final String productId;
  final String productTitle;
  final String conversationId;
  final String buyerId;
  final String buyerDisplayName;
  final String sellerId;
  final String sellerDisplayName;
  final String status;
  final bool hasReview;
  final DateTime createdAt;
  final DateTime? decidedAt;

  bool get isPending => status.trim().toUpperCase() == 'PENDING';
  bool get isCompleted => status.trim().toUpperCase() == 'COMPLETED';
  bool get isRejected => status.trim().toUpperCase() == 'REJECTED';

  PurchaseConfirmationItem copyWith({
    String? status,
    bool? hasReview,
    DateTime? decidedAt,
  }) {
    return PurchaseConfirmationItem(
      id: id,
      productId: productId,
      productTitle: productTitle,
      conversationId: conversationId,
      buyerId: buyerId,
      buyerDisplayName: buyerDisplayName,
      sellerId: sellerId,
      sellerDisplayName: sellerDisplayName,
      status: status ?? this.status,
      hasReview: hasReview ?? this.hasReview,
      createdAt: createdAt,
      decidedAt: decidedAt ?? this.decidedAt,
    );
  }

  factory PurchaseConfirmationItem.fromJson(Map<String, dynamic> json) {
    return PurchaseConfirmationItem(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      productTitle: (json['product_title'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      buyerId: (json['buyer_id'] ?? '').toString(),
      buyerDisplayName: (json['buyer_display_name'] ?? '').toString(),
      sellerId: (json['seller_id'] ?? '').toString(),
      sellerDisplayName: (json['seller_display_name'] ?? '').toString(),
      status: (json['status'] ?? 'PENDING').toString().toUpperCase(),
      hasReview: json['has_review'] == true,
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
      decidedAt: _parseDateTime(json['decided_at']),
    );
  }
}

/// Phản hồi sau khi người mua gửi yêu cầu xác nhận mua hàng.
class PurchaseConfirmationCreated {
  const PurchaseConfirmationCreated({
    required this.id,
    required this.productId,
    required this.conversationId,
    required this.buyerId,
    required this.sellerId,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String productId;
  final String conversationId;
  final String buyerId;
  final String sellerId;
  final String status;
  final DateTime createdAt;

  factory PurchaseConfirmationCreated.fromJson(Map<String, dynamic> json) {
    return PurchaseConfirmationCreated(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      buyerId: (json['buyer_id'] ?? '').toString(),
      sellerId: (json['seller_id'] ?? '').toString(),
      status: (json['status'] ?? 'PENDING').toString().toUpperCase(),
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
    );
  }
}

/// Phản hồi sau khi người bán xác nhận hoặc từ chối giao dịch.
class PurchaseDecisionResult {
  const PurchaseDecisionResult({
    required this.id,
    required this.status,
    required this.productId,
    required this.productStatus,
    required this.decidedAt,
  });

  final String id;
  final String status;
  final String productId;
  final String productStatus;
  final DateTime decidedAt;

  factory PurchaseDecisionResult.fromJson(Map<String, dynamic> json) {
    return PurchaseDecisionResult(
      id: (json['id'] ?? '').toString(),
      status: (json['status'] ?? '').toString().toUpperCase(),
      productId: (json['product_id'] ?? '').toString(),
      productStatus: (json['product_status'] ?? '').toString().toUpperCase(),
      decidedAt: _parseDateTime(json['decided_at']) ?? DateTime.now(),
    );
  }
}

/// Tóm tắt người bán trong mục chờ đánh giá.
class PendingReviewSellerSummary {
  const PendingReviewSellerSummary({
    required this.id,
    required this.displayName,
  });

  final String id;
  final String displayName;

  factory PendingReviewSellerSummary.fromJson(Map<String, dynamic> json) {
    return PendingReviewSellerSummary(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
    );
  }
}

/// Một giao dịch đã hoàn tất nhưng chưa được người mua đánh giá.
class PendingReviewItem {
  const PendingReviewItem({
    required this.confirmationId,
    required this.productId,
    required this.productTitle,
    required this.seller,
    required this.completedAt,
    this.canReview = true,
  });

  final String confirmationId;
  final String productId;
  final String productTitle;
  final PendingReviewSellerSummary seller;
  final DateTime completedAt;
  final bool canReview;

  factory PendingReviewItem.fromJson(Map<String, dynamic> json) {
    final sellerMap = json['seller'] is Map
        ? Map<String, dynamic>.from(json['seller'] as Map)
        : const <String, dynamic>{};
    return PendingReviewItem(
      confirmationId: (json['confirmation_id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      productTitle: (json['product_title'] ?? '').toString(),
      seller: PendingReviewSellerSummary.fromJson(sellerMap),
      completedAt: _parseDateTime(json['completed_at']) ?? DateTime.now(),
      canReview: json['can_review'] != false,
    );
  }
}

/// Phản hồi sau khi người mua gửi đánh giá thành công.
class ReviewCreated {
  const ReviewCreated({
    required this.id,
    required this.confirmationId,
    required this.sellerId,
    required this.buyerId,
    required this.rating,
    this.comment,
    required this.createdAt,
  });

  final String id;
  final String confirmationId;
  final String sellerId;
  final String buyerId;
  final int rating;
  final String? comment;
  final DateTime createdAt;

  factory ReviewCreated.fromJson(Map<String, dynamic> json) {
    final rawComment = json['comment']?.toString().trim();
    return ReviewCreated(
      id: (json['id'] ?? '').toString(),
      confirmationId: (json['confirmation_id'] ?? '').toString(),
      sellerId: (json['seller_id'] ?? '').toString(),
      buyerId: (json['buyer_id'] ?? '').toString(),
      rating: _parseInt(json['rating'], fallback: 5),
      comment: (rawComment != null && rawComment.isNotEmpty) ? rawComment : null,
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now(),
    );
  }
}
