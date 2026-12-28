import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/report_models.dart';

/// Một trang danh sách báo cáo của người dùng hiện tại.
class MyReportPage {
  const MyReportPage({
    required this.items,
    this.meta = const PaginationMeta(),
  });

  final List<MyReportItem> items;
  final PaginationMeta meta;
}

/// Lớp gọi API cho luồng báo cáo vi phạm từ phía người dùng.
class ReportRepository {
  ReportRepository({required this._apiClient});

  final ApiClient _apiClient;

  /// Gửi báo cáo vi phạm cho một tin đăng sản phẩm.
  Future<ReportCreated> createProductReport({
    required String productId,
    required ReportReason reason,
    String? description,
  }) async {
    final trimmed = description?.trim();
    final response = await _apiClient.post<ReportCreated>(
      '/reports/products',
      data: <String, dynamic>{
        'product_id': productId,
        'reason': reason.code,
        if (trimmed != null && trimmed.isNotEmpty) 'description': trimmed,
      },
      fromJson: (json) =>
          ReportCreated.fromJson(Map<String, dynamic>.from(json as Map)),
    );
    return response.data;
  }

  /// Lấy danh sách báo cáo người dùng hiện tại đã gửi.
  Future<MyReportPage> getMyReports({
    int page = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get<List<MyReportItem>>(
      '/me/reports',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
      },
      fromJson: (json) {
        if (json is! List) return const <MyReportItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => MyReportItem.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );
    return MyReportPage(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  /// Lấy chi tiết một báo cáo thuộc chính người dùng hiện tại.
  Future<MyReportDetail> getMyReportDetail(String reportId) async {
    final response = await _apiClient.get<MyReportDetail>(
      '/me/reports/$reportId',
      fromJson: (json) =>
          MyReportDetail.fromJson(Map<String, dynamic>.from(json as Map)),
    );
    return response.data;
  }
}
