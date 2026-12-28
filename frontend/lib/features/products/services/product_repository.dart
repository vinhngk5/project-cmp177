import '../../../core/network/api_client.dart';
import '../models/product_models.dart';

/// Lớp gọi API đọc danh mục, danh sách sản phẩm, chi tiết và thông tin chia sẻ.
class ProductRepository {
  ProductRepository({required this.apiClient});

  final ApiClient apiClient;

  /// Lấy danh sách danh mục đang hoạt động, đã sắp xếp theo `sort_order`.
  Future<List<CategoryItem>> getCategories() async {
    final response = await apiClient.get<List<CategoryItem>>(
      '/categories',
      fromJson: (json) {
        if (json is! List) return const <CategoryItem>[];
        final items = json
            .whereType<Map>()
            .map(
              (item) => CategoryItem.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList();
        items.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        return List<CategoryItem>.unmodifiable(items);
      },
    );
    return response.data;
  }

  /// Lấy danh sách sản phẩm có phân trang, tìm kiếm, lọc và sắp xếp.
  Future<ProductPageResult> getProducts({
    ProductFilter filter = const ProductFilter(),
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await apiClient.get<List<ProductListItem>>(
      '/products',
      queryParameters: filter.toQueryParameters(page: page, pageSize: pageSize),
      fromJson: (json) {
        if (json is! List) return const <ProductListItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) =>
                  ProductListItem.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );
    return ProductPageResult(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  /// Lấy thông tin chi tiết của một sản phẩm.
  Future<ProductDetail> getProductDetail(String productId) async {
    final response = await apiClient.get<ProductDetail>(
      '/products/$productId',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ProductDetail.fromJson(map);
      },
    );
    return response.data;
  }

  /// Lấy đường dẫn chuẩn và thông tin chia sẻ cho sản phẩm.
  Future<ShareMetadata> getShareMetadata(String productId) async {
    final response = await apiClient.get<ShareMetadata>(
      '/products/$productId/share-metadata',
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return ShareMetadata.fromJson(map);
      },
    );
    return response.data;
  }
}
