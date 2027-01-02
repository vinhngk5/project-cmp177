import 'package:campus_exchange/core/network/api_exception.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiException.fromResponse', () {
    test('giải mã đầy đủ error envelope và meta.request_id', () {
      final exception = ApiException.fromResponse(
        statusCode: 422,
        data: <String, dynamic>{
          'error': <String, dynamic>{
            'code': 'VALIDATION_ERROR',
            'message': 'Dữ liệu chưa hợp lệ.',
            'details': <Map<String, String>>[
              <String, String>{
                'field': 'price_vnd',
                'issue': 'must be >= 0',
              },
            ],
          },
          'meta': <String, dynamic>{'request_id': 'req_abc123'},
        },
        headers: Headers.fromMap(<String, List<String>>{
          'retry-after': <String>['125'],
          'x-request-id': <String>['req_from_header'],
        }),
      );

      expect(exception.statusCode, 422);
      expect(exception.code, 'VALIDATION_ERROR');
      expect(exception.message, 'Dữ liệu chưa hợp lệ.');
      expect(exception.details.length, 1);
      expect(exception.details.first.field, 'price_vnd');
      expect(exception.details.first.issue, 'must be >= 0');
      expect(exception.retryAfterSeconds, 125);
      expect(exception.requestId, 'req_abc123');
      expect(exception.formatRetryAfter(), '02:05');
    });

    test('lấy request_id từ header khi meta không có', () {
      final exception = ApiException.fromResponse(
        statusCode: 429,
        data: <String, dynamic>{
          'error': <String, dynamic>{
            'code': 'RATE_LIMITED',
            'message': 'Too many requests',
          },
        },
        headers: Headers.fromMap(<String, List<String>>{
          'Retry-After': <String>['65'],
          'X-Request-ID': <String>['req_hdr_1'],
        }),
      );

      expect(exception.code, 'RATE_LIMITED');
      expect(exception.retryAfterSeconds, 65);
      expect(exception.requestId, 'req_hdr_1');
      expect(exception.toUserMessage(), contains('01:05'));
    });

    test('xử lý payload rỗng hoặc sai kiểu an toàn', () {
      final exception = ApiException.fromResponse(
        statusCode: 404,
        data: 'not found text',
      );

      expect(exception.statusCode, 404);
      expect(exception.code, 'NOT_FOUND');
      expect(exception.toUserMessage(), isNotEmpty);
    });
  });

  group('ApiException.fromDioException', () {
    test('nhận diện lỗi timeout và lỗi mạng', () {
      final options = RequestOptions(path: '/products');
      final timeoutError = ApiException.fromDioException(
        DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      expect(timeoutError.isNetworkError, isTrue);
      expect(timeoutError.isTimeout, isTrue);
      expect(timeoutError.code, 'NETWORK_TIMEOUT');

      final networkError = ApiException.fromDioException(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(networkError.isNetworkError, isTrue);
      expect(networkError.isTimeout, isFalse);
      expect(networkError.code, 'NETWORK_ERROR');
    });
  });

  group('ApiException.toUserMessage', () {
    test('ánh xạ các mã lỗi phổ biến sang tiếng Việt thân thiện', () {
      const codes = <String>[
        'AUTH_INVALID_CREDENTIALS',
        'ACCOUNT_BANNED',
        'AUTH_EMAIL_NOT_VERIFIED',
        'AUTH_EMAIL_EXISTS',
        'AUTH_EMAIL_DOMAIN_NOT_ALLOWED',
        'RATE_LIMITED',
        'REPORT_RATE_LIMITED',
        'REPORT_ALREADY_PENDING',
        'PRODUCT_NOT_AVAILABLE',
        'PRODUCT_UNAVAILABLE',
        'PRODUCT_ALREADY_COMPLETED',
        'PRODUCT_FORBIDDEN',
        'REVIEW_ALREADY_EXISTS',
        'WISHLIST_SELF_PRODUCT',
        'VALIDATION_ERROR',
        'FILE_TOO_LARGE',
        'FILE_INVALID',
        'FILE_FORBIDDEN',
        'FILE_NOT_FOUND',
        'NETWORK_ERROR',
        'NETWORK_TIMEOUT',
      ];

      for (final code in codes) {
        final ex = ApiException(code: code, message: 'raw $code');
        final msg = ex.toUserMessage();
        expect(msg, isNotEmpty, reason: 'Mã $code phải có thông báo');
        expect(msg, isNot('raw $code'), reason: 'Mã $code nên dùng thông báo Việt hóa');
      }

      const genericNotFound = ApiException(code: 'NOT_FOUND', message: 'not found');
      const productNotFound = ApiException(code: 'PRODUCT_NOT_FOUND', message: 'not found');
      expect(genericNotFound.toUserMessage(), isNot(contains('Tin đăng')));
      expect(productNotFound.toUserMessage(), contains('Tin đăng'));
    });

    test('VALIDATION_ERROR hiển thị tên trường đầu tiên nếu có', () {
      const ex = ApiException(
        code: 'VALIDATION_ERROR',
        message: 'invalid',
        details: <ApiErrorDetail>[
          ApiErrorDetail(field: 'price_vnd', issue: 'must be >= 0'),
        ],
      );

      expect(ex.toUserMessage(), contains('price_vnd'));
    });

    test('mã lỗi lạ giữ lại message từ server khi có', () {
      const ex = ApiException(
        code: 'SOME_FUTURE_CODE',
        message: 'Thông điệp tùy chỉnh từ máy chủ.',
      );

      expect(ex.toUserMessage(), 'Thông điệp tùy chỉnh từ máy chủ.');
    });
  });
}
