import '../../products/models/product_models.dart';

/// Một sản phẩm trong danh sách yêu thích (`GET /me/wishlist`).
class WishlistItem {
  const WishlistItem({
    required this.productId,
    required this.title,
    required this.priceVnd,
    this.productStatus = 'AVAILABLE',
    this.coverImageUrl,
    this.savedAt,
  });

  final String productId;
  final String title;
  final int priceVnd;
  final String productStatus;
  final String? coverImageUrl;
  final DateTime? savedAt;

  bool get isAvailable => productStatus.trim().toUpperCase() == 'AVAILABLE';
  bool get isFree => priceVnd == 0;

  factory WishlistItem.fromJson(Map<String, dynamic> json) {
    final rawPrice = json['price_vnd'];
    final priceVnd = rawPrice is int
        ? rawPrice
        : rawPrice is num
        ? rawPrice.round()
        : int.tryParse(rawPrice?.toString() ?? '') ?? 0;

    final rawUrl = json['cover_image_url']?.toString().trim();
    final rawSavedAt = json['saved_at']?.toString().trim();

    return WishlistItem(
      productId: (json['product_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: priceVnd,
      productStatus: (json['product_status'] ?? 'AVAILABLE')
          .toString()
          .toUpperCase(),
      coverImageUrl: (rawUrl != null && rawUrl.isNotEmpty) ? rawUrl : null,
      savedAt: (rawSavedAt != null && rawSavedAt.isNotEmpty)
          ? DateTime.tryParse(rawSavedAt)?.toUtc()
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'product_id': productId,
    'title': title,
    'price_vnd': priceVnd,
    'product_status': productStatus,
    'cover_image_url': coverImageUrl,
    if (savedAt != null) 'saved_at': savedAt!.toUtc().toIso8601String(),
  };

  /// Tạo bản tóm tắt nhanh từ thẻ sản phẩm khi thêm yêu thích lạc quan.
  factory WishlistItem.fromProductListItem(ProductListItem item) {
    return WishlistItem(
      productId: item.id,
      title: item.title,
      priceVnd: item.priceVnd,
      productStatus: item.status,
      coverImageUrl: item.coverImageUrl,
      savedAt: DateTime.now().toUtc(),
    );
  }

  /// Tạo bản tóm tắt nhanh từ chi tiết sản phẩm khi thêm yêu thích lạc quan.
  factory WishlistItem.fromProductDetail(ProductDetail detail) {
    return WishlistItem(
      productId: detail.id,
      title: detail.title,
      priceVnd: detail.priceVnd,
      productStatus: detail.status,
      coverImageUrl: detail.coverImageUrl,
      savedAt: DateTime.now().toUtc(),
    );
  }
}

/// Kết quả phân trang danh sách yêu thích.
class WishlistPageResult {
  const WishlistPageResult({
    required this.items,
    required this.meta,
  });

  final List<WishlistItem> items;
  final PaginationMeta meta;
}

/// Kết quả sau khi thêm hoặc bỏ yêu thích một sản phẩm.
class WishlistToggleResult {
  const WishlistToggleResult({
    required this.productId,
    required this.isFavorite,
    this.createdAt,
  });

  final String productId;
  final bool isFavorite;
  final DateTime? createdAt;

  factory WishlistToggleResult.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at']?.toString().trim();
    return WishlistToggleResult(
      productId: (json['product_id'] ?? '').toString(),
      isFavorite: json['is_favorite'] == true,
      createdAt: (rawCreatedAt != null && rawCreatedAt.isNotEmpty)
          ? DateTime.tryParse(rawCreatedAt)?.toUtc()
          : null,
    );
  }
}
