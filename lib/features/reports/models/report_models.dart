import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

/// Mức độ nghiêm trọng của lý do báo cáo để ưu tiên kiểm duyệt.
enum ReportSeverity { high, medium, low }

/// 8 lý do báo cáo tin đăng theo hợp đồng API.
enum ReportReason {
  prohibited(
    code: 'PROHIBITED',
    label: 'Hàng cấm, vi phạm pháp luật',
    shortLabel: 'Hàng cấm',
    icon: Icons.block_rounded,
    severity: ReportSeverity.high,
  ),
  scam(
    code: 'SCAM',
    label: 'Có dấu hiệu lừa đảo',
    shortLabel: 'Lừa đảo',
    icon: Icons.gpp_bad_outlined,
    severity: ReportSeverity.high,
  ),
  fake(
    code: 'FAKE',
    label: 'Hàng giả, hàng nhái',
    shortLabel: 'Hàng giả',
    icon: Icons.verified_user_outlined,
    severity: ReportSeverity.medium,
  ),
  misleading(
    code: 'MISLEADING',
    label: 'Thông tin hoặc hình ảnh sai sự thật',
    shortLabel: 'Sai sự thật',
    icon: Icons.image_not_supported_outlined,
    severity: ReportSeverity.medium,
  ),
  inappropriate(
    code: 'INAPPROPRIATE',
    label: 'Nội dung phản cảm, xúc phạm',
    shortLabel: 'Phản cảm',
    icon: Icons.report_problem_outlined,
    severity: ReportSeverity.medium,
  ),
  wrongCategory(
    code: 'WRONG_CATEGORY',
    label: 'Sai danh mục',
    shortLabel: 'Sai danh mục',
    icon: Icons.category_outlined,
    severity: ReportSeverity.low,
  ),
  spam(
    code: 'SPAM',
    label: 'Spam, đăng trùng lặp',
    shortLabel: 'Spam',
    icon: Icons.repeat_rounded,
    severity: ReportSeverity.low,
  ),
  other(
    code: 'OTHER',
    label: 'Khác',
    shortLabel: 'Khác',
    icon: Icons.more_horiz_rounded,
    severity: ReportSeverity.low,
  );

  const ReportReason({
    required this.code,
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.severity,
  });

  final String code;
  final String label;
  final String shortLabel;
  final IconData icon;
  final ReportSeverity severity;

  bool get requiresDescription => this == ReportReason.other;

  Color get severityColor {
    switch (severity) {
      case ReportSeverity.high:
        return AppColors.danger;
      case ReportSeverity.medium:
        return AppColors.warning;
      case ReportSeverity.low:
        return AppColors.textSecondary;
    }
  }

  static ReportReason fromCode(String? code) {
    return tryFromCode(code) ?? ReportReason.other;
  }

  static ReportReason? tryFromCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final reason in ReportReason.values) {
      if (reason.code == normalized) return reason;
    }
    return null;
  }
}

/// Trạng thái xử lý của một báo cáo vi phạm.
enum ReportStatus {
  pending(code: 'PENDING', label: 'Chờ xử lý'),
  resolved(code: 'RESOLVED', label: 'Đã xử lý'),
  rejected(code: 'REJECTED', label: 'Từ chối'),
  unknown(code: 'UNKNOWN', label: 'Chưa rõ');

  const ReportStatus({required this.code, required this.label});

  final String code;
  final String label;

  bool get isPending => this == ReportStatus.pending;

  static ReportStatus fromCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    for (final status in ReportStatus.values) {
      if (status.code == normalized) return status;
    }
    return ReportStatus.unknown;
  }
}

