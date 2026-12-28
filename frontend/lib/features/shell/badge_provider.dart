import 'package:flutter/foundation.dart';

/// Quản lý số lượng thông báo chưa đọc hiển thị trên thanh điều hướng.
class BadgeProvider extends ChangeNotifier {
  BadgeProvider({int initialUnreadChatCount = 0})
    : _unreadChatCount = initialUnreadChatCount < 0
          ? 0
          : initialUnreadChatCount;

  int _unreadChatCount;
  bool _disposed = false;

  int get unreadChatCount => _unreadChatCount;

  void setUnreadChatCount(int count) {
    final normalized = count < 0 ? 0 : count;
    if (_unreadChatCount == normalized) return;
    _unreadChatCount = normalized;
    if (!_disposed) {
      notifyListeners();
    }
  }

  void reset() {
    setUnreadChatCount(0);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
