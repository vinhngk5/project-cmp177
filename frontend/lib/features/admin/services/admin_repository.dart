import '../../../core/network/api_client.dart';
import '../../products/models/product_models.dart';
import '../models/admin_models.dart';

/// Một trang danh sách báo cáo trong khu vực quản trị.
class AdminReportPage {
  const AdminReportPage({
    required this.items,
    this.meta = const PaginationMeta(),
  });

  final List<AdminReportItem> items;
  final PaginationMeta meta;
}

/// Lớp gọi API kiểm duyệt báo cáo và xử lý vi phạm dành cho quản trị viên.
class AdminRepository {
  AdminRepository({required this._apiClient});

  final ApiClient _apiClient;

  /// Lấy hàng đợi báo cáo (có thể lọc theo `PENDING`, `RESOLVED`, `REJECTED`).
  Future<AdminReportPage> getReports({
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
    };
    final normalizedStatus = status?.trim().toUpperCase();
    if (normalizedStatus != null && normalizedStatus.isNotEmpty) {
      query['status'] = normalizedStatus;
    }

    final response = await _apiClient.get<List<AdminReportItem>>(
      '/admin/reports',
      queryParameters: query,
      fromJson: (json) {
        if (json is! List) return const <AdminReportItem>[];
        return json
            .whereType<Map>()
            .map(
              (item) => AdminReportItem.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false);
      },
    );

    return AdminReportPage(
      items: response.data,
      meta: PaginationMeta.fromMap(response.meta),
    );
  }

  /// Lấy chi tiết một báo cáo kèm bản lưu sản phẩm và thông tin người báo cáo.
  Future<AdminReportDetail> getReportDetail(String reportId) async {
    final response = await _apiClient.get<AdminReportDetail>(
      '/admin/reports/$reportId',
      fromJson: (json) => AdminReportDetail.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  /// Thực thi quyết định xử lý đối với một báo cáo đang chờ duyệt.
  Future<AdminResolveResult> resolveReport({
    required String reportId,
    required AdminResolveAction action,
    required String note,
  }) async {
    final response = await _apiClient.post<AdminResolveResult>(
      '/admin/reports/$reportId/resolve',
      data: <String, dynamic>{
        'action': action.code,
        'note': note.trim(),
      },
      fromJson: (json) => AdminResolveResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  /// Khóa tài khoản người dùng vi phạm.
  Future<AdminBanResult> banUser({
    required String userId,
    required String reason,
  }) async {
    final response = await _apiClient.post<AdminBanResult>(
      '/admin/users/$userId/ban',
      data: <String, dynamic>{
        'reason': reason.trim(),
      },
      fromJson: (json) => AdminBanResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  /// Khôi phục một tin đăng đang ở trạng thái bị gỡ.
  Future<AdminRestoreResult> restoreProduct({
    required String productId,
    String? note,
  }) async {
    final trimmed = note?.trim();
    final response = await _apiClient.post<AdminRestoreResult>(
      '/admin/products/$productId/restore',
      data: <String, dynamic>{
        if (trimmed != null && trimmed.isNotEmpty) 'note': trimmed,
      },
      fromJson: (json) => AdminRestoreResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }
}
