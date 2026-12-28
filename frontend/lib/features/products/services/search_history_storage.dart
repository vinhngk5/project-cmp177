import 'package:shared_preferences/shared_preferences.dart';

/// Lưu và quản lý lịch sử từ khóa tìm kiếm gần đây trong bộ nhớ cục bộ.
class SearchHistoryStorage {
  SearchHistoryStorage({
    this._prefs,
    this.maxItems = 10,
  });

  static const String storageKey = 'buyer_recent_searches';

  final SharedPreferences? _prefs;
  final int maxItems;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ?? await SharedPreferences.getInstance();
  }

  /// Lấy danh sách từ khóa gần đây (mới nhất đứng đầu).
  Future<List<String>> load() async {
    final prefs = await _getPrefs();
    final saved = prefs.getStringList(storageKey) ?? const <String>[];
    return saved
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .take(maxItems)
        .toList(growable: false);
  }

  /// Thêm một từ khóa mới lên đầu danh sách và loại bỏ trùng lặp không phân biệt hoa/thường.
  Future<List<String>> add(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      return load();
    }
    final prefs = await _getPrefs();
    final current = List<String>.from(await load());
    final lower = trimmed.toLowerCase();
    current.removeWhere((item) => item.toLowerCase() == lower);
    current.insert(0, trimmed);
    final updated = current.take(maxItems).toList(growable: false);
    await prefs.setStringList(storageKey, updated);
    return updated;
  }

  /// Xóa một từ khóa khỏi lịch sử tìm kiếm.
  Future<List<String>> remove(String query) async {
    final prefs = await _getPrefs();
    final current = List<String>.from(await load());
    final lower = query.trim().toLowerCase();
    current.removeWhere((item) => item.toLowerCase() == lower);
    final updated = List<String>.unmodifiable(current);
    await prefs.setStringList(storageKey, updated);
    return updated;
  }

  /// Xóa toàn bộ lịch sử tìm kiếm.
  Future<void> clear() async {
    final prefs = await _getPrefs();
    await prefs.remove(storageKey);
  }
}
