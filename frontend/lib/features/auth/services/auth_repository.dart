import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/token_storage.dart';
import '../models/auth_models.dart';

/// Tầng giao tiếp với máy chủ và bộ nhớ cục bộ cho toàn bộ luồng xác thực.
class AuthRepository {
  AuthRepository({
    required this.apiClient,
    TokenStorage? tokenStorage,
  }) : tokenStorage = tokenStorage ?? apiClient.tokenStorage;

  final ApiClient apiClient;
  final TokenStorage tokenStorage;

  static final Options _skipAuthOptions = Options(
    extra: const <String, dynamic>{'skipAuth': true},
  );

  /// Kiểm tra thiết bị có đang lưu token phiên đăng nhập hay không.
  Future<bool> hasTokens() => tokenStorage.hasTokens();

  /// Xóa toàn bộ token và thông tin người dùng lưu cục bộ.
  Future<void> clearLocalSession() => tokenStorage.clearAll();

  /// Đọc thông tin người dùng đã lưu gần nhất (nếu có).
  Future<AuthUser?> readCachedUser() async {
    final raw = await tokenStorage.getUserJson();
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AuthUser.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Lưu thông tin người dùng xuống bộ nhớ cục bộ.
  Future<void> cacheUser(AuthUser user) {
    return tokenStorage.saveUserJson(jsonEncode(user.toJson()));
  }

  /// Đăng ký tài khoản mới.
  Future<RegisterResult> register({
    required String displayName,
    required String email,
    required String password,
    required String passwordConfirmation,
  }) async {
    final response = await apiClient.post<RegisterResult>(
      '/auth/register',
      data: <String, dynamic>{
        'display_name': displayName.trim(),
        'email': email.trim().toLowerCase(),
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
      options: _skipAuthOptions,
      fromJson: (json) => RegisterResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    return response.data;
  }

  /// Đăng nhập bằng email và mật khẩu, tự động lưu phiên khi thành công.
  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await apiClient.post<LoginResult>(
      '/auth/login',
      data: <String, dynamic>{
        'email': normalizedEmail,
        'password': password,
      },
      options: _skipAuthOptions,
      fromJson: (json) => LoginResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );

    final result = response.data;
    final enrichedUser = result.user.email.isEmpty
        ? result.user.copyWith(email: normalizedEmail)
        : result.user;

    if (!enrichedUser.isBanned &&
        result.accessToken.isNotEmpty &&
        result.refreshToken.isNotEmpty) {
      await tokenStorage.saveSession(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
        userJson: jsonEncode(enrichedUser.toJson()),
      );
    }

    return LoginResult(
      accessToken: result.accessToken,
      tokenType: result.tokenType,
      expiresIn: result.expiresIn,
      refreshToken: result.refreshToken,
      refreshExpiresAt: result.refreshExpiresAt,
      user: enrichedUser,
    );
  }

  /// Làm mới Access Token và xoay vòng Refresh Token.
  Future<RefreshTokenResult> refresh({String? refreshToken}) async {
    final effectiveRefreshToken =
        refreshToken ?? await tokenStorage.getRefreshToken();
    if (effectiveRefreshToken == null || effectiveRefreshToken.isEmpty) {
      throw const ApiException(
        statusCode: 401,
        code: 'AUTH_INVALID_TOKEN',
        message: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    }

    final response = await apiClient.post<RefreshTokenResult>(
      '/auth/refresh',
      data: <String, dynamic>{'refresh_token': effectiveRefreshToken},
      options: _skipAuthOptions,
      fromJson: (json) => RefreshTokenResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );

    final result = response.data;
    final nextRefreshToken = result.refreshToken.isNotEmpty
        ? result.refreshToken
        : effectiveRefreshToken;

    if (result.accessToken.isNotEmpty) {
      await tokenStorage.saveTokens(
        accessToken: result.accessToken,
        refreshToken: nextRefreshToken,
      );
    }

    return RefreshTokenResult(
      accessToken: result.accessToken,
      tokenType: result.tokenType,
      expiresIn: result.expiresIn,
      refreshToken: nextRefreshToken,
    );
  }

  /// Đăng xuất, thu hồi phiên trên máy chủ và luôn xóa dữ liệu cục bộ.
  Future<void> logout() async {
    try {
      final refreshToken = await tokenStorage.getRefreshToken();
      final accessToken = await tokenStorage.getAccessToken();
      if (refreshToken != null &&
          refreshToken.isNotEmpty &&
          accessToken != null &&
          accessToken.isNotEmpty) {
        await apiClient.post<void>(
          '/auth/logout',
          data: <String, dynamic>{'refresh_token': refreshToken},
          fromJson: (_) {},
        );
      }
    } catch (_) {
      // Bỏ qua lỗi mạng/phiên hết hạn để luôn đảm bảo dọn sạch phiên cục bộ.
    } finally {
      await tokenStorage.clearAll();
    }
  }

  /// Lấy thông tin tài khoản hiện tại từ máy chủ.
  Future<AuthUser> getMe() async {
    final response = await apiClient.get<AuthUser>(
      '/auth/me',
      fromJson: (json) => AuthUser.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
    final user = response.data;
    if (!user.isBanned) {
      await cacheUser(user);
    }
    return user;
  }

  /// Gửi yêu cầu đặt lại mật khẩu qua email.
  Future<String> forgotPassword({required String email}) async {
    final response = await apiClient.post<String>(
      '/auth/password/forgot',
      data: <String, dynamic>{'email': email.trim().toLowerCase()},
      options: _skipAuthOptions,
      fromJson: (json) {
        if (json is Map && json['message'] != null) {
          return json['message'].toString();
        }
        return 'Nếu email hợp lệ, hướng dẫn đặt lại mật khẩu sẽ được gửi.';
      },
    );
    return response.data;
  }

  /// Đặt lại mật khẩu mới bằng mã dùng một lần.
  Future<bool> resetPassword({
    required String resetToken,
    required String newPassword,
    required String passwordConfirmation,
  }) async {
    final response = await apiClient.post<bool>(
      '/auth/password/reset',
      data: <String, dynamic>{
        'reset_token': resetToken.trim(),
        'new_password': newPassword,
        'password_confirmation': passwordConfirmation,
      },
      options: _skipAuthOptions,
      fromJson: (json) {
        if (json is Map) {
          return json['password_reset'] == true;
        }
        return true;
      },
    );
    return response.data;
  }

  /// Xác minh địa chỉ email bằng mã dùng một lần.
  Future<bool> verifyEmail({required String verificationToken}) async {
    final response = await apiClient.post<bool>(
      '/auth/email/verify',
      data: <String, dynamic>{
        'verification_token': verificationToken.trim(),
      },
      options: _skipAuthOptions,
      fromJson: (json) {
        if (json is Map) {
          return json['email_verified'] == true;
        }
        return true;
      },
    );
    return response.data;
  }

  /// Gửi lại mã xác minh email.
  Future<String> resendVerification({required String email}) async {
    final response = await apiClient.post<String>(
      '/auth/email/resend',
      data: <String, dynamic>{'email': email.trim().toLowerCase()},
      options: _skipAuthOptions,
      fromJson: (json) {
        if (json is Map && json['message'] != null) {
          return json['message'].toString();
        }
        return 'Nếu email hợp lệ và chưa xác minh, mã xác minh mới sẽ được gửi.';
      },
    );
    return response.data;
  }

  /// Đăng nhập hoặc đăng ký nhanh bằng Google ID Token.
  Future<LoginResult> loginWithGoogle({required String idToken}) async {
    final response = await apiClient.post<LoginResult>(
      '/auth/oauth/google',
      data: <String, dynamic>{'id_token': idToken.trim()},
      options: _skipAuthOptions,
      fromJson: (json) => LoginResult.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );

    final result = response.data;
    if (!result.user.isBanned &&
        result.accessToken.isNotEmpty &&
        result.refreshToken.isNotEmpty) {
      await tokenStorage.saveSession(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
        userJson: jsonEncode(result.user.toJson()),
      );
    }
    return result;
  }
}
