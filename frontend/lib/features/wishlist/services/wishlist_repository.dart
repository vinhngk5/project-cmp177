import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/wishlist_models.dart';

/// Lớp gọi API quản lý danh sách sản phẩm yêu thích của người dùng hiện tại.
class WishlistRepository {
  WishlistRepository({required this.apiClient});

  final ApiClient apiClient;

  /// Lấy danh sách yêu thích phân trang (`GET /me/wishlist`).
  Future<WishlistPageResult> getWishlist({
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await apiClient.get<List<WishlistItem>>(
      '/me/wishlist',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is! List) return const <WishlistItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => WishlistItem.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );
    return WishlistPageResult(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  /// Thêm sản phẩm vào yêu thích (idempotent).
  Future<WishlistToggleResult> addFavorite(String productId) async {
    final response = await apiClient.put<WishlistToggleResult>(
      '/me/wishlist/$productId',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return WishlistToggleResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Bỏ sản phẩm khỏi yêu thích (idempotent).
  Future<WishlistToggleResult> removeFavorite(String productId) async {
    final response = await apiClient.delete<WishlistToggleResult>(
      '/me/wishlist/$productId',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return WishlistToggleResult.fromJson(map);
      },
    );
    return response.data;
  }
}
