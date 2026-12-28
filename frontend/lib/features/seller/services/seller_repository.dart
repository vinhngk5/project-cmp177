import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/seller_models.dart';

/// Lớp gọi API dành cho người bán: tạo, sửa, quản lý trạng thái và xem tin của tôi.
class SellerRepository {
  SellerRepository({required this.apiClient});

  final ApiClient apiClient;

  /// Tạo mới tin đăng sản phẩm (`POST /products`).
  Future<ProductWriteResult> createProduct(ProductCreatePayload payload) async {
    final response = await apiClient.post<ProductWriteResult>(
      '/products',
      data: payload.toJson(),
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductWriteResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Cập nhật tin đăng (`PATCH /products/{id}`).
  Future<ProductWriteResult> updateProduct(
    String productId,
    ProductUpdatePayload payload,
  ) async {
    final response = await apiClient.patch<ProductWriteResult>(
      '/products/$productId',
      data: payload.toJson(),
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductWriteResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Ẩn tin đang bán (`POST /products/{id}/hide`).
  Future<ProductStatusResult> hideProduct(String productId) async {
    final response = await apiClient.post<ProductStatusResult>(
      '/products/$productId/hide',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductStatusResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Hiển thị lại tin đã ẩn (`POST /products/{id}/publish`).
  Future<ProductStatusResult> publishProduct(String productId) async {
    final response = await apiClient.post<ProductStatusResult>(
      '/products/$productId/publish',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductStatusResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Đánh dấu tin đã bán (`POST /products/{id}/mark-sold`).
  Future<ProductStatusResult> markProductSold(String productId) async {
    final response = await apiClient.post<ProductStatusResult>(
      '/products/$productId/mark-sold',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductStatusResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Xóa mềm tin đăng (`DELETE /products/{id}`).
  Future<ProductStatusResult> deleteProduct(String productId) async {
    final response = await apiClient.delete<ProductStatusResult>(
      '/products/$productId',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductStatusResult.fromJson(map);
      },
    );
    return response.data;
  }

  /// Lấy danh sách tin đăng của người dùng hiện tại (`GET /users/me/products`).
  Future<MyProductsPageResult> getMyProducts({
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final queryParameters = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
    };
    if (status != null && status.trim().isNotEmpty) {
      queryParameters['status'] = status.trim().toUpperCase();
    }

    final response = await apiClient.get<List<MyProductItem>>(
      '/users/me/products',
      queryParameters: queryParameters,
      fromJson: (json) {
        if (json is! List) return const <MyProductItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => MyProductItem.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );

    return MyProductsPageResult(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }
}
