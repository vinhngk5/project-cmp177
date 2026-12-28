import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../products/models/product_models.dart';
import '../models/wishlist_models.dart';
import '../services/wishlist_repository.dart';

/// Kết quả trả về cho giao diện sau mỗi lần bật/tắt yêu thích.
class WishlistToggleOutcome {
  const WishlistToggleOutcome({
    required this.success,
    required this.isFavorite,
    this.errorCode,
    this.errorMessage,
  });

  final bool success;
  final bool isFavorite;
  final String? errorCode;
  final String? errorMessage;
}

/// Quản lý trạng thái danh sách yêu thích và tập `favoriteIds` dùng chung toàn app.
class WishlistProvider extends ChangeNotifier {
  WishlistProvider({
    required this._repository,
    this.pageSize = 20,
  });

  final WishlistRepository _repository;
  final int pageSize;

  List<WishlistItem> _items = const <WishlistItem>[];
  Set<String> _favoriteIds = <String>{};
  final Set<String> _pendingIds = <String>{};
  final Map<String, _WishlistMutation> _pendingMutations =
      <String, _WishlistMutation>{};
  final List<_WishlistMutation> _recentMutations = <_WishlistMutation>[];
  PaginationMeta _meta = const PaginationMeta();

  String? _activeUserId;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  String? _loadMoreErrorMessage;
  int _sessionGeneration = 0;
  int _mutationSeq = 0;
  int _activeLoadCount = 0;
  bool _disposed = false;

  List<WishlistItem> get items => _items;
  Set<String> get favoriteIds => Set<String>.unmodifiable(_favoriteIds);
  PaginationMeta get meta => _meta;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;
  String? get loadMoreErrorMessage => _loadMoreErrorMessage;
  bool get hasMore => _meta.hasMore && _items.isNotEmpty;

  bool isFavorite(String productId) => _favoriteIds.contains(productId);
  bool isPending(String productId) => _pendingIds.contains(productId);

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Đồng bộ dữ liệu yêu thích theo người dùng hiện tại (xóa khi đăng xuất/đổi tài khoản).
  void syncWithUser(String? userId) {
    final normalized = (userId != null && userId.trim().isNotEmpty)
        ? userId.trim()
        : null;
    if (_activeUserId == normalized) return;

    _activeUserId = normalized;
    if (normalized == null) {
      clear();
      return;
    }

    _resetStateOnly();
    unawaited(loadInitial());
  }

  void _resetStateOnly() {
    _sessionGeneration++;
    _items = const <WishlistItem>[];
    _favoriteIds = <String>{};
    _pendingIds.clear();
    _pendingMutations.clear();
    _recentMutations.clear();
    _activeLoadCount = 0;
    _meta = const PaginationMeta();
    _isLoading = false;
    _isLoadingMore = false;
    _hasLoadedOnce = false;
    _errorMessage = null;
    _loadMoreErrorMessage = null;
  }

  /// Xóa sạch trạng thái yêu thích (ví dụ khi đăng xuất).
  void clear() {
    _activeUserId = null;
    _resetStateOnly();
    _safeNotify();
  }

  /// Tải trang đầu tiên của danh sách yêu thích.
  Future<void> loadInitial() async {
    final generation = _sessionGeneration;
    final startMutationSeq = _mutationSeq;
    _activeLoadCount++;
    _isLoading = true;
    _isLoadingMore = false;
    _errorMessage = null;
    _loadMoreErrorMessage = null;
    _safeNotify();

    try {
      final result = await _repository.getWishlist(
        page: 1,
        pageSize: pageSize,
      );
      if (generation != _sessionGeneration || _disposed) return;

      final mergedItems = List<WishlistItem>.from(result.items);
      final mergedIds = result.items.map((item) => item.productId).toSet();

      for (final mutation in _recentMutations) {
        if (mutation.seq <= startMutationSeq) continue;
        _applyMutationTo(mergedItems, mergedIds, mutation);
      }
      for (final pending in _pendingMutations.values) {
        _applyMutationTo(mergedItems, mergedIds, pending);
      }

      _items = List<WishlistItem>.unmodifiable(mergedItems);
      _favoriteIds = mergedIds;
      _meta = result.meta;
      _hasLoadedOnce = true;
      _errorMessage = null;
    } on ApiException catch (error) {
      if (generation != _sessionGeneration || _disposed) return;
      _errorMessage = error.toUserMessage();
      _hasLoadedOnce = true;
    } catch (_) {
      if (generation != _sessionGeneration || _disposed) return;
      _errorMessage = 'Không thể tải danh sách yêu thích. Vui lòng thử lại.';
      _hasLoadedOnce = true;
    } finally {
      if (generation == _sessionGeneration) {
        _activeLoadCount = (_activeLoadCount - 1).clamp(0, 1 << 30);
        if (_activeLoadCount == 0) {
          _recentMutations.clear();
        }
        if (!_disposed) {
          _isLoading = false;
          _safeNotify();
        }
      }
    }
  }

