import 'package:flutter/foundation.dart';

/// Cấu hình dùng chung cho ứng dụng, có thể ghi đè bằng `--dart-define`.
class AppConfig {
  const AppConfig._();

  /// Đường dẫn gốc tới REST API.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '/api/v1',
  );

  /// Bật chế độ dữ liệu mẫu phục vụ trình diễn giao diện.
  static const bool demoMode = bool.fromEnvironment(
    'DEMO_MODE',
    defaultValue: true,
  );

  /// Bật nút đăng nhập nhanh tài khoản demo trên màn hình đăng nhập (mặc định tắt).
  static const bool demoQuickLogin = bool.fromEnvironment(
    'DEMO_QUICK_LOGIN',
    defaultValue: false,
  );

  /// Client ID phục vụ đăng nhập Google.
  static const String googleClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue: '',
  );

  /// Tạo URL WebSocket cho kênh trò chuyện thời gian thực.
  ///
  /// - Khi [baseUrl] bắt đầu bằng `/` trên Web, tự suy ra `ws(s)://<host>[:port]<baseUrl>/ws/chat`.
  /// - Khi [baseUrl] là `http(s)://...`, tự chuyển scheme sang `ws(s)://...`.
  /// - Trên Web, gắn thêm query param `token` khi có access token.
  static String resolveWsUrl({
    String? token,
    String? baseUrl,
    Uri? originUri,
    bool? isWeb,
  }) {
    final effectiveIsWeb = isWeb ?? kIsWeb;
    final cleanBase = _stripTrailingSlashes((baseUrl ?? apiBaseUrl).trim());

    Uri wsUri;
    if (cleanBase.startsWith('http://') || cleanBase.startsWith('https://')) {
      final parsed = Uri.parse(cleanBase);
      final wsScheme = parsed.scheme == 'https' ? 'wss' : 'ws';
      wsUri = parsed.replace(
        scheme: wsScheme,
        path: _appendWsPath(parsed.path),
        queryParameters: null,
        fragment: null,
      );
    } else if (cleanBase.startsWith('ws://') || cleanBase.startsWith('wss://')) {
      final parsed = Uri.parse(cleanBase);
      wsUri = parsed.replace(
        path: _appendWsPath(parsed.path),
        queryParameters: null,
        fragment: null,
      );
    } else if (cleanBase.isEmpty || cleanBase.startsWith('/')) {
      final base = originUri ?? Uri.base;
      if (effectiveIsWeb && base.hasAuthority) {
        final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
        final includePort =
            base.hasPort &&
            !((wsScheme == 'ws' && base.port == 80) ||
                (wsScheme == 'wss' && base.port == 443));
        wsUri = Uri(
          scheme: wsScheme,
          host: base.host,
          port: includePort ? base.port : null,
          path: _appendWsPath(cleanBase),
        );
      } else {
        wsUri = Uri(
          scheme: 'ws',
          host: 'localhost',
          port: 8000,
          path: _appendWsPath(cleanBase),
        );
      }
    } else {
      final base = originUri ?? Uri.base;
      if (effectiveIsWeb && base.hasAuthority) {
        final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
        final includePort =
            base.hasPort &&
            !((wsScheme == 'ws' && base.port == 80) ||
                (wsScheme == 'wss' && base.port == 443));
        wsUri = Uri(
          scheme: wsScheme,
          host: base.host,
          port: includePort ? base.port : null,
          path: _appendWsPath('/$cleanBase'),
        );
      } else {
        wsUri = Uri(
          scheme: 'ws',
          host: 'localhost',
          port: 8000,
          path: _appendWsPath('/$cleanBase'),
        );
      }
    }

    if (effectiveIsWeb && token != null && token.isNotEmpty) {
      wsUri = wsUri.replace(
        queryParameters: <String, String>{
          ...wsUri.queryParameters,
          'token': token,
        },
      );
    }

    return wsUri.toString();
  }

  static final RegExp _backendFilePathPattern = RegExp(
    r'^(?:/api/v1)?(/files/[^/]+/content)$',
  );

  /// Chuẩn hóa đường dẫn ảnh tương đối hoặc tuyệt đối trả về từ máy chủ.
  ///
  /// - Trả `null` nếu [url] rỗng.
  /// - Giữ nguyên URL `data:`, `blob:`, protocol-relative (`//...`) và ảnh CDN ngoài.
  /// - Với URL tệp ảnh từ máy chủ (`/api/v1/files/{id}/content`, kể cả khi có
  ///   origin nội bộ như `http://localhost:8000/...` hoặc `http://backend:8000/...`),
  ///   luôn chuẩn hóa theo [baseUrl] để tải đúng cả qua Web proxy cùng origin
  ///   lẫn khi cấu hình địa chỉ API tùy chỉnh (ví dụ trên Android emulator).
  static String? resolveImageUrl(String? url, {String? baseUrl}) {
    if (url == null) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('data:') ||
        lower.startsWith('blob:') ||
        trimmed.startsWith('//')) {
      return trimmed;
    }

    final cleanBase = _stripTrailingSlashes((baseUrl ?? apiBaseUrl).trim());
    final basePath = _extractBasePath(cleanBase);

    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null) return trimmed;
      final fileSubPath = _extractBackendFileSubPath(parsed.path, basePath);
      if (fileSubPath != null) {
        final querySuffix = parsed.hasQuery ? '?${parsed.query}' : '';
        return '$cleanBase$fileSubPath$querySuffix';
      }
      return trimmed;
    }

    if (trimmed.startsWith('/')) {
      final parsed = Uri.tryParse(trimmed);
      final rawPath = parsed?.path ?? trimmed;
      final querySuffix = (parsed != null && parsed.hasQuery)
          ? '?${parsed.query}'
          : '';
      final fileSubPath = _extractBackendFileSubPath(rawPath, basePath);
      if (fileSubPath != null) {
        return '$cleanBase$fileSubPath$querySuffix';
      }

      if (cleanBase.startsWith('http://') || cleanBase.startsWith('https://')) {
        final parsedBase = Uri.parse(cleanBase);
        final includePort =
            parsedBase.hasPort &&
            !((parsedBase.scheme == 'http' && parsedBase.port == 80) ||
                (parsedBase.scheme == 'https' && parsedBase.port == 443));
        final origin = Uri(
          scheme: parsedBase.scheme,
          host: parsedBase.host,
          port: includePort ? parsedBase.port : null,
        );
        return '$origin$trimmed';
      }
      return trimmed;
    }

    return cleanBase.isEmpty ? '/$trimmed' : '$cleanBase/$trimmed';
  }

  static String _stripTrailingSlashes(String value) {
    var result = value;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static String _extractBasePath(String cleanBase) {
    if (cleanBase.startsWith('http://') || cleanBase.startsWith('https://')) {
      return _stripTrailingSlashes(Uri.tryParse(cleanBase)?.path ?? '');
    }
    return cleanBase;
  }

  static String? _extractBackendFileSubPath(String path, String basePath) {
    if (basePath.isNotEmpty && path.startsWith('$basePath/files/')) {
      final rest = path.substring(basePath.length);
      if (RegExp(r'^/files/[^/]+/content$').hasMatch(rest)) {
        return rest;
      }
    }
    final match = _backendFilePathPattern.firstMatch(path);
    return match?.group(1);
  }

  static String _appendWsPath(String path) {
    final normalized = _stripTrailingSlashes(path);
    if (normalized.endsWith('/ws/chat')) {
      return normalized;
    }
    return normalized.isEmpty ? '/ws/chat' : '$normalized/ws/chat';
  }
}
