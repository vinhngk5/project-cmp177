import '../../reports/models/report_models.dart';

/// Các quyết định xử lý báo cáo dành cho quản trị viên.
enum AdminResolveAction {
  rejectReport(
    code: 'REJECT_REPORT',
    label: 'Không vi phạm',
    dialogTitle: 'Xác nhận không vi phạm?',
    dialogHint: 'Báo cáo sẽ được đánh dấu từ chối và tin đăng giữ nguyên trạng thái.',
  ),
  removeProduct(
    code: 'REMOVE_PRODUCT',
    label: 'Gỡ tin',
    dialogTitle: 'Xác nhận gỡ tin đăng?',
    dialogHint: 'Tin đăng sẽ chuyển sang trạng thái bị gỡ và không còn hiển thị công khai.',
  ),
  removeProductAndBanOwner(
    code: 'REMOVE_PRODUCT_AND_BAN_OWNER',
    label: 'Gỡ tin & Khóa chủ tin',
    dialogTitle: 'Xác nhận gỡ tin & khóa chủ tin?',
    dialogHint:
        'Tin đăng sẽ bị gỡ, đồng thời tài khoản chủ tin bị khóa và thu hồi toàn bộ phiên đăng nhập.',
  );

  const AdminResolveAction({
    required this.code,
    required this.label,
    required this.dialogTitle,
    required this.dialogHint,
  });

  final String code;
  final String label;
  final String dialogTitle;
  final String dialogHint;

  static AdminResolveAction fromCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    for (final action in AdminResolveAction.values) {
      if (action.code == normalized) return action;
    }
    return AdminResolveAction.rejectReport;
  }
}

