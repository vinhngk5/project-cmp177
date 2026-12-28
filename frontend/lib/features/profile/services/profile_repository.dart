import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/profile_models.dart';

/// Lớp gọi API hồ sơ cá nhân, hồ sơ công khai và đánh giá người bán.
class ProfileRepository {
  ProfileRepository({required this.apiClient});

  final ApiClient apiClient;

  /// Lấy hồ sơ cá nhân của tài khoản đang đăng nhập (`GET /users/me`).
  Future<MyProfile> getMyProfile() async {
    final response = await apiClient.get<MyProfile>(
      '/users/me',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return MyProfile.fromJson(map);
      },
    );
    return response.data;
  }

  /// Cập nhật hồ sơ cá nhân (`PATCH /users/me`).
  Future<MyProfile> updateMyProfile(UpdateMyProfilePayload payload) async {
    final response = await apiClient.patch<MyProfile>(
      '/users/me',
      data: payload.toJson(),
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return MyProfile.fromJson(map);
      },
    );
    return response.data;
  }

  /// Lấy hồ sơ công khai của một người bán (`GET /users/{user_id}`).
  Future<PublicProfile> getPublicProfile(String userId) async {
    final response = await apiClient.get<PublicProfile>(
      '/users/$userId',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return PublicProfile.fromJson(map);
      },
    );
    return response.data;
  }

  /// Lấy danh sách tin đăng công khai của một người bán (`GET /users/{user_id}/products`).
  Future<SellerProductsPageResult> getSellerProducts(
    String userId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await apiClient.get<List<SellerPublicProduct>>(
      '/users/$userId/products',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is! List) return const <SellerPublicProduct>[];
        return json
            .whereType<Map>()
            .map(
              (item) => SellerPublicProduct.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false);
      },
    );
    return SellerProductsPageResult(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  /// Lấy danh sách đánh giá công khai của một người bán (`GET /users/{user_id}/reviews`).
  Future<SellerReviewsResult> getSellerReviews(
    String userId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await apiClient.get<Map<String, dynamic>>(
      '/users/$userId/reviews',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is Map) {
          return Map<String, dynamic>.from(json);
        }
        return <String, dynamic>{};
      },
    );
    return SellerReviewsResult.fromJson(
      response.data,
      metaMap: response.meta,
    );
  }
}