  /// Làm mới danh sách yêu thích.
  Future<void> refresh() => loadInitial();

  /// Tải trang tiếp theo cho danh sách yêu thích.
  Future<void> loadMore() async {
    if (_isLoading || _isLoadingMore || !_meta.hasMore) return;
    final generation = _sessionGeneration;
    _isLoadingMore = true;
    _loadMoreErrorMessage = null;
    _safeNotify();

    try {
      final result = await _repository.getWishlist(
        page: _meta.page + 1,
        pageSize: pageSize,
      );
      if (generation != _sessionGeneration || _disposed) return;

      final existingIds = _items.map((item) => item.productId).toSet();
      final merged = <WishlistItem>[
        ..._items,
        ...result.items.where((item) => !existingIds.contains(item.productId)),
      ];
      _items = List<WishlistItem>.unmodifiable(merged);
      _favoriteIds = <String>{
        ..._favoriteIds,
        ...result.items.map((item) => item.productId),
      };
      _meta = result.meta;
      _loadMoreErrorMessage = null;
    } on ApiException catch (error) {
      if (generation != _sessionGeneration || _disposed) return;
      _loadMoreErrorMessage = error.toUserMessage();
    } catch (_) {
      if (generation != _sessionGeneration || _disposed) return;
      _loadMoreErrorMessage = 'Không thể tải thêm tin yêu thích.';
    } finally {
      if (generation == _sessionGeneration && !_disposed) {
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  /// Bật hoặc tắt trạng thái yêu thích theo hướng cập nhật lạc quan và tự hoàn tác khi lỗi.
  Future<WishlistToggleOutcome> toggleFavorite(
    String productId, {
    WishlistItem? fallbackItem,
  }) async {
    if (productId.trim().isEmpty) {
      return const WishlistToggleOutcome(
        success: false,
        isFavorite: false,
        errorMessage: 'Không xác định được sản phẩm.',
      );
    }

    if (_pendingIds.contains(productId)) {
      return WishlistToggleOutcome(
        success: false,
        isFavorite: isFavorite(productId),
      );
    }

    final generation = _sessionGeneration;
    final wasFavorite = _favoriteIds.contains(productId);
    final nextFavorite = !wasFavorite;
    final previousItems = _items;
    final previousIndex = previousItems.indexWhere(
      (item) => item.productId == productId,
    );
    final removedItem = previousIndex >= 0
        ? previousItems[previousIndex]
        : null;

    final mutationItem = nextFavorite ? fallbackItem : null;
    _pendingIds.add(productId);
    _pendingMutations[productId] = _WishlistMutation(
      seq: 0,
      productId: productId,
      isFavorite: nextFavorite,
      item: mutationItem,
    );
    if (nextFavorite) {
      _favoriteIds = <String>{..._favoriteIds, productId};
      if (fallbackItem != null && previousIndex < 0) {
        _items = List<WishlistItem>.unmodifiable(<WishlistItem>[
          fallbackItem,
          ..._items,
        ]);
      }
    } else {
      _favoriteIds = <String>{..._favoriteIds}..remove(productId);
      if (previousIndex >= 0) {
        _items = List<WishlistItem>.unmodifiable(
          _items.where((item) => item.productId != productId),
        );
      }
    }
    _safeNotify();

    try {
      final result = nextFavorite
          ? await _repository.addFavorite(productId)
          : await _repository.removeFavorite(productId);

      if (generation != _sessionGeneration || _disposed) {
        return WishlistToggleOutcome(
          success: true,
          isFavorite: result.isFavorite,
        );
      }

      if (_activeLoadCount > 0) {
        _recentMutations.add(
          _WishlistMutation(
            seq: ++_mutationSeq,
            productId: productId,
            isFavorite: result.isFavorite,
            item: result.isFavorite ? (fallbackItem ?? removedItem) : null,
          ),
        );
      }

      if (result.isFavorite) {
        _favoriteIds = <String>{..._favoriteIds, productId};
      } else {
        _favoriteIds = <String>{..._favoriteIds}..remove(productId);
        _items = List<WishlistItem>.unmodifiable(
          _items.where((item) => item.productId != productId),
        );
      }
      return WishlistToggleOutcome(
        success: true,
        isFavorite: result.isFavorite,
      );
    } on ApiException catch (error) {
      if (generation == _sessionGeneration && !_disposed) {
        _rollback(
          productId: productId,
          wasFavorite: wasFavorite,
          previousIndex: previousIndex,
          removedItem: removedItem,
        );
      }
      return WishlistToggleOutcome(
        success: false,
        isFavorite: wasFavorite,
        errorCode: error.code,
        errorMessage: error.toUserMessage(),
      );
    } catch (_) {
      if (generation == _sessionGeneration && !_disposed) {
        _rollback(
          productId: productId,
          wasFavorite: wasFavorite,
          previousIndex: previousIndex,
          removedItem: removedItem,
        );
      }
      return WishlistToggleOutcome(
        success: false,
        isFavorite: wasFavorite,
        errorMessage: 'Không thể cập nhật yêu thích. Vui lòng thử lại.',
      );
    } finally {
      _pendingIds.remove(productId);
      _pendingMutations.remove(productId);
      _safeNotify();
    }
  }

  /// Bỏ sản phẩm khỏi yêu thích (không bao giờ tự thêm lại nếu đã bị xóa trước đó).
  Future<WishlistToggleOutcome> removeFavorite(String productId) async {
    if (productId.trim().isEmpty) {
      return const WishlistToggleOutcome(
        success: false,
        isFavorite: false,
        errorMessage: 'Không xác định được sản phẩm.',
      );
    }
    if (!_favoriteIds.contains(productId)) {
      return const WishlistToggleOutcome(success: true, isFavorite: false);
    }
    return toggleFavorite(productId);
  }

  /// Hoàn tác thao tác bỏ yêu thích từ SnackBar "Hoàn tác".
  Future<WishlistToggleOutcome> restoreFavorite(WishlistItem item) async {
    if (_favoriteIds.contains(item.productId)) {
      return const WishlistToggleOutcome(success: true, isFavorite: true);
    }
    return toggleFavorite(item.productId, fallbackItem: item);
  }

  void _applyMutationTo(
    List<WishlistItem> items,
    Set<String> ids,
    _WishlistMutation mutation,
  ) {
    if (mutation.isFavorite) {
      ids.add(mutation.productId);
      if (mutation.item != null &&
          !items.any((item) => item.productId == mutation.productId)) {
        items.insert(0, mutation.item!);
      }
    } else {
      ids.remove(mutation.productId);
      items.removeWhere((item) => item.productId == mutation.productId);
    }
  }

  void _rollback({
    required String productId,
    required bool wasFavorite,
    required int previousIndex,
    required WishlistItem? removedItem,
  }) {
    if (wasFavorite) {
      _favoriteIds = <String>{..._favoriteIds, productId};
      if (removedItem != null &&
          !_items.any((item) => item.productId == productId)) {
        final next = List<WishlistItem>.from(_items);
        final safeIndex = previousIndex.clamp(0, next.length);
        next.insert(safeIndex, removedItem);
        _items = List<WishlistItem>.unmodifiable(next);
      }
    } else {
      _favoriteIds = <String>{..._favoriteIds}..remove(productId);
      _items = List<WishlistItem>.unmodifiable(
        _items.where((item) => item.productId != productId),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _WishlistMutation {
  const _WishlistMutation({
    required this.seq,
    required this.productId,
    required this.isFavorite,
    this.item,
  });

  final int seq;
  final String productId;
  final bool isFavorite;
  final WishlistItem? item;
}
