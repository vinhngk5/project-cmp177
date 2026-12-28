import 'package:dio/dio.dart';

/// Chi tiết lỗi theo từng trường dữ liệu trả về từ máy chủ.
class ApiErrorDetail {
  const ApiErrorDetail({
    required this.field,
    required this.issue,
  });

  final String field;
  final String issue;

  factory ApiErrorDetail.fromJson(Map<String, dynamic> json) {
    return ApiErrorDetail(
      field: (json['field'] ?? '').toString(),
      issue: (json['issue'] ?? json['message'] ?? '').toString(),
    );
  }

  Map<String, String> toJson() => <String, String>{
    'field': field,
    'issue': issue,
  };
}

/// Ngoại lệ chuẩn hóa cho mọi lỗi gọi API hoặc lỗi kết nối mạng.
class ApiException implements Exception {
  const ApiException({
    this.statusCode,
    required this.code,
    required this.message,
    this.details = const <ApiErrorDetail>[],
    this.retryAfterSeconds,
    this.requestId,
    this.isNetworkError = false,
    this.isTimeout = false,
  });

  final int? statusCode;
  final String code;
  final String message;
  final List<ApiErrorDetail> details;
  final int? retryAfterSeconds;
  final String? requestId;
  final bool isNetworkError;
  final bool isTimeout;

  /// Phân tích lỗi từ cấu trúc envelope `{ "error": { "code", "message", "details" }, "meta": { "request_id" } }`.
  factory ApiException.fromResponse({
    int? statusCode,
    dynamic data,
    Headers? headers,
    Map<String, dynamic>? headerMap,
    String? fallbackMessage,
  }) {
    String code = _defaultCodeForStatus(statusCode);
    String message = fallbackMessage ?? 'Đã xảy ra lỗi. Vui lòng thử lại sau.';
    List<ApiErrorDetail> details = const <ApiErrorDetail>[];
    String? requestId;

    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final errorObj = map['error'];
      if (errorObj is Map) {
        final errorMap = Map<String, dynamic>.from(errorObj);
        final rawCode = errorMap['code'];
        if (rawCode != null && rawCode.toString().trim().isNotEmpty) {
          code = rawCode.toString().trim();
        }
        final rawMessage = errorMap['message'];
        if (rawMessage != null && rawMessage.toString().trim().isNotEmpty) {
          message = rawMessage.toString().trim();
        }
        final rawDetails = errorMap['details'];
        if (rawDetails is List) {
          details = rawDetails
              .whereType<Map>()
              .map(
                (item) => ApiErrorDetail.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false);
        }
      } else {
        final rawCode = map['code'];
        if (rawCode != null && rawCode.toString().trim().isNotEmpty) {
          code = rawCode.toString().trim();
        }
        final rawMessage = map['message'] ?? map['detail'];
        if (rawMessage != null && rawMessage.toString().trim().isNotEmpty) {
          message = rawMessage.toString().trim();
        }
      }

      final metaObj = map['meta'];
      if (metaObj is Map) {
        final metaRequestId = metaObj['request_id'];
        if (metaRequestId != null &&
            metaRequestId.toString().trim().isNotEmpty) {
          requestId = metaRequestId.toString().trim();
        }
      }
    }

    final retryAfterRaw =
        headers?.value('retry-after') ?? _findHeader(headerMap, 'retry-after');
    final retryAfterSeconds = parseRetryAfterSeconds(retryAfterRaw);

    requestId ??=
        headers?.value('x-request-id') ??
        _findHeader(headerMap, 'x-request-id');

