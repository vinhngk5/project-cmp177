import 'package:material_ui/material_ui.dart';

/// Ánh xạ `icon_key` từ máy chủ sang biểu tượng Material Icons Rounded đồng bộ.
IconData categoryIconForKey(String iconKey) {
  switch (iconKey.trim().toLowerCase()) {
    case 'book':
    case 'books':
      return Icons.menu_book_rounded;
    case 'devices':
      return Icons.devices_rounded;
    case 'school':
      return Icons.school_rounded;
    case 'home':
      return Icons.home_rounded;
    case 'checkroom':
      return Icons.checkroom_rounded;
    case 'pedal_bike':
      return Icons.pedal_bike_rounded;
    case 'sports_soccer':
      return Icons.sports_soccer_rounded;
    case 'category':
    default:
      return Icons.category_rounded;
  }
}

/// Thông tin phân trang chuẩn trả về từ các endpoint danh sách.
class PaginationMeta {
  const PaginationMeta({
    this.page = 1,
    this.pageSize = 20,
    this.totalItems = 0,
    this.totalPages = 1,
  });

  final int page;
  final int pageSize;
  final int totalItems;
  final int totalPages;

  bool get hasMore => page < totalPages;

  factory PaginationMeta.fromMap(Map<String, dynamic> map) {
    final page = _parseInt(map['page'], fallback: 1).clamp(1, 1 << 30);
    final pageSize = _parseInt(map['page_size'], fallback: 20).clamp(1, 100);
    final totalItems = _parseInt(map['total_items'], fallback: 0);
    final rawTotalPages = map['total_pages'];
    final computedTotalPages = totalItems <= 0
        ? 1
        : (totalItems / pageSize).ceil();
    final totalPages = rawTotalPages != null
        ? _parseInt(rawTotalPages, fallback: computedTotalPages)
        : computedTotalPages;

    return PaginationMeta(
      page: page,
      pageSize: pageSize,
      totalItems: totalItems < 0 ? 0 : totalItems,
      totalPages: totalPages < 1 ? 1 : totalPages,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'page': page,
    'page_size': pageSize,
    'total_items': totalItems,
    'total_pages': totalPages,
  };
}

/// Danh mục sản phẩm lấy từ `GET /categories`.
class CategoryItem {
  const CategoryItem({
    required this.id,
    required this.name,
    required this.iconKey,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String iconKey;
  final int sortOrder;

  IconData get icon => categoryIconForKey(iconKey);

  factory CategoryItem.fromJson(Map<String, dynamic> json) {
    return CategoryItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      iconKey: (json['icon_key'] ?? 'category').toString(),
      sortOrder: _parseInt(json['sort_order']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'icon_key': iconKey,
    'sort_order': sortOrder,
  };
}

/// Tóm tắt danh mục nhúng trong đối tượng sản phẩm.
class ProductCategorySummary {
  const ProductCategorySummary({
    required this.id,
    required this.name,
  });

  final String id;
  final String name;

  factory ProductCategorySummary.fromJson(Map<String, dynamic> json) {
    return ProductCategorySummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
  };
}

/// Tóm tắt người bán trong danh sách sản phẩm.
class ProductSellerSummary {
  const ProductSellerSummary({
    required this.id,
    required this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;

  factory ProductSellerSummary.fromJson(Map<String, dynamic> json) {
    return ProductSellerSummary(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      avatarUrl: _nullableString(json['avatar_url']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'display_name': displayName,
    'avatar_url': avatarUrl,
  };
}

/// Thông tin người bán đầy đủ trong chi tiết sản phẩm.
class ProductSellerDetail {
  const ProductSellerDetail({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.school,
    this.reviewAverage = 0,
    this.reviewCount = 0,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String? school;
  final double reviewAverage;
  final int reviewCount;

  factory ProductSellerDetail.fromJson(Map<String, dynamic> json) {
    return ProductSellerDetail(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      avatarUrl: _nullableString(json['avatar_url']),
      school: _nullableString(json['school']),
      reviewAverage: _parseDouble(json['review_average']),
      reviewCount: _parseInt(json['review_count']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'school': school,
    'review_average': reviewAverage,
    'review_count': reviewCount,
  };
}

/// Ảnh đính kèm trong chi tiết sản phẩm.
class ProductImageItem {
  const ProductImageItem({
    required this.id,
    required this.url,
    this.position = 0,
  });

  final String id;
  final String url;
  final int position;

  factory ProductImageItem.fromJson(Map<String, dynamic> json) {
    return ProductImageItem(
      id: (json['id'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      position: _parseInt(json['position']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'url': url,
    'position': position,
  };
}

/// Một dòng tin đăng trên lưới sản phẩm (`GET /products`).
class ProductListItem {
  const ProductListItem({
    required this.id,
    required this.title,
    required this.priceVnd,
    required this.condition,
    required this.category,
    this.coverImageUrl,
    this.area,
    required this.seller,
    this.status = 'AVAILABLE',
    this.createdAt,
  });

  final String id;
  final String title;
  final int priceVnd;
  final String condition;
  final ProductCategorySummary category;
  final String? coverImageUrl;
  final String? area;
  final ProductSellerSummary seller;
  final String status;
  final DateTime? createdAt;

  bool get isSold => status.trim().toUpperCase() == 'SOLD';
  bool get isAvailable => status.trim().toUpperCase() == 'AVAILABLE';
  bool get isFree => priceVnd == 0;

  factory ProductListItem.fromJson(Map<String, dynamic> json) {
    final categoryMap = json['category'] is Map
        ? Map<String, dynamic>.from(json['category'] as Map)
        : const <String, dynamic>{};
    final sellerMap = json['seller'] is Map
        ? Map<String, dynamic>.from(json['seller'] as Map)
        : const <String, dynamic>{};

    return ProductListItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      condition: (json['condition'] ?? '').toString().toUpperCase(),
      category: ProductCategorySummary.fromJson(categoryMap),
      coverImageUrl: _nullableString(json['cover_image_url']),
      area: _nullableString(json['area']),
      seller: ProductSellerSummary.fromJson(sellerMap),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      createdAt: _parseDateTime(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'price_vnd': priceVnd,
    'condition': condition,
    'category': category.toJson(),
    'cover_image_url': coverImageUrl,
    'area': area,
    'seller': seller.toJson(),
    'status': status,
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
  };
}

/// Thông tin đầy đủ của một sản phẩm (`GET /products/{id}`).
class ProductDetail {
  const ProductDetail({
    required this.id,
    required this.sellerId,
    required this.title,
    this.description = '',
    required this.priceVnd,
    this.negotiable = false,
    required this.condition,
    required this.category,
    this.area,
    this.images = const <ProductImageItem>[],
    this.status = 'AVAILABLE',
    required this.seller,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String sellerId;
  final String title;
  final String description;
  final int priceVnd;
  final bool negotiable;
  final String condition;
  final ProductCategorySummary category;
  final String? area;
  final List<ProductImageItem> images;
  final String status;
  final ProductSellerDetail seller;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isSold => status.trim().toUpperCase() == 'SOLD';
  bool get isAvailable => status.trim().toUpperCase() == 'AVAILABLE';
  bool get isFree => priceVnd == 0;

  String? get coverImageUrl => images.isNotEmpty ? images.first.url : null;

  factory ProductDetail.fromJson(Map<String, dynamic> json) {
    final categoryMap = json['category'] is Map
        ? Map<String, dynamic>.from(json['category'] as Map)
        : const <String, dynamic>{};
    final sellerMap = json['seller'] is Map
        ? Map<String, dynamic>.from(json['seller'] as Map)
        : const <String, dynamic>{};
    final rawImages = json['images'];
    final images = rawImages is List
        ? rawImages
              .whereType<Map>()
              .map(
                (item) => ProductImageItem.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList()
        : <ProductImageItem>[];
    images.sort((a, b) => a.position.compareTo(b.position));

    final seller = ProductSellerDetail.fromJson(sellerMap);
    final rawSellerId = (json['seller_id'] ?? '').toString();

    return ProductDetail(
      id: (json['id'] ?? '').toString(),
      sellerId: rawSellerId.isNotEmpty ? rawSellerId : seller.id,
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      negotiable: json['negotiable'] == true,
      condition: (json['condition'] ?? '').toString().toUpperCase(),
      category: ProductCategorySummary.fromJson(categoryMap),
      area: _nullableString(json['area']),
      images: List<ProductImageItem>.unmodifiable(images),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      seller: seller,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'seller_id': sellerId,
    'title': title,
    'description': description,
    'price_vnd': priceVnd,
    'negotiable': negotiable,
    'condition': condition,
    'category': category.toJson(),
    'area': area,
    'images': images.map((item) => item.toJson()).toList(growable: false),
    'status': status,
    'seller': seller.toJson(),
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
  };
}

/// Dữ liệu chia sẻ sản phẩm (`GET /products/{id}/share-metadata`).
class ShareMetadata {
  const ShareMetadata({
    required this.title,
    required this.priceText,
    required this.canonicalUrl,
    required this.availability,
  });

  final String title;
  final String priceText;
  final String canonicalUrl;
  final String availability;

  factory ShareMetadata.fromJson(Map<String, dynamic> json) {
    return ShareMetadata(
      title: (json['title'] ?? '').toString(),
      priceText: (json['price_text'] ?? '').toString(),
      canonicalUrl: (json['canonical_url'] ?? '').toString(),
      availability: (json['availability'] ?? 'AVAILABLE').toString().toUpperCase(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'price_text': priceText,
    'canonical_url': canonicalUrl,
    'availability': availability,
  };
}

/// Tùy chọn sắp xếp danh sách sản phẩm.
enum ProductSort {
  createdDesc('created_desc', 'Mới nhất'),
  priceAsc('price_asc', 'Giá thấp → cao'),
  priceDesc('price_desc', 'Giá cao → thấp');

  const ProductSort(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ProductSort fromApiValue(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'price_asc':
        return ProductSort.priceAsc;
      case 'price_desc':
        return ProductSort.priceDesc;
      case 'created_desc':
      default:
        return ProductSort.createdDesc;
    }
  }
}

/// Bộ lọc tìm kiếm sản phẩm trên Trang chủ và BottomSheet.
class ProductFilter {
  const ProductFilter({
    this.query = '',
    this.categoryId,
    this.condition,
    this.minPrice,
    this.maxPrice,
    this.sort = ProductSort.createdDesc,
  });

  static const int maxPriceLimitVnd = 100000000;
  static const int sliderMaxPriceVnd = 5000000;
  static const int maxQueryLength = 100;
  static const List<String> conditionValues = <String>[
    'NEW',
    'LIKE_NEW',
    'GOOD',
    'FAIR',
    'POOR',
  ];

  final String query;
  final String? categoryId;
  final String? condition;
  final int? minPrice;
  final int? maxPrice;
  final ProductSort sort;

  String get normalizedQuery => query.trim();

  /// Số lượng tiêu chí lọc nâng cao đang bật (không tính từ khóa tìm kiếm & sắp xếp).
  int get activeFilterCount {
    var count = 0;
    if (categoryId != null && categoryId!.trim().isNotEmpty) count++;
    if (condition != null && condition!.trim().isNotEmpty) count++;
    if (minPrice != null || maxPrice != null) count++;
    return count;
  }

  bool get hasActiveFilters => activeFilterCount > 0;

  bool get hasAnyCriteria => hasActiveFilters || normalizedQuery.isNotEmpty;

  ProductFilter copyWith({
    String? query,
    String? categoryId,
    bool clearCategory = false,
    String? condition,
    bool clearCondition = false,
    int? minPrice,
    bool clearMinPrice = false,
    int? maxPrice,
    bool clearMaxPrice = false,
    ProductSort? sort,
  }) {
    return ProductFilter(
      query: query ?? this.query,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      condition: clearCondition ? null : (condition ?? this.condition),
      minPrice: clearMinPrice ? null : (minPrice ?? this.minPrice),
      maxPrice: clearMaxPrice ? null : (maxPrice ?? this.maxPrice),
      sort: sort ?? this.sort,
    );
  }

  /// Trả về bản sao giữ nguyên từ khóa tìm kiếm và cách sắp xếp, xóa các bộ lọc còn lại.
  ProductFilter clearedFilters({bool keepQuery = true}) {
    return ProductFilter(
      query: keepQuery ? query : '',
      sort: sort,
    );
  }

  Map<String, dynamic> toQueryParameters({
    int page = 1,
    int pageSize = 20,
  }) {
    final params = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
      'sort': sort.apiValue,
    };
    if (normalizedQuery.isNotEmpty) {
      params['q'] = normalizedQuery.length > maxQueryLength
          ? normalizedQuery.substring(0, maxQueryLength)
          : normalizedQuery;
    }
    if (categoryId != null && categoryId!.trim().isNotEmpty) {
      params['category_id'] = categoryId!.trim();
    }
    if (condition != null && condition!.trim().isNotEmpty) {
      params['condition'] = condition!.trim().toUpperCase();
    }
    if (minPrice != null) {
      params['min_price'] = minPrice;
    }
    if (maxPrice != null) {
      params['max_price'] = maxPrice;
    }
    return params;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ProductFilter &&
        other.normalizedQuery == normalizedQuery &&
        other.categoryId == categoryId &&
        other.condition == condition &&
        other.minPrice == minPrice &&
        other.maxPrice == maxPrice &&
        other.sort == sort;
  }

  @override
  int get hashCode => Object.hash(
    normalizedQuery,
    categoryId,
    condition,
    minPrice,
    maxPrice,
    sort,
  );
}

/// Kết quả phân trang khi tải danh sách sản phẩm.
class ProductPageResult {
  const ProductPageResult({
    required this.items,
    required this.meta,
  });

  final List<ProductListItem> items;
  final PaginationMeta meta;
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _parseDouble(dynamic value, {double fallback = 0}) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

String? _nullableString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _parseDateTime(dynamic value) {
  final text = _nullableString(value);
  if (text == null) return null;
  return DateTime.tryParse(text)?.toUtc();
}
