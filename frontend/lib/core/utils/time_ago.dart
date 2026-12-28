/// Trả về chuỗi thời gian tương đối ngắn gọn bằng tiếng Việt.
String timeAgo(DateTime dateTime, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final diff = current.difference(dateTime);

  if (diff.isNegative || diff.inSeconds < 60) {
    return 'Vừa xong';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes} phút trước';
  }
  if (diff.inHours < 24) {
    return '${diff.inHours} giờ trước';
  }
  if (diff.inDays < 7) {
    return '${diff.inDays} ngày trước';
  }
  if (diff.inDays < 30) {
    final weeks = diff.inDays ~/ 7;
    return '$weeks tuần trước';
  }
  if (diff.inDays < 365) {
    final months = diff.inDays ~/ 30;
    return '$months tháng trước';
  }
  final years = diff.inDays ~/ 365;
  return '$years năm trước';
}

/// Phân tích chuỗi ISO-8601 và định dạng thời gian tương đối.
String timeAgoFromIso(String? isoString, {DateTime? now}) {
  if (isoString == null || isoString.trim().isEmpty) {
    return '';
  }
  final parsed = DateTime.tryParse(isoString);
  if (parsed == null) {
    return '';
  }
  return timeAgo(parsed.toLocal(), now: now);
}
