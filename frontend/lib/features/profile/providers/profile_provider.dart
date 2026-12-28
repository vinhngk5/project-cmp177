import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../seller/services/seller_repository.dart';
import '../models/profile_models.dart';
import '../services/profile_repository.dart';

/// Quản lý trạng thái hồ sơ cá nhân và thống kê tin đăng của người dùng hiện tại.
class ProfileProvider extends ChangeNotifier {
  ProfileProvider({
    required this._profileRepository,
    this._sellerRepository,
    MyProfile? initialProfile,
  }) : _profile = initialProfile,
       _activeUserId = initialProfile?.id;

  final ProfileRepository _profileRepository;
  final SellerRepository? _sellerRepository;

  String? _activeUserId;
  MyProfile? _profile;
  bool _isLoading = false;
  bool _isSaving = false;
  String? _errorMessage;
  int _availableCount = 0;
  int _soldCount = 0;
  double _reviewAverage = 0;
  int _reviewCount = 0;
  int _loadSequence = 0;
  bool _disposed = false;

  MyProfile? get profile => _profile;
  bool get isLoading => _isLoading;
  bool get isSaving => _isSaving;
  String? get errorMessage => _errorMessage;
  int get availableCount => _availableCount;
  int get soldCount => _soldCount;
  double get reviewAverage => _reviewAverage;
  int get reviewCount => _reviewCount;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Đồng bộ dữ liệu hồ sơ khi phiên đăng nhập thay đổi.
  void syncWithUser(String? userId) {
    final normalized = userId?.trim();
    final effective = (normalized != null && normalized.isNotEmpty)
        ? normalized
        : null;
    if (_activeUserId == effective) return;
    _activeUserId = effective;
    _loadSequence++;

    _profile = null;
    _errorMessage = null;
    _availableCount = 0;
    _soldCount = 0;
    _reviewAverage = 0;
    _reviewCount = 0;
    _isLoading = false;
    _safeNotify();
  }

  /// Tải hồ sơ cá nhân kèm thống kê tin đang bán, đã bán và đánh giá.
  Future<void> loadMyProfile({bool force = false}) async {
    if (_isLoading && !force) return;
    final seq = ++_loadSequence;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final profile = await _profileRepository.getMyProfile();
      if (_disposed || seq != _loadSequence) return;
      _profile = profile;
      _activeUserId = profile.id;
      await _loadStatsInternal(profile.id, seq);
      if (_disposed || seq != _loadSequence) return;
      _isLoading = false;
      _safeNotify();
    } on ApiException catch (error) {
      if (_disposed || seq != _loadSequence) return;
      _isLoading = false;
      _errorMessage = error.toUserMessage();
      _safeNotify();
    } catch (_) {
      if (_disposed || seq != _loadSequence) return;
      _isLoading = false;
      _errorMessage = 'Không thể tải hồ sơ cá nhân. Vui lòng thử lại.';
      _safeNotify();
    }
  }

  /// Chỉ làm mới các con số thống kê tin đăng và điểm đánh giá.
  Future<void> refreshStats() async {
    final userId = _profile?.id ?? _activeUserId;
    if (userId == null || userId.isEmpty) return;
    final seq = _loadSequence;
    await _loadStatsInternal(userId, seq);
    _safeNotify();
  }

  Future<void> _loadStatsInternal(String userId, int seq) async {
    final sellerRepo = _sellerRepository;
    final futures = <Future<void>>[
      () async {
        try {
          final pub = await _profileRepository.getPublicProfile(userId);
          if (_disposed || seq != _loadSequence) return;
          _reviewAverage = pub.reviewAverage;
          _reviewCount = pub.reviewCount;
        } catch (_) {
          // Giữ giá trị hiện tại nếu thống kê đánh giá lỗi tạm thời.
        }
      }(),
      if (sellerRepo != null)
        () async {
          try {
            final res = await sellerRepo.getMyProducts(
              status: 'AVAILABLE',
              page: 1,
              pageSize: 1,
            );
            if (_disposed || seq != _loadSequence) return;
            _availableCount = res.meta.totalItems;
          } catch (_) {
            // Bỏ qua lỗi phụ khi tải số lượng.
          }
        }(),
      if (sellerRepo != null)
        () async {
          try {
            final res = await sellerRepo.getMyProducts(
              status: 'SOLD',
              page: 1,
              pageSize: 1,
            );
            if (_disposed || seq != _loadSequence) return;
            _soldCount = res.meta.totalItems;
          } catch (_) {
            // Bỏ qua lỗi phụ khi tải số lượng.
          }
        }(),
    ];
    await Future.wait(futures);
  }

  /// Cập nhật hồ sơ cá nhân và lưu kết quả mới nhất.
  Future<({bool success, String? errorMessage})> updateMyProfile(
    UpdateMyProfilePayload payload,
  ) async {
    _isSaving = true;
    _safeNotify();
    try {
      final updated = await _profileRepository.updateMyProfile(payload);
      if (!_disposed) {
        _profile = updated;
        _activeUserId = updated.id;
        _errorMessage = null;
      }
      return (success: true, errorMessage: null);
    } on ApiException catch (error) {
      return (success: false, errorMessage: error.toUserMessage());
    } catch (_) {
      return (
        success: false,
        errorMessage: 'Không thể lưu hồ sơ lúc này. Vui lòng thử lại.',
      );
    } finally {
      if (!_disposed) {
        _isSaving = false;
        _safeNotify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
