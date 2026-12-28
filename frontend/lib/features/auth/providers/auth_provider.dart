import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../models/auth_models.dart';
import '../services/auth_repository.dart';

/// Các trạng thái chính của phiên xác thực trong ứng dụng.
enum AuthStatus { initializing, authenticated, unauthenticated, banned }

/// Quản lý trạng thái đăng nhập, thông tin người dùng hiện tại và các thao tác xác thực.
class AuthProvider extends ChangeNotifier {
  AuthProvider({
    required this._repository,
    AuthStatus initialStatus = AuthStatus.initializing,
    AuthUser? initialUser,
    String? initialBanReason,
  }) : _status = initialStatus,
       _user = initialUser,
       _banReason = initialBanReason;

  final AuthRepository _repository;

  AuthStatus _status;
  AuthUser? _user;
  String? _banReason;
  String? _errorMessage;
  String? _errorCode;
  bool _isBusy = false;
  bool _isOffline = false;
  bool _disposed = false;

  AuthStatus get status => _status;
  AuthUser? get user => _user;
  String? get banReason => _banReason;
  String? get errorMessage => _errorMessage;
  String? get errorCode => _errorCode;
  bool get isBusy => _isBusy;
  bool get isOffline => _isOffline;

  bool get isInitializing => _status == AuthStatus.initializing;
  bool get isAuthenticated =>
      _status == AuthStatus.authenticated && _user != null;
  bool get isBanned => _status == AuthStatus.banned;
  bool get isAdmin => _user?.isAdmin ?? false;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Xóa thông báo lỗi tạm thời đang hiển thị.
  void clearError() {
    if (_errorMessage == null && _errorCode == null) return;
    _errorMessage = null;
    _errorCode = null;
    _safeNotify();
  }

  /// Khởi tạo phiên đăng nhập khi mở ứng dụng.
  Future<void> bootstrap() async {
    _status = AuthStatus.initializing;
    _isOffline = false;
    _errorMessage = null;
    _errorCode = null;
    _banReason = null;
    _safeNotify();

    final hasTokens = await _repository.hasTokens();
    if (!hasTokens) {
      _user = null;
      _status = AuthStatus.unauthenticated;
      _safeNotify();
      return;
    }

    try {
      final me = await _repository.getMe();
      if (me.isBanned) {
        markBanned(null);
        return;
      }
      _user = me;
      _status = AuthStatus.authenticated;
      _isOffline = false;
      _safeNotify();
    } on ApiException catch (error) {
      if (error.code.toUpperCase() == 'ACCOUNT_BANNED' ||
          _status == AuthStatus.banned) {
        markBanned(
          error.code.toUpperCase() == 'ACCOUNT_BANNED' ? error.message : _banReason,
        );
        return;
      }

      if (error.isNetworkError ||
          error.isTimeout ||
          (error.statusCode != null && error.statusCode! >= 500)) {
        _isOffline = true;
        _errorCode = error.code;
        _errorMessage = error.toUserMessage();
        _status = AuthStatus.initializing;
        _safeNotify();
        return;
      }

      await _repository.clearLocalSession();
      _user = null;
      _status = AuthStatus.unauthenticated;
      _safeNotify();
    } catch (_) {
      _isOffline = true;
      _errorMessage = 'Không thể kiểm tra phiên đăng nhập. Vui lòng thử lại.';
      _status = AuthStatus.initializing;
      _safeNotify();
    }
  }

