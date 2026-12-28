import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import 'api_exception.dart';
import 'token_storage.dart';

/// Kết quả phản hồi đã được giải nén từ cấu trúc `{ "data": ..., "meta": ... }`.
class ApiResponse<T> {
  const ApiResponse({
    required this.data,
    this.meta = const <String, dynamic>{},
    this.statusCode,
    this.requestId,
  });

  final T data;
  final Map<String, dynamic> meta;
  final int? statusCode;
  final String? requestId;
}

/// Lớp gọi REST API dùng `Dio`, hỗ trợ gắn token, giải nén dữ liệu và làm mới phiên single-flight.
class ApiClient {
  ApiClient({
    TokenStorage? tokenStorage,
    String? baseUrl,
    Dio? dio,
    Dio? refreshDio,
    this.onAccountBanned,
    this.onAccountBannedWithReason,
    this.onSessionExpired,
  }) : tokenStorage = tokenStorage ?? TokenStorage(),
       _baseUrl = baseUrl ?? AppConfig.apiBaseUrl {
    _dio =
        dio ??
        Dio(
          BaseOptions(
            baseUrl: _baseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            sendTimeout: kIsWeb ? null : const Duration(seconds: 30),
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        );

    _refreshDio =
        refreshDio ??
        Dio(
          BaseOptions(
            baseUrl: _baseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            sendTimeout: kIsWeb ? null : const Duration(seconds: 30),
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _handleRequest,
        onError: _handleError,
      ),
    );
  }

  final TokenStorage tokenStorage;
  final String _baseUrl;
  final VoidCallback? onAccountBanned;
  final ValueChanged<String?>? onAccountBannedWithReason;
  final VoidCallback? onSessionExpired;

  late final Dio _dio;
  late final Dio _refreshDio;

  Completer<_RefreshResult>? _refreshCompleter;

  static const Set<String> _skipRefreshPaths = <String>{
    '/auth/login',
    '/auth/register',
    '/auth/refresh',
    '/auth/oauth/google',
    '/auth/email/verify',
    '/auth/password/reset',
  };

  /// Truy cập trực tiếp instance [Dio] nếu cần tùy biến nâng cao.
  Dio get dio => _dio;

  Future<void> _handleRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final skipAuth = options.extra['skipAuth'] == true;
    if (!skipAuth && !_hasAuthorizationHeader(options.headers)) {
      final token = await tokenStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  void _notifyAccountBanned(String? reason) {
    final trimmed = reason?.trim();
    final normalized = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    onAccountBannedWithReason?.call(normalized);
    onAccountBanned?.call();
  }

  Future<void> _handleError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final statusCode = error.response?.statusCode;
    final requestOptions = error.requestOptions;

    if (statusCode == 403) {
      final apiError = ApiException.fromDioException(error);
      if (apiError.code.toUpperCase() == 'ACCOUNT_BANNED') {
        _notifyAccountBanned(apiError.message);
      }
      handler.reject(error);
      return;
    }

    final alreadyRetried = requestOptions.extra['_retried'] == true;
    final skipAuth = requestOptions.extra['skipAuth'] == true;
    if (statusCode == 401 &&
        !alreadyRetried &&
        !skipAuth &&
        !_shouldSkipRefresh(requestOptions.path)) {
      final failedAccessToken = _extractBearerToken(requestOptions.headers);
      final refreshResult = await _refreshAccessTokenSingleFlight(
        failedAccessToken: failedAccessToken,
      );
      if (refreshResult.accessToken != null &&
          refreshResult.accessToken!.isNotEmpty) {
        try {
          final retryData = requestOptions.data is FormData
              ? (requestOptions.data as FormData).clone()
              : requestOptions.data;
          final updatedOptions = requestOptions.copyWith(
            data: retryData,
            headers: <String, dynamic>{
              ...requestOptions.headers,
              'Authorization': 'Bearer ${refreshResult.accessToken}',
            },
            extra: <String, dynamic>{
              ...requestOptions.extra,
              '_retried': true,
            },
          );
          final response = await _dio.fetch<dynamic>(updatedOptions);
          handler.resolve(response);
          return;
        } on DioException catch (retryError) {
          if (retryError.response?.statusCode == 403) {
            final apiError = ApiException.fromDioException(retryError);
            if (apiError.code.toUpperCase() == 'ACCOUNT_BANNED') {
              _notifyAccountBanned(apiError.message);
            }
          }
          handler.reject(retryError);
          return;
        }
      }
      if (refreshResult.status == _RefreshStatus.transientFailure) {
        handler.reject(
          refreshResult.error ??
              DioException(
                requestOptions: requestOptions,
                type: DioExceptionType.connectionError,
                error: 'REFRESH_TRANSIENT_FAILURE',
              ),
        );
        return;
      }
      if (refreshResult.status == _RefreshStatus.accountBanned &&
          refreshResult.error != null) {
        handler.reject(refreshResult.error!);
        return;
      }
    }

    handler.reject(error);
  }

  Future<_RefreshResult> _refreshAccessTokenSingleFlight({
    String? failedAccessToken,
  }) async {
    final existing = _refreshCompleter;
    if (existing != null) {
      return existing.future;
    }

    final completer = Completer<_RefreshResult>();
    _refreshCompleter = completer;

    try {
      final currentAccessToken = await tokenStorage.getAccessToken();
      if (currentAccessToken != null &&
          currentAccessToken.isNotEmpty &&
          failedAccessToken != null &&
          failedAccessToken.isNotEmpty &&
          currentAccessToken != failedAccessToken) {
        final result = _RefreshResult.success(currentAccessToken);
        completer.complete(result);
        return result;
      }

      final refreshToken = await tokenStorage.getRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        await tokenStorage.clearTokens();
        onSessionExpired?.call();
        completer.complete(_RefreshResult.sessionExpired);
        return _RefreshResult.sessionExpired;
      }

      final response = await _refreshDio.post<dynamic>(
        '/auth/refresh',
        data: <String, String>{'refresh_token': refreshToken},
      );

      final unwrapped = _unwrapEnvelope(response);
      if (unwrapped.data is! Map) {
        await tokenStorage.clearTokens();
        onSessionExpired?.call();
        completer.complete(_RefreshResult.sessionExpired);
        return _RefreshResult.sessionExpired;
      }

      final dataMap = Map<String, dynamic>.from(unwrapped.data as Map);
      final newAccessToken = dataMap['access_token']?.toString();
      final newRefreshToken =
          dataMap['refresh_token']?.toString() ?? refreshToken;

      if (newAccessToken == null || newAccessToken.isEmpty) {
        await tokenStorage.clearTokens();
        onSessionExpired?.call();
        completer.complete(_RefreshResult.sessionExpired);
        return _RefreshResult.sessionExpired;
      }

      await tokenStorage.saveTokens(
        accessToken: newAccessToken,
        refreshToken: newRefreshToken,
      );
      final result = _RefreshResult.success(newAccessToken);
      completer.complete(result);
      return result;
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      if (statusCode == 403) {
        final apiError = ApiException.fromDioException(error);
        if (apiError.code.toUpperCase() == 'ACCOUNT_BANNED') {
          await tokenStorage.clearTokens();
          _notifyAccountBanned(apiError.message);
          final result = _RefreshResult.accountBanned(error);
          completer.complete(result);
          return result;
        }
      }

      if (statusCode == 401 || statusCode == 403) {
        await tokenStorage.clearTokens();
        onSessionExpired?.call();
        completer.complete(_RefreshResult.sessionExpired);
        return _RefreshResult.sessionExpired;
      }

      // Lỗi mạng tạm thời hoặc 5xx không nên xóa phiên đăng nhập đang hợp lệ.
      final result = _RefreshResult.transientFailure(error);
      completer.complete(result);
      return result;
    } catch (_) {
      final result = _RefreshResult.transientFailure();
      completer.complete(result);
      return result;
    } finally {
      _refreshCompleter = null;
    }
  }

  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      () => _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      () => _dio.post<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  Future<ApiResponse<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      () => _dio.put<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  Future<ApiResponse<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      () => _dio.patch<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  Future<ApiResponse<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      () => _dio.delete<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  /// Tải lên dữ liệu multipart (tương thích Web lẫn Android, không dùng `dart:io`).
  Future<ApiResponse<T>> uploadMultipart<T>(
    String path, {
    required FormData formData,
    ProgressCallback? onSendProgress,
    T Function(dynamic json)? fromJson,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final mergedOptions = (options ?? Options()).copyWith(
      contentType: 'multipart/form-data',
    );
    return _request<T>(
      () => _dio.post<dynamic>(
        path,
        data: formData,
        onSendProgress: onSendProgress,
        options: mergedOptions,
        cancelToken: cancelToken,
      ),
      fromJson: fromJson,
    );
  }

  Future<ApiResponse<T>> _request<T>(
    Future<Response<dynamic>> Function() send, {
    T Function(dynamic json)? fromJson,
  }) async {
    try {
      final response = await send();
      final unwrapped = _unwrapEnvelope(response);
      final parsedData = fromJson != null
          ? fromJson(unwrapped.data)
          : unwrapped.data as T;
      return ApiResponse<T>(
        data: parsedData,
        meta: unwrapped.meta,
        statusCode: unwrapped.statusCode,
        requestId: unwrapped.requestId,
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  ApiResponse<dynamic> _unwrapEnvelope(Response<dynamic> response) {
    final raw = response.data;
    final headerRequestId = response.headers.value('x-request-id');

    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final metaObj = map['meta'];
      final meta = metaObj is Map
          ? Map<String, dynamic>.from(metaObj)
          : const <String, dynamic>{};
      final requestId = meta['request_id']?.toString() ?? headerRequestId;

      if (map.containsKey('data')) {
        return ApiResponse<dynamic>(
          data: map['data'],
          meta: meta,
          statusCode: response.statusCode,
          requestId: requestId,
        );
      }

      return ApiResponse<dynamic>(
        data: map,
        meta: meta,
        statusCode: response.statusCode,
        requestId: requestId,
      );
    }

    return ApiResponse<dynamic>(
      data: raw,
      statusCode: response.statusCode,
      requestId: headerRequestId,
    );
  }

  bool _hasAuthorizationHeader(Map<String, dynamic> headers) {
    for (final key in headers.keys) {
      if (key.toLowerCase() == 'authorization') {
        final value = headers[key];
        return value != null && value.toString().trim().isNotEmpty;
      }
    }
    return false;
  }

  String? _extractBearerToken(Map<String, dynamic> headers) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'authorization') {
        final value = entry.value?.toString().trim() ?? '';
        if (value.toLowerCase().startsWith('bearer ')) {
          return value.substring(7).trim();
        }
      }
    }
    return null;
  }