/// Một dòng trong hàng đợi báo cáo kiểm duyệt của quản trị viên.
class AdminReportItem {
  const AdminReportItem({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.rawReason,
    required this.reason,
    required this.rawStatus,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String targetType;
  final String targetId;
  final String rawReason;
  final ReportReason reason;
  final String rawStatus;
  final ReportStatus status;
  final DateTime? createdAt;

  String get targetTypeLabel {
    switch (targetType.trim().toUpperCase()) {
      case 'PRODUCT':
        return 'Tin đăng';
      case 'USER':
        return 'Người dùng';
      default:
        return targetType.trim().isEmpty ? 'Đối tượng' : targetType;
    }
  }

  factory AdminReportItem.fromJson(Map<String, dynamic> json) {
    final rawReason = (json['reason'] ?? '').toString();
    final rawStatus = (json['status'] ?? '').toString();
    return AdminReportItem(
      id: (json['id'] ?? '').toString(),
      targetType: (json['target_type'] ?? 'PRODUCT').toString(),
      targetId: (json['target_id'] ?? '').toString(),
      rawReason: rawReason,
      reason: ReportReason.fromCode(rawReason),
      rawStatus: rawStatus,
      status: ReportStatus.fromCode(rawStatus),
      createdAt: _parseDate(json['created_at']),
    );
  }
}

/// Thông tin tóm tắt người báo cáo hiển thị cho quản trị viên.
class AdminReporterSummary {
  const AdminReporterSummary({
    required this.displayName,
    this.joinedAt,
  });

  final String displayName;
  final DateTime? joinedAt;

  factory AdminReporterSummary.fromJson(dynamic raw) {
    if (raw is! Map) {
      return const AdminReporterSummary(displayName: 'Người dùng ẩn danh');
    }
    final map = Map<String, dynamic>.from(raw);
    final name = (map['display_name'] ?? '').toString().trim();
    return AdminReporterSummary(
      displayName: name.isEmpty ? 'Người dùng ẩn danh' : name,
      joinedAt: _parseDate(map['joined_at']),
    );
  }
}

/// Thông tin tóm tắt đối tượng bị báo cáo và trạng thái hiện tại.
class AdminTargetSummary {
  const AdminTargetSummary({
    required this.type,
    required this.id,
    required this.status,
  });

  final String type;
  final String id;
  final String status;

  bool get isBlocked => status.trim().toUpperCase() == 'BLOCKED';

  AdminTargetSummary copyWith({
    String? type,
    String? id,
    String? status,
  }) {
    return AdminTargetSummary(
      type: type ?? this.type,
      id: id ?? this.id,
      status: status ?? this.status,
    );
  }

  factory AdminTargetSummary.fromJson(dynamic raw) {
    if (raw is! Map) {
      return const AdminTargetSummary(type: 'PRODUCT', id: '', status: 'UNKNOWN');
    }
    final map = Map<String, dynamic>.from(raw);
    return AdminTargetSummary(
      type: (map['type'] ?? 'PRODUCT').toString(),
      id: (map['id'] ?? '').toString(),
      status: (map['status'] ?? 'UNKNOWN').toString(),
    );
  }
}

/// Bản chụp dữ liệu sản phẩm tại thời điểm người dùng gửi báo cáo.
///
/// Đọc phòng thủ mọi trường để không bao giờ lỗi kiểu hoặc crash khi thiếu dữ liệu.
class AdminProductSnapshot {
  const AdminProductSnapshot({
    this.title = '',
    this.priceVnd = 0,
    this.coverImageUrl,
    this.sellerId,
    this.condition,
    this.area,
    this.status,
  });

  final String title;
  final int priceVnd;
  final String? coverImageUrl;
  final String? sellerId;
  final String? condition;
  final String? area;
  final String? status;

  factory AdminProductSnapshot.fromJson(dynamic raw) {
    if (raw is! Map) {
      return const AdminProductSnapshot();
    }
    final map = Map<String, dynamic>.from(raw);
    return AdminProductSnapshot(
      title: _safeString(map['title']) ?? '',
      priceVnd: _safeInt(map['price_vnd']),
      coverImageUrl: _safeString(map['cover_image_url']),
      sellerId: _safeString(map['seller_id']),
      condition: _safeString(map['condition']),
      area: _safeString(map['area']),
      status: _safeString(map['status']),
    );
  }
}

/// Chi tiết đầy đủ một báo cáo vi phạm cho quản trị viên xử lý.
class AdminReportDetail {
  const AdminReportDetail({
    required this.id,
    required this.reporter,
    required this.target,
    required this.snapshot,
    required this.rawReason,
    required this.reason,
    this.description,
    required this.rawStatus,
    required this.status,
  });

  final String id;
  final AdminReporterSummary reporter;
  final AdminTargetSummary target;
  final AdminProductSnapshot snapshot;
  final String rawReason;
  final ReportReason reason;
  final String? description;
  final String rawStatus;
  final ReportStatus status;

  bool get isPending => status.isPending;

  AdminReportDetail copyWith({
    AdminTargetSummary? target,
    String? rawStatus,
    ReportStatus? status,
  }) {
    return AdminReportDetail(
      id: id,
      reporter: reporter,
      target: target ?? this.target,
      snapshot: snapshot,
      rawReason: rawReason,
      reason: reason,
      description: description,
      rawStatus: rawStatus ?? this.rawStatus,
      status: status ?? this.status,
    );
  }

  factory AdminReportDetail.fromJson(Map<String, dynamic> json) {
    final rawReason = (json['reason'] ?? '').toString();
    final rawStatus = (json['status'] ?? '').toString();
    return AdminReportDetail(
      id: (json['id'] ?? '').toString(),
      reporter: AdminReporterSummary.fromJson(json['reporter']),
      target: AdminTargetSummary.fromJson(json['target']),
      snapshot: AdminProductSnapshot.fromJson(json['snapshot']),
      rawReason: rawReason,
      reason: ReportReason.fromCode(rawReason),
      description: _safeString(json['description']),
      rawStatus: rawStatus,
      status: ReportStatus.fromCode(rawStatus),
    );
  }
}

/// Kết quả sau khi quản trị viên xử lý báo cáo.
class AdminResolveResult {
  const AdminResolveResult({
    required this.reportId,
    required this.reportStatus,
    required this.rawReportStatus,
    required this.action,
    required this.productStatus,
    required this.ownerStatus,
    this.resolvedAt,
  });

  final String reportId;
  final ReportStatus reportStatus;
  final String rawReportStatus;
  final AdminResolveAction action;
  final String productStatus;
  final String ownerStatus;
  final DateTime? resolvedAt;

  factory AdminResolveResult.fromJson(Map<String, dynamic> json) {
    final rawReportStatus = (json['report_status'] ?? '').toString();
    return AdminResolveResult(
      reportId: (json['report_id'] ?? '').toString(),
      reportStatus: ReportStatus.fromCode(rawReportStatus),
      rawReportStatus: rawReportStatus,
      action: AdminResolveAction.fromCode(json['action']?.toString()),
      productStatus: (json['product_status'] ?? '').toString(),
      ownerStatus: (json['owner_status'] ?? '').toString(),
      resolvedAt: _parseDate(json['resolved_at']),
    );
  }
}

/// Kết quả sau khi quản trị viên khóa tài khoản người dùng.
class AdminBanResult {
  const AdminBanResult({
    required this.userId,
    required this.status,
    required this.banReason,
    this.bannedAt,
  });

  final String userId;
  final String status;
  final String banReason;
  final DateTime? bannedAt;

  factory AdminBanResult.fromJson(Map<String, dynamic> json) {
    return AdminBanResult(
      userId: (json['user_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      banReason: (json['ban_reason'] ?? '').toString(),
      bannedAt: _parseDate(json['banned_at']),
    );
  }
}

/// Kết quả sau khi quản trị viên khôi phục tin đăng bị gỡ.
class AdminRestoreResult {
  const AdminRestoreResult({
    required this.productId,
    required this.status,
    this.restoredAt,
  });

  final String productId;
  final String status;
  final DateTime? restoredAt;

  factory AdminRestoreResult.fromJson(Map<String, dynamic> json) {
    return AdminRestoreResult(
      productId: (json['product_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      restoredAt: _parseDate(json['restored_at']),
    );
  }
}

/// Kiểm tra hợp lệ ghi chú xử lý / lý do khóa tài khoản của quản trị viên.
String? validateAdminNote(
  String? raw, {
  int minLength = 5,
  int maxLength = 1000,
}) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.length < minLength) {
    return 'Vui lòng nhập ghi chú xử lý tối thiểu $minLength ký tự.';
  }
  if (trimmed.length > maxLength) {
    return 'Ghi chú xử lý tối đa $maxLength ký tự.';
  }
  return null;
}

int _safeInt(dynamic raw) {
  if (raw == null) return 0;
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) {
    final cleaned = raw.trim();
    return int.tryParse(cleaned) ?? double.tryParse(cleaned)?.round() ?? 0;
  }
  return 0;
}

String? _safeString(dynamic raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _parseDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}
