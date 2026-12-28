import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/transaction_models.dart';

/// Kết quả danh sách giao dịch chờ đánh giá có phân trang.
class PendingReviewPage {
  const PendingReviewPage({
    required this.items,
    this.meta = const PaginationMeta(),
  });

  final List<PendingReviewItem> items;
  final PaginationMeta meta;
}

/// Kết quả danh sách yêu cầu xác nhận giao dịch có phân trang.
class PurchaseConfirmationPage {
  const PurchaseConfirmationPage({
    required this.items,
    this.meta = const PaginationMeta(),
  });

  final List<PurchaseConfirmationItem> items;
  final PaginationMeta meta;
}

/// Lớp gọi các REST API cho luồng xác nhận giao dịch và đánh giá người bán.
class TransactionRepository {
  TransactionRepository({required this._apiClient});

  final ApiClient _apiClient;

  Future<PurchaseConfirmationPage> getMyPurchaseConfirmations({
    String? conversationId,
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
    };
    if (conversationId != null && conversationId.trim().isNotEmpty) {
      query['conversation_id'] = conversationId.trim();
    }
    if (status != null && status.trim().isNotEmpty) {
      query['status'] = status.trim().toUpperCase();
    }

    final response = await _apiClient.get<List<PurchaseConfirmationItem>>(
      '/me/purchase-confirmations',
      queryParameters: query,
      fromJson: (json) {
        if (json is! List) return const <PurchaseConfirmationItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => PurchaseConfirmationItem.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false);
      },
    );

    return PurchaseConfirmationPage(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  Future<PurchaseConfirmationCreated> createPurchaseConfirmation({
    required String productId,
    required String conversationId,
    String? buyerNote,
  }) async {
    final trimmedNote = buyerNote?.trim();
    final response = await _apiClient.post<PurchaseConfirmationCreated>(
      '/products/$productId/purchase-confirmations',
      data: <String, dynamic>{
        'conversation_id': conversationId,
        if (trimmedNote != null && trimmedNote.isNotEmpty)
          'buyer_note': trimmedNote,
      },
      fromJson: (json) => PurchaseConfirmationCreated.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  Future<PurchaseDecisionResult> decidePurchaseConfirmation({
    required String confirmationId,
    required String decision,
    String? note,
  }) async {
    final trimmedNote = note?.trim();
    final response = await _apiClient.post<PurchaseDecisionResult>(
      '/purchase-confirmations/$confirmationId/decision',
      data: <String, dynamic>{
        'decision': decision.trim().toUpperCase(),
        if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
      },
      fromJson: (json) => PurchaseDecisionResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  Future<PendingReviewPage> getPendingReviews({
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get<List<PendingReviewItem>>(
      '/me/pending-reviews',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is! List) return const <PendingReviewItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => PendingReviewItem.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false);
      },
    );
    return PendingReviewPage(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  Future<ReviewCreated> createReview({
    required String confirmationId,
    required int rating,
    String? comment,
  }) async {
    final trimmedComment = comment?.trim();
    final response = await _apiClient.post<ReviewCreated>(
      '/purchase-confirmations/$confirmationId/review',
      data: <String, dynamic>{
        'rating': rating,
        if (trimmedComment != null && trimmedComment.isNotEmpty)
          'comment': trimmedComment,
      },
      fromJson: (json) =>
          ReviewCreated.fromJson(Map<String, dynamic>.from(json as Map)),
    );
    return response.data;
  }
}