  bool _shouldSkipRefresh(String rawPath) {
    var path = rawPath.trim();
    final parsed = Uri.tryParse(path);
    if (parsed != null) {
      path = parsed.path;
    }

    var normalizedBase = _baseUrl.trim();
    while (normalizedBase.endsWith('/')) {
      normalizedBase = normalizedBase.substring(0, normalizedBase.length - 1);
    }
    if (normalizedBase.startsWith('http://') ||
        normalizedBase.startsWith('https://')) {
      final basePath = Uri.tryParse(normalizedBase)?.path ?? '';
      if (basePath.isNotEmpty && path.startsWith(basePath)) {
        path = path.substring(basePath.length);
      }
    } else if (normalizedBase.isNotEmpty && path.startsWith(normalizedBase)) {
      path = path.substring(normalizedBase.length);
    }

    if (!path.startsWith('/')) {
      path = '/$path';
    }
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    return _skipRefreshPaths.contains(path);
  }
}

enum _RefreshStatus { success, sessionExpired, accountBanned, transientFailure }

class _RefreshResult {
  const _RefreshResult._(this.status, {this.accessToken, this.error});

  factory _RefreshResult.success(String accessToken) =>
      _RefreshResult._(_RefreshStatus.success, accessToken: accessToken);

  factory _RefreshResult.accountBanned([DioException? error]) =>
      _RefreshResult._(_RefreshStatus.accountBanned, error: error);

  factory _RefreshResult.transientFailure([DioException? error]) =>
      _RefreshResult._(_RefreshStatus.transientFailure, error: error);

  static const _RefreshResult sessionExpired = _RefreshResult._(
    _RefreshStatus.sessionExpired,
  );

  final _RefreshStatus status;
  final String? accessToken;
  final DioException? error;
}