  /// Đăng nhập bằng email và mật khẩu.
  Future<bool> login({
    required String email,
    required String password,
  }) async {
    _setBusy(true);
    try {
      final result = await _repository.login(email: email, password: password);
      if (result.user.isBanned) {
        markBanned(null);
        return false;
      }
      _user = result.user;
      _status = AuthStatus.authenticated;
      _banReason = null;
      _isOffline = false;
      _errorMessage = null;
      _errorCode = null;
      return true;
    } on ApiException catch (error) {
      if (error.code.toUpperCase() == 'ACCOUNT_BANNED') {
        markBanned(error.message);
        return false;
      }
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return false;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể đăng nhập lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Đăng ký tài khoản mới.
  Future<RegisterResult?> register({
    required String displayName,
    required String email,
    required String password,
    required String passwordConfirmation,
  }) async {
    _setBusy(true);
    try {
      final result = await _repository.register(
        displayName: displayName,
        email: email,
        password: password,
        passwordConfirmation: passwordConfirmation,
      );
      _errorMessage = null;
      _errorCode = null;
      return result;
    } on ApiException catch (error) {
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return null;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể đăng ký lúc này. Vui lòng thử lại.';
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// Đăng xuất tài khoản và đưa trạng thái về chưa đăng nhập.
  Future<void> logout() async {
    _setBusy(true);
    try {
      await _repository.logout();
    } finally {
      _user = null;
      _banReason = null;
      _errorMessage = null;
      _errorCode = null;
      _isOffline = false;
      _status = AuthStatus.unauthenticated;
      _isBusy = false;
      _safeNotify();
    }
  }

  /// Xác minh email bằng mã xác minh dùng một lần.
  Future<bool> verifyEmail({required String verificationToken}) async {
    _setBusy(true);
    try {
      final verified = await _repository.verifyEmail(
        verificationToken: verificationToken,
      );
      if (verified && _user != null) {
        _user = _user!.copyWith(emailVerified: true);
        await _repository.cacheUser(_user!);
      }
      _errorMessage = null;
      _errorCode = null;
      return verified;
    } on ApiException catch (error) {
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return false;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể xác minh email lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Yêu cầu gửi lại mã xác minh email.
  Future<String?> resendVerification({required String email}) async {
    _setBusy(true);
    try {
      final message = await _repository.resendVerification(email: email);
      _errorMessage = null;
      _errorCode = null;
      return message;
    } on ApiException catch (error) {
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return null;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể gửi lại mã lúc này. Vui lòng thử lại.';
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// Gửi yêu cầu đặt lại mật khẩu.
  Future<String?> forgotPassword({required String email}) async {
    _setBusy(true);
    try {
      final message = await _repository.forgotPassword(email: email);
      _errorMessage = null;
      _errorCode = null;
      return message;
    } on ApiException catch (error) {
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return null;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage =
          'Không thể gửi yêu cầu đặt lại mật khẩu. Vui lòng thử lại.';
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// Xác nhận đặt lại mật khẩu mới.
  Future<bool> resetPassword({
    required String resetToken,
    required String newPassword,
    required String passwordConfirmation,
  }) async {
    _setBusy(true);
    try {
      final reset = await _repository.resetPassword(
        resetToken: resetToken,
        newPassword: newPassword,
        passwordConfirmation: passwordConfirmation,
      );
      _errorMessage = null;
      _errorCode = null;
      return reset;
    } on ApiException catch (error) {
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return false;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể đặt lại mật khẩu lúc này. Vui lòng thử lại.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Đăng nhập nhanh bằng Google ID Token.
  Future<bool> loginWithGoogle({required String idToken}) async {
    _setBusy(true);
    try {
      final result = await _repository.loginWithGoogle(idToken: idToken);
      if (result.user.isBanned) {
        markBanned(null);
        return false;
      }
      _user = result.user;
      _status = AuthStatus.authenticated;
      _banReason = null;
      _isOffline = false;
      _errorMessage = null;
      _errorCode = null;
      return true;
    } on ApiException catch (error) {
      if (error.code.toUpperCase() == 'ACCOUNT_BANNED') {
        markBanned(error.message);
        return false;
      }
      _errorCode = error.code;
      _errorMessage = error.toUserMessage();
      return false;
    } catch (_) {
      _errorCode = 'UNKNOWN_ERROR';
      _errorMessage = 'Không thể đăng nhập bằng Google lúc này.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Chuyển ứng dụng sang trạng thái tài khoản bị khóa.
  void markBanned(String? reason) {
    final trimmedReason = reason?.trim();
    final normalizedReason = (trimmedReason != null && trimmedReason.isNotEmpty)
        ? trimmedReason
        : null;
    if (_status == AuthStatus.banned &&
        (normalizedReason == null || _banReason == normalizedReason)) {
      return;
    }
    _user = null;
    _banReason = normalizedReason ?? _banReason;
    _status = AuthStatus.banned;
    _isBusy = false;
    _isOffline = false;
    _errorCode = 'ACCOUNT_BANNED';
    _errorMessage = null;
    unawaited(_repository.clearLocalSession());
    _safeNotify();
  }

  /// Xử lý khi phiên đăng nhập hết hạn và không thể làm mới.
  void markSessionExpired() {
    if (_status == AuthStatus.banned) return;
    _user = null;
    _status = AuthStatus.unauthenticated;
    _isOffline = false;
    _errorCode = 'TOKEN_EXPIRED';
    _errorMessage = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    unawaited(_repository.clearLocalSession());
    _safeNotify();
  }

  /// Làm mới thông tin người dùng hiện tại từ máy chủ.
  Future<void> refreshMe() async {
    if (_status != AuthStatus.authenticated) return;
    try {
      final me = await _repository.getMe();
      if (me.isBanned) {
        markBanned(null);
        return;
      }
      _user = me;
      _safeNotify();
    } on ApiException catch (error) {
      if (error.code.toUpperCase() == 'ACCOUNT_BANNED' ||
          _status == AuthStatus.banned) {
        markBanned(
          error.code.toUpperCase() == 'ACCOUNT_BANNED' ? error.message : _banReason,
        );
        return;
      }
      if (error.statusCode == 401) {
        markSessionExpired();
      }
    } catch (_) {
      // Giữ nguyên dữ liệu hiện tại nếu lỗi mạng thoáng qua.
    }
  }

  void _setBusy(bool value) {
    if (_isBusy == value) {
      if (value) {
        _errorMessage = null;
        _errorCode = null;
      }
      return;
    }
    _isBusy = value;
    if (value) {
      _errorMessage = null;
      _errorCode = null;
    }
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
