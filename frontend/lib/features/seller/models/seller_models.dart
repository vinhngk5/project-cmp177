import '../../products/models/product_models.dart';

/// Mô tả một tùy chọn tình trạng sản phẩm khi đăng hoặc sửa tin.
class ProductConditionOption {
  const ProductConditionOption({
    required this.value,
    required this.label,
    required this.description,
  });

  final String value;
  final String label;
  final String description;

  static const List<ProductConditionOption> all = <ProductConditionOption>[
    ProductConditionOption(
      value: 'NEW',
      label: 'Mới',
      description: 'Chưa sử dụng, còn nguyên tem hoặc hộp ban đầu.',
    ),
    ProductConditionOption(
      value: 'LIKE_NEW',
      label: 'Như mới',
      description: 'Gần như không có vết xước, hoạt động hoàn hảo.',
    ),
    ProductConditionOption(
      value: 'GOOD',
      label: 'Tốt',
      description: 'Đã dùng ít, ngoại hình đẹp và đầy đủ chức năng.',
    ),
    ProductConditionOption(
      value: 'FAIR',
      label: 'Khá',
      description: 'Có dấu hiệu sử dụng rõ nhưng vẫn dùng ổn định.',
    ),
    ProductConditionOption(
      value: 'POOR',
      label: 'Cũ / có lỗi',
      description: 'Có hư hỏng nhỏ, cần nêu rõ trong phần mô tả.',
    ),
  ];

  static ProductConditionOption byValue(String value) {
    final upper = value.trim().toUpperCase();
    return all.firstWhere(
      (item) => item.value == upper,
      orElse: () => all[2],
    );
  }
}

/// Một dòng tin đăng trong màn hình Quản lý tin của tôi (`GET /users/me/products`).
class MyProductItem {
  const MyProductItem({
    required this.id,
    required this.title,
    required this.priceVnd,
    required this.status,
    this.coverImageUrl,
    this.updatedAt,
  });

  final String id;
  final String title;
  final int priceVnd;
  final String status;
  final String? coverImageUrl;
  final DateTime? updatedAt;

  bool get isAvailable => status.trim().toUpperCase() == 'AVAILABLE';
  bool get isHidden => status.trim().toUpperCase() == 'HIDDEN';
  bool get isSold => status.trim().toUpperCase() == 'SOLD';
  bool get isBlocked => status.trim().toUpperCase() == 'BLOCKED';
  bool get isFree => priceVnd == 0;

  factory MyProductItem.fromJson(Map<String, dynamic> json) {
    return MyProductItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      coverImageUrl: _nullableString(json['cover_image_url']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'price_vnd': priceVnd,
    'status': status,
    'cover_image_url': coverImageUrl,
    if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
  };

  MyProductItem copyWith({
    String? id,
    String? title,
    int? priceVnd,
    String? status,
    String? coverImageUrl,
    DateTime? updatedAt,
  }) {
    return MyProductItem(
      id: id ?? this.id,
      title: title ?? this.title,
      priceVnd: priceVnd ?? this.priceVnd,
      status: status ?? this.status,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Kết quả phân trang cho danh sách tin của tôi.
class MyProductsPageResult {
  const MyProductsPageResult({
    required this.items,
    required this.meta,
  });

  final List<MyProductItem> items;
  final PaginationMeta meta;
}

/// Dữ liệu gửi lên khi tạo mới tin đăng (`POST /products`).
class ProductCreatePayload {
  const ProductCreatePayload({
    required this.title,
    required this.description,
    required this.priceVnd,
    required this.categoryId,
    required this.condition,
    required this.area,
    required this.negotiable,
    required this.imageIds,
  });

  final String title;
  final String description;
  final int priceVnd;
  final String categoryId;
  final String condition;
  final String area;
  final bool negotiable;
  final List<String> imageIds;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title.trim(),
    'description': description.trim(),
    'price_vnd': priceVnd,
    'category_id': categoryId.trim(),
    'condition': condition.trim().toUpperCase(),
    'area': area.trim(),
    'negotiable': negotiable,
    'image_ids': imageIds,
  };
}

/// Dữ liệu gửi lên khi chỉnh sửa từng phần tin đăng (`PATCH /products/{id}`).
class ProductUpdatePayload {
  const ProductUpdatePayload({
    this.title,
    this.description,
    this.priceVnd,
    this.categoryId,
    this.condition,
    this.area,
    this.negotiable,
    this.imageIds,
  });

  final String? title;
  final String? description;
  final int? priceVnd;
  final String? categoryId;
  final String? condition;
  final String? area;
  final bool? negotiable;
  final List<String>? imageIds;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (title != null) 'title': title!.trim(),
    if (description != null) 'description': description!.trim(),
    if (priceVnd != null) 'price_vnd': priceVnd,
    if (categoryId != null) 'category_id': categoryId!.trim(),
    if (condition != null) 'condition': condition!.trim().toUpperCase(),
    if (area != null) 'area': area!.trim(),
    if (negotiable != null) 'negotiable': negotiable,
    if (imageIds != null) 'image_ids': imageIds,
  };
}

/// Kết quả trả về sau khi tạo hoặc cập nhật tin đăng.
class ProductWriteResult {
  const ProductWriteResult({
    required this.id,
    required this.title,
    required this.priceVnd,
    required this.status,
    this.timestamp,
  });

  final String id;
  final String title;
  final int priceVnd;
  final String status;
  final DateTime? timestamp;

  factory ProductWriteResult.fromJson(Map<String, dynamic> json) {
    return ProductWriteResult(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      timestamp:
          _parseDateTime(json['updated_at']) ??
          _parseDateTime(json['created_at']),
    );
  }
}

/// Kết quả trả về khi thay đổi trạng thái tin đăng (ẩn, hiện lại, đã bán, xóa).
class ProductStatusResult {
  const ProductStatusResult({
    required this.id,
    required this.status,
    this.updatedAt,
  });

  final String id;
  final String status;
  final DateTime? updatedAt;

  factory ProductStatusResult.fromJson(Map<String, dynamic> json) {
    return ProductStatusResult(
      id: (json['id'] ?? '').toString(),
      status: (json['status'] ?? '').toString().toUpperCase(),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }
}

final RegExp _fileIdInUrlPattern = RegExp(r'/files/([^/?#]+)/content');

/// Trích xuất mã tệp (`file_id`) từ đường dẫn ảnh máy chủ (`/files/{id}/content`).
String? extractFileIdFromUrl(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final match = _fileIdInUrlPattern.firstMatch(url.trim());
  return match?.group(1);
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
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
