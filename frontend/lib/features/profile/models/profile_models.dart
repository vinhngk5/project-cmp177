import '../../products/models/product_models.dart';

const String defaultSchoolDisclaimer = 'Thông tin do người dùng tự khai báo';

/// Hồ sơ cá nhân của người dùng đang đăng nhập (`GET /users/me`).
class MyProfile {
  const MyProfile({
    required this.id,
    required this.displayName,
    this.school,
    this.schoolDisclaimer = defaultSchoolDisclaimer,
    this.bio,
    this.defaultArea,
    this.avatarUrl,
    this.createdAt,
  });

  final String id;
  final String displayName;
  final String? school;
  final String schoolDisclaimer;
  final String? bio;
  final String? defaultArea;
  final String? avatarUrl;
  final DateTime? createdAt;

  factory MyProfile.fromJson(Map<String, dynamic> json) {
    final rawDisclaimer = _nullableString(json['school_disclaimer']);
    return MyProfile(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      school: _nullableString(json['school']),
      schoolDisclaimer: rawDisclaimer ?? defaultSchoolDisclaimer,
      bio: _nullableString(json['bio']),
      defaultArea: _nullableString(json['default_area']),
      avatarUrl: _nullableString(json['avatar_url']),
      createdAt: _parseDateTime(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'display_name': displayName,
    'school': school,
    'school_disclaimer': schoolDisclaimer,
    'bio': bio,
    'default_area': defaultArea,
    'avatar_url': avatarUrl,
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
  };

  MyProfile copyWith({
    String? id,
    String? displayName,
    String? school,
    bool clearSchool = false,
    String? schoolDisclaimer,
    String? bio,
    bool clearBio = false,
    String? defaultArea,
    bool clearDefaultArea = false,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    DateTime? createdAt,
  }) {
    return MyProfile(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      school: clearSchool ? null : (school ?? this.school),
      schoolDisclaimer: schoolDisclaimer ?? this.schoolDisclaimer,
      bio: clearBio ? null : (bio ?? this.bio),
      defaultArea: clearDefaultArea ? null : (defaultArea ?? this.defaultArea),
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Dữ liệu gửi lên khi cập nhật hồ sơ cá nhân (`PATCH /users/me`).
class UpdateMyProfilePayload {
  const UpdateMyProfilePayload({
    this.includeDisplayName = false,
    this.displayName,
    this.includeSchool = false,
    this.school,
    this.includeBio = false,
    this.bio,
    this.includeDefaultArea = false,
    this.defaultArea,
    this.includeAvatarFileId = false,
    this.avatarFileId,
  });

  final bool includeDisplayName;
  final String? displayName;
  final bool includeSchool;
  final String? school;
  final bool includeBio;
  final String? bio;
  final bool includeDefaultArea;
  final String? defaultArea;
  final bool includeAvatarFileId;
  final String? avatarFileId;

  bool get hasChanges =>
      includeDisplayName ||
      includeSchool ||
      includeBio ||
      includeDefaultArea ||
      includeAvatarFileId;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (includeDisplayName) {
      map['display_name'] = displayName?.trim();
    }
    if (includeSchool) {
      final value = school?.trim();
      map['school'] = (value == null || value.isEmpty) ? null : value;
    }
    if (includeBio) {
      final value = bio?.trim();
      map['bio'] = (value == null || value.isEmpty) ? null : value;
    }
    if (includeDefaultArea) {
      final value = defaultArea?.trim();
      map['default_area'] = (value == null || value.isEmpty) ? null : value;
    }
    if (includeAvatarFileId) {
      final value = avatarFileId?.trim();
      map['avatar_file_id'] = (value == null || value.isEmpty) ? null : value;
    }
    return map;
  }
}

/// Tóm tắt tin đăng nhúng trong hồ sơ công khai (`GET /users/{user_id}`).
class PublicProfileProduct {
  const PublicProfileProduct({
    required this.id,
    required this.title,
    required this.priceVnd,
    this.condition = 'GOOD',
    this.coverImageUrl,
    this.area,
    this.status = 'AVAILABLE',
    this.createdAt,
  });

  final String id;
  final String title;
  final int priceVnd;
  final String condition;
  final String? coverImageUrl;
  final String? area;
  final String status;
  final DateTime? createdAt;

  factory PublicProfileProduct.fromJson(Map<String, dynamic> json) {
    return PublicProfileProduct(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      condition: (json['condition'] ?? 'GOOD').toString().toUpperCase(),
      coverImageUrl: _nullableString(json['cover_image_url']),
      area: _nullableString(json['area']),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      createdAt: _parseDateTime(json['created_at']),
    );
  }
}

/// Hồ sơ công khai của người bán (`GET /users/{user_id}`).
class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.school,
    this.schoolDisclaimer = defaultSchoolDisclaimer,
    this.bio,
    this.createdAt,
    this.reviewAverage = 0,
    this.reviewCount = 0,
    this.completedConfirmationsCount = 0,
    this.products = const <PublicProfileProduct>[],
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String? school;
  final String schoolDisclaimer;
  final String? bio;
  final DateTime? createdAt;
  final double reviewAverage;
  final int reviewCount;
  final int completedConfirmationsCount;
  final List<PublicProfileProduct> products;

  factory PublicProfile.fromJson(Map<String, dynamic> json) {
    final rawProducts = json['products'];
    final products = rawProducts is List
        ? rawProducts
              .whereType<Map>()
              .map(
                (item) => PublicProfileProduct.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <PublicProfileProduct>[];

    return PublicProfile(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      avatarUrl: _nullableString(json['avatar_url']),
      school: _nullableString(json['school']),
      schoolDisclaimer:
          _nullableString(json['school_disclaimer']) ?? defaultSchoolDisclaimer,
      bio: _nullableString(json['bio']),
      createdAt: _parseDateTime(json['created_at']),
      reviewAverage: _parseDouble(json['review_average']),
      reviewCount: _parseInt(json['review_count']),
      completedConfirmationsCount: _parseInt(
        json['completed_confirmations_count'],
      ),
      products: List<PublicProfileProduct>.unmodifiable(products),
    );
  }
}

/// Tin đăng công khai của người bán từ `GET /users/{user_id}/products`.
class SellerPublicProduct {
  const SellerPublicProduct({
    required this.id,
    required this.title,
    required this.priceVnd,
    this.status = 'AVAILABLE',
    this.coverImageUrl,
  });

  final String id;
  final String title;
  final int priceVnd;
  final String status;
  final String? coverImageUrl;

  factory SellerPublicProduct.fromJson(Map<String, dynamic> json) {
    return SellerPublicProduct(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      priceVnd: _parseInt(json['price_vnd']),
      status: (json['status'] ?? 'AVAILABLE').toString().toUpperCase(),
      coverImageUrl: _nullableString(json['cover_image_url']),
    );
  }
}

/// Kết quả phân trang tin đăng công khai của người bán.
class SellerProductsPageResult {
  const SellerProductsPageResult({
    required this.items,
    required this.meta,
  });

  final List<SellerPublicProduct> items;
  final PaginationMeta meta;
}

/// Một dòng đánh giá công khai của người bán.
class PublicReviewItem {
  const PublicReviewItem({
    required this.id,
    required this.buyerDisplayName,
    required this.rating,
    this.comment,
    required this.productTitle,
    this.createdAt,
  });

  final String id;
  final String buyerDisplayName;
  final int rating;
  final String? comment;
  final String productTitle;
  final DateTime? createdAt;

  factory PublicReviewItem.fromJson(Map<String, dynamic> json) {
    return PublicReviewItem(
      id: (json['id'] ?? '').toString(),
      buyerDisplayName: (json['buyer_display_name'] ?? '').toString(),
      rating: _parseInt(json['rating']).clamp(1, 5),
      comment: _nullableString(json['comment']),
      productTitle: (json['product_title'] ?? '').toString(),
      createdAt: _parseDateTime(json['created_at']),
    );
  }
}

/// Kết quả phân trang đánh giá người bán (`GET /users/{user_id}/reviews`).
class SellerReviewsResult {
  const SellerReviewsResult({
    this.averageRating = 0,
    this.reviewCount = 0,
    this.items = const <PublicReviewItem>[],
    this.meta = const PaginationMeta(),
  });

  final double averageRating;
  final int reviewCount;
  final List<PublicReviewItem> items;
  final PaginationMeta meta;

  factory SellerReviewsResult.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic> metaMap = const <String, dynamic>{},
  }) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map(
                (item) => PublicReviewItem.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <PublicReviewItem>[];

    return SellerReviewsResult(
      averageRating: _parseDouble(json['average_rating']),
      reviewCount: _parseInt(json['review_count']),
      items: List<PublicReviewItem>.unmodifiable(items),
      meta: PaginationMeta.fromMap(metaMap),
    );
  }
}

/// Tính số lượng đánh giá theo từng mức sao từ 5 đến 1.
Map<int, int> computeRatingDistribution(List<PublicReviewItem> items) {
  final counts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
  for (final item in items) {
    final bucket = item.rating.clamp(1, 5);
    counts[bucket] = (counts[bucket] ?? 0) + 1;
  }
  return counts;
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