    return ApiException(
      statusCode: statusCode,
      code: code,
      message: message,
      details: details,
      retryAfterSeconds: retryAfterSeconds,
      requestId: requestId,
    );
  }

  /// Chuyển đổi [DioException] sang [ApiException] thống nhất.
  factory ApiException.fromDioException(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiException(
          code: 'NETWORK_TIMEOUT',
          message: 'Kết nối quá thời gian chờ. Vui lòng thử lại.',
          isNetworkError: true,
          isTimeout: true,
        );
      case DioExceptionType.connectionError:
        return const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Không thể kết nối máy chủ. Vui lòng kiểm tra mạng.',
          isNetworkError: true,
        );
      case DioExceptionType.cancel:
        return const ApiException(
          code: 'REQUEST_CANCELLED',
          message: 'Yêu cầu đã bị hủy.',
        );
      case DioExceptionType.badResponse:
        final response = error.response;
        return ApiException.fromResponse(
          statusCode: response?.statusCode,
          data: response?.data,
          headers: response?.headers,
        );
      case DioExceptionType.badCertificate:
        return const ApiException(
          code: 'BAD_CERTIFICATE',
          message: 'Kết nối bảo mật không hợp lệ.',
          isNetworkError: true,
        );
      case DioExceptionType.unknown:
        final response = error.response;
        if (response != null) {
          return ApiException.fromResponse(
            statusCode: response.statusCode,
            data: response.data,
            headers: response.headers,
          );
        }
        return const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Không thể kết nối máy chủ. Vui lòng kiểm tra mạng.',
          isNetworkError: true,
        );
    }
  }

  /// Chuyển mã lỗi sang thông báo tiếng Việt thân thiện cho người dùng.
  String toUserMessage() {
    switch (code.toUpperCase()) {
      case 'AUTH_INVALID_CREDENTIALS':
        return 'Email hoặc mật khẩu chưa đúng. Bạn vui lòng kiểm tra lại.';
      case 'ACCOUNT_BANNED':
        return 'Tài khoản của bạn đã bị khóa do vi phạm quy định.';
      case 'AUTH_EMAIL_NOT_VERIFIED':
        return 'Email chưa được xác minh. Vui lòng kiểm tra hộp thư của bạn.';
      case 'AUTH_EMAIL_EXISTS':
        return 'Email này đã được đăng ký. Bạn hãy thử đăng nhập hoặc dùng email khác.';
      case 'AUTH_EMAIL_DOMAIN_NOT_ALLOWED':
        return 'Vui lòng sử dụng email trường được hỗ trợ để đăng ký.';
      case 'AUTH_REQUIRED':
      case 'TOKEN_EXPIRED':
      case 'UNAUTHORIZED':
      case 'AUTH_INVALID_TOKEN':
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
      case 'FORBIDDEN':
      case 'ADMIN_REQUIRED':
        return 'Bạn không có quyền thực hiện thao tác này.';
      case 'RATE_LIMITED':
      case 'RATE_LIMIT_EXCEEDED':
        final wait = formatRetryAfter();
        if (wait != null) {
          return 'Bạn thao tác hơi nhanh. Vui lòng thử lại sau $wait.';
        }
        return 'Bạn thao tác hơi nhanh. Vui lòng thử lại sau ít phút.';
      case 'REPORT_RATE_LIMITED':
        final wait = formatRetryAfter();
        if (wait != null) {
          return 'Bạn đã gửi quá số lượt báo cáo cho phép hôm nay. Vui lòng thử lại sau $wait.';
        }
        return 'Bạn đã gửi quá số lượt báo cáo cho phép hôm nay. Vui lòng thử lại sau.';
      case 'REPORT_ALREADY_PENDING':
      case 'DUPLICATE_PENDING_REPORT':
        return 'Bạn đã báo cáo tin đăng này trước đó và báo cáo đang chờ xử lý.';
      case 'REPORT_ALREADY_RESOLVED':
        return 'Báo cáo này đã được xử lý trước đó.';
      case 'REPORT_INVALID_TARGET':
        return 'Không thể báo cáo tin đăng này.';
      case 'PRODUCT_NOT_AVAILABLE':
      case 'PRODUCT_UNAVAILABLE':
        return 'Tin đăng này đã bán hoặc không còn khả dụng.';
      case 'PRODUCT_ALREADY_COMPLETED':
        return 'Giao dịch của tin đăng này đã hoàn tất trước đó.';
      case 'PRODUCT_NOT_FOUND':
        return 'Tin đăng không tồn tại hoặc đã bị gỡ.';
      case 'PRODUCT_FORBIDDEN':
        return 'Bạn không có quyền chỉnh sửa hoặc thao tác với tin đăng này.';
      case 'PRODUCT_STATE_CONFLICT':
        return 'Trạng thái tin đăng hiện tại không cho phép thao tác này.';
      case 'PRODUCT_QUERY_INVALID':
        return 'Bộ lọc tìm kiếm chưa hợp lệ. Vui lòng kiểm tra lại.';
      case 'REVIEW_ALREADY_EXISTS':
        return 'Bạn đã đánh giá giao dịch này trước đó.';
      case 'TRANSACTION_STATE_INVALID':
        return 'Trạng thái giao dịch hiện tại không cho phép thao tác này.';
      case 'USER_NOT_FOUND':
        return 'Không tìm thấy thông tin người dùng.';
      case 'CONVERSATION_NOT_FOUND':
        return 'Không tìm thấy cuộc trò chuyện này.';
      case 'REPORT_NOT_FOUND':
        return 'Không tìm thấy báo cáo này.';
      case 'CONFIRMATION_NOT_FOUND':
        return 'Không tìm thấy yêu cầu xác nhận giao dịch.';
      case 'PROFILE_INVALID_DATA':
        return 'Thông tin hồ sơ chưa hợp lệ. Bạn vui lòng kiểm tra lại.';
      case 'CHAT_INVALID_REQUEST':
        return 'Tin nhắn hoặc yêu cầu trò chuyện chưa hợp lệ.';
      case 'AUTH_OAUTH_NOT_CONFIGURED':
        return 'Đăng nhập bằng Google hiện chưa được cấu hình.';
      case 'ADMIN_SELF_BAN_FORBIDDEN':
        return 'Bạn không thể tự khóa tài khoản của chính mình.';
      case 'ADMIN_ACTION_INVALID':
        return 'Hành động quản trị không hợp lệ.';
      case 'FILE_FORBIDDEN':
        return 'Bạn không có quyền truy cập tệp này.';
      case 'FILE_NOT_FOUND':
        return 'Không tìm thấy tệp yêu cầu.';
      case 'FILE_ALREADY_ATTACHED':
        return 'Ảnh này đã được gắn vào tin đăng khác.';
      case 'NOT_FOUND':
        return 'Không tìm thấy dữ liệu yêu cầu.';
      case 'WISHLIST_SELF_PRODUCT':
        return 'Bạn không thể tự thêm tin đăng của chính mình vào yêu thích.';
      case 'VALIDATION_ERROR':
        if (details.isNotEmpty) {
          final first = details.first;
          if (first.field.isNotEmpty && first.issue.isNotEmpty) {
            return 'Dữ liệu chưa hợp lệ ở mục "${first.field}". Vui lòng kiểm tra lại.';
          }
        }
        return 'Dữ liệu gửi lên chưa hợp lệ. Bạn vui lòng kiểm tra lại.';
      case 'FILE_TOO_LARGE':
      case 'PAYLOAD_TOO_LARGE':
        return 'Tệp ảnh vượt quá dung lượng cho phép. Vui lòng chọn ảnh nhỏ hơn.';
      case 'FILE_INVALID':
      case 'UNSUPPORTED_MEDIA_TYPE':
        return 'Định dạng ảnh không hợp lệ. Vui lòng chọn ảnh JPG, PNG hoặc WebP.';
      case 'NETWORK_TIMEOUT':
        return 'Kết nối quá thời gian chờ. Bạn vui lòng thử lại.';
      case 'NETWORK_ERROR':
        return 'Không có kết nối mạng hoặc máy chủ đang tạm gián đoạn.';
      case 'BAD_CERTIFICATE':
        return 'Kết nối bảo mật không hợp lệ. Vui lòng thử lại sau.';
      case 'REQUEST_CANCELLED':
        return 'Yêu cầu đã bị hủy.';
      case 'SERVICE_UNAVAILABLE':
        return 'Hệ thống đang tạm bảo trì. Bạn vui lòng quay lại sau ít phút.';
      case 'INTERNAL_SERVER_ERROR':
        return 'Đã xảy ra lỗi hệ thống. Bạn vui lòng thử lại sau.';
      default:
        if (message.trim().isNotEmpty) {
          return message;
        }
        return 'Đã xảy ra lỗi không mong muốn. Bạn vui lòng thử lại.';
    }
  }

  /// Định dạng thời gian chờ từ header `retry-after` dạng `mm:ss`.
  String? formatRetryAfter() {
    final seconds = retryAfterSeconds;
    if (seconds == null || seconds <= 0) return null;
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = remainingSeconds.toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  /// Phân tích giá trị header `retry-after` (số giây).
  static int? parseRetryAfterSeconds(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    final seconds = int.tryParse(trimmed);
    if (seconds != null) {
      return seconds < 0 ? 0 : seconds;
    }
    return null;
  }

  static String? _findHeader(Map<String, dynamic>? headers, String target) {
    if (headers == null) return null;
    final lowerTarget = target.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerTarget) {
        final value = entry.value;
        if (value is List && value.isNotEmpty) {
          return value.first?.toString();
        }
        return value?.toString();
      }
    }
    return null;
  }

  static String _defaultCodeForStatus(int? statusCode) {
    switch (statusCode) {
      case 400:
        return 'BAD_REQUEST';
      case 401:
        return 'UNAUTHORIZED';
      case 403:
        return 'FORBIDDEN';
      case 404:
        return 'NOT_FOUND';
      case 409:
        return 'CONFLICT';
      case 413:
        return 'FILE_TOO_LARGE';
      case 415:
        return 'FILE_INVALID';
      case 422:
        return 'VALIDATION_ERROR';
      case 429:
        return 'RATE_LIMITED';
      case 503:
        return 'SERVICE_UNAVAILABLE';
      case 500:
        return 'INTERNAL_SERVER_ERROR';
      default:
        return 'UNKNOWN_ERROR';
    }
  }

  @override
  String toString() {
    return 'ApiException(statusCode: $statusCode, code: $code, message: $message, requestId: $requestId)';
  }
}