/// Kết quả trả về sau khi tạo báo cáo tin đăng thành công.
class ReportCreated {
  const ReportCreated({
    required this.id,
    required this.productId,
    required this.reason,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String productId;
  final ReportReason reason;
  final ReportStatus status;
  final DateTime? createdAt;

  factory ReportCreated.fromJson(Map<String, dynamic> json) {
    return ReportCreated(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      reason: ReportReason.fromCode(json['reason']?.toString()),
      status: ReportStatus.fromCode(json['status']?.toString()),
      createdAt: _parseDate(json['created_at']),
    );
  }
}

/// Một dòng trong danh sách báo cáo của người dùng hiện tại.
class MyReportItem {
  const MyReportItem({
    required this.id,
    required this.productId,
    required this.productTitleSnapshot,
    required this.rawReason,
    required this.reason,
    required this.rawStatus,
    required this.status,
    this.createdAt,
    this.resolvedAt,
  });

  final String id;
  final String productId;
  final String productTitleSnapshot;
  final String rawReason;
  final ReportReason reason;
  final String rawStatus;
  final ReportStatus status;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  factory MyReportItem.fromJson(Map<String, dynamic> json) {
    final rawReason = (json['reason'] ?? '').toString();
    final rawStatus = (json['status'] ?? '').toString();
    return MyReportItem(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      productTitleSnapshot: (json['product_title_snapshot'] ?? '').toString(),
      rawReason: rawReason,
      reason: ReportReason.fromCode(rawReason),
      rawStatus: rawStatus,
      status: ReportStatus.fromCode(rawStatus),
      createdAt: _parseDate(json['created_at']),
      resolvedAt: _parseDate(json['resolved_at']),
    );
  }
}

/// Chi tiết một báo cáo do người dùng hiện tại đã gửi.
class MyReportDetail {
  const MyReportDetail({
    required this.id,
    required this.productId,
    required this.rawReason,
    required this.reason,
    this.description,
    required this.rawStatus,
    required this.status,
    this.createdAt,
    this.resolutionNote,
  });

  final String id;
  final String productId;
  final String rawReason;
  final ReportReason reason;
  final String? description;
  final String rawStatus;
  final ReportStatus status;
  final DateTime? createdAt;
  final String? resolutionNote;

  factory MyReportDetail.fromJson(Map<String, dynamic> json) {
    final rawReason = (json['reason'] ?? '').toString();
    final rawStatus = (json['status'] ?? '').toString();
    final rawDesc = json['description']?.toString().trim();
    final rawNote = json['resolution_note']?.toString().trim();
    return MyReportDetail(
      id: (json['id'] ?? '').toString(),
      productId: (json['product_id'] ?? '').toString(),
      rawReason: rawReason,
      reason: ReportReason.fromCode(rawReason),
      description: (rawDesc != null && rawDesc.isNotEmpty) ? rawDesc : null,
      rawStatus: rawStatus,
      status: ReportStatus.fromCode(rawStatus),
      createdAt: _parseDate(json['created_at']),
      resolutionNote: (rawNote != null && rawNote.isNotEmpty) ? rawNote : null,
    );
  }
}

/// Kiểm tra hợp lệ nội dung mô tả khi gửi báo cáo tin đăng.
String? validateReportDescription(ReportReason reason, String? raw) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.length > 500) {
    return 'Mô tả tối đa 500 ký tự.';
  }
  if (reason.requiresDescription && trimmed.length < 10) {
    return 'Vui lòng nhập mô tả tối thiểu 10 ký tự khi chọn lý do Khác.';
  }
  return null;
}

/// Định dạng ngày giờ kiểu Việt Nam `dd/MM/yyyy HH:mm`.
String formatReportDateTime(DateTime? dateTime) {
  if (dateTime == null) return '';
  final local = dateTime.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  final y = local.year.toString();
  final h = local.hour.toString().padLeft(2, '0');
  final min = local.minute.toString().padLeft(2, '0');
  return '$d/$m/$y $h:$min';
}

/// Rút gọn mã UUID để hiển thị trên thẻ báo cáo.
String shortReportCode(String id) {
  final cleaned = id.trim();
  if (cleaned.isEmpty) return '—';
  if (cleaned.length <= 8) return cleaned.toUpperCase();
  return cleaned.substring(0, 8).toUpperCase();
}

DateTime? _parseDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}
