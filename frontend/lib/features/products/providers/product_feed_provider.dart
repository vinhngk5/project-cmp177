import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../models/product_models.dart';
import '../services/product_repository.dart';

/// Quản lý danh mục, bộ lọc, tìm kiếm và danh sách sản phẩm phân trang vô tận.
class ProductFeedProvider extends ChangeNotifier {
  ProductFeedProvider({
    required this._repository,
    this.pageSize = 20,
    this.searchDebounceDuration = const Duration(milliseconds: 350),
  });

  final ProductRepository _repository;
  final int pageSize;
  final Duration searchDebounceDuration;

  List<CategoryItem> _categories = const <CategoryItem>[];
  List<ProductListItem> _items = const <ProductListItem>[];
  ProductFilter _filter = const ProductFilter();
  PaginationMeta _meta = const PaginationMeta();

  bool _isLoadingCategories = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _isRefreshing = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  String? _loadMoreErrorMessage;

  Timer? _debounceTimer;
  int _requestSequence = 0;
  bool _disposed = false;

  List<CategoryItem> get categories => _categories;
  List<ProductListItem> get items => _items;
  ProductFilter get filter => _filter;
  PaginationMeta get meta => _meta;

  bool get isLoadingCategories => _isLoadingCategories;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get isRefreshing => _isRefreshing;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;
  String? get loadMoreErrorMessage => _loadMoreErrorMessage;
  bool get hasMore => _meta.hasMore && _items.isNotEmpty;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Tải danh sách danh mục.
  Future<void> loadCategories({bool force = false}) async {
    if (_isLoadingCategories) return;
    if (!force && _categories.isNotEmpty) return;

    _isLoadingCategories = true;
    _safeNotify();
    try {
      final result = await _repository.getCategories();
      _categories = result;
    } catch (_) {
      // Giữ danh mục đã tải (nếu có) để không chặn người dùng xem sản phẩm.
    } finally {
      _isLoadingCategories = false;
      _safeNotify();
    }
  }

  /// Tải dữ liệu ban đầu cho Trang chủ (danh mục + trang đầu danh sách).
  Future<void> loadInitial({bool forceCategories = false}) async {
    unawaited(loadCategories(force: forceCategories));
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  /// Làm mới toàn bộ danh sách sản phẩm và danh mục khi kéo xuống.
  Future<void> refresh() async {
    unawaited(loadCategories(force: true));
    await _fetchPage(page: 1, reset: true, isRefresh: true);
  }

  /// Tải trang tiếp theo phục vụ cuộn vô tận.
  Future<void> loadMore() async {
    if (_isLoading || _isRefreshing || _isLoadingMore || !_meta.hasMore) {
      return;
    }
    await _fetchPage(page: _meta.page + 1, reset: false, isRefresh: false);
  }

  /// Cập nhật từ khóa tìm kiếm (có thể chờ debounce).
  void updateQuery(String query, {bool debounce = true}) {
    final trimmed = query.trim();
    if (_filter.normalizedQuery == trimmed) {
      _debounceTimer?.cancel();
      return;
    }
    _filter = _filter.copyWith(query: query);
    _safeNotify();

    _debounceTimer?.cancel();
    if (debounce) {
      _debounceTimer = Timer(searchDebounceDuration, () {
        if (!_disposed) {
          unawaited(_fetchPage(page: 1, reset: true, isRefresh: false));
        }
      });
    } else {
      unawaited(_fetchPage(page: 1, reset: true, isRefresh: false));
    }
  }

  /// Gửi tìm kiếm ngay lập tức khi người dùng nhấn Enter hoặc chọn lịch sử.
  Future<void> submitQuery(String query) async {
    _debounceTimer?.cancel();
    _filter = _filter.copyWith(query: query);
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  /// Chọn hoặc bỏ chọn danh mục nhanh từ hàng ngang Trang chủ.
  Future<void> selectCategory(String? categoryId) async {
    _debounceTimer?.cancel();
    final normalized = categoryId?.trim();
    final nextCategory =
        (normalized == null ||
            normalized.isEmpty ||
            _filter.categoryId == normalized)
        ? null
        : normalized;
    _filter = _filter.copyWith(
      categoryId: nextCategory,
      clearCategory: nextCategory == null,
    );
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  /// Thay đổi thứ tự sắp xếp.
  Future<void> selectSort(ProductSort sort) async {
    if (_filter.sort == sort) return;
    _debounceTimer?.cancel();
    _filter = _filter.copyWith(sort: sort);
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  /// Áp dụng bộ lọc đầy đủ từ bottom sheet.
  Future<void> applyFilter(ProductFilter nextFilter) async {
    _debounceTimer?.cancel();
    _filter = nextFilter;
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  /// Xóa các bộ lọc (giữ hoặc xóa luôn từ khóa tìm kiếm).
  Future<void> clearFilters({bool keepQuery = true}) async {
    _debounceTimer?.cancel();
    _filter = _filter.clearedFilters(keepQuery: keepQuery);
    await _fetchPage(page: 1, reset: true, isRefresh: false);
  }

  Future<void> _fetchPage({
    required int page,
    required bool reset,
    required bool isRefresh,
  }) async {
    final seq = ++_requestSequence;

    if (reset) {
      if (isRefresh) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
      _isLoadingMore = false;
      _errorMessage = null;
      _loadMoreErrorMessage = null;
    } else {
      _isLoadingMore = true;
      _loadMoreErrorMessage = null;
    }
    _safeNotify();

    try {
      final result = await _repository.getProducts(
        filter: _filter,
        page: page,
        pageSize: pageSize,
      );
      if (seq != _requestSequence || _disposed) return;

      if (reset) {
        _items = List<ProductListItem>.unmodifiable(result.items);
      } else {
        final existingIds = _items.map((item) => item.id).toSet();
        final merged = <ProductListItem>[
          ..._items,
          ...result.items.where((item) => !existingIds.contains(item.id)),
        ];
        _items = List<ProductListItem>.unmodifiable(merged);
      }
      _meta = result.meta;
      _hasLoadedOnce = true;
      _errorMessage = null;
      _loadMoreErrorMessage = null;
    } on ApiException catch (error) {
      if (seq != _requestSequence || _disposed) return;
      final message = error.toUserMessage();
      if (reset) {
        _errorMessage = message;
      } else {
        _loadMoreErrorMessage = message;
      }
      _hasLoadedOnce = true;
    } catch (_) {
      if (seq != _requestSequence || _disposed) return;
      const message = 'Không thể tải danh sách tin đăng. Vui lòng thử lại.';
      if (reset) {
        _errorMessage = message;
      } else {
        _loadMoreErrorMessage = message;
      }
      _hasLoadedOnce = true;
    } finally {
      if (seq == _requestSequence && !_disposed) {
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    super.dispose();
  }
}
