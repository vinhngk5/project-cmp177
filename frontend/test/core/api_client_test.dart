import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_exchange/core/network/api_client.dart';
import 'package:campus_exchange/core/network/api_exception.dart';
import 'package:campus_exchange/core/network/token_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _jsonBody(
  Map<String, dynamic> body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
      ...?headers,
    },
  );
}

void main() {
  late TokenStorage tokenStorage;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tokenStorage = TokenStorage(prefs: await SharedPreferences.getInstance());
  });

  test('gắn Authorization header và giải nén envelope {data, meta}', () async {
    await tokenStorage.saveTokens(
      accessToken: 'access_1',
      refreshToken: 'refresh_1',
    );

    String? receivedAuth;
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        receivedAuth = options.headers['Authorization']?.toString();
        return _jsonBody(<String, dynamic>{
          'data': <String, dynamic>{'id': 'prd_1', 'title': 'Sách'},
          'meta': <String, dynamic>{'request_id': 'req_1'},
        });
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
    );

    final response = await client.get<Map<String, dynamic>>(
      '/products/prd_1',
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );

    expect(receivedAuth, 'Bearer access_1');
    expect(response.data['id'], 'prd_1');
    expect(response.requestId, 'req_1');
    expect(response.statusCode, 200);
  });

  test('refresh token single-flight khi nhiều request cùng nhận 401', () async {
    await tokenStorage.saveTokens(
      accessToken: 'old_access',
      refreshToken: 'old_refresh',
    );

    var refreshCount = 0;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        refreshCount += 1;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return _jsonBody(<String, dynamic>{
          'data': <String, dynamic>{
            'access_token': 'new_access',
            'refresh_token': 'new_refresh',
          },
          'meta': <String, dynamic>{},
        });
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        if (options.headers['Authorization'] == 'Bearer new_access') {
          return _jsonBody(<String, dynamic>{
            'data': <String, dynamic>{'ok': true, 'path': options.path},
            'meta': <String, dynamic>{},
          });
        }
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Token expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
    );

    final results = await Future.wait(<Future<ApiResponse<dynamic>>>[
      client.get<dynamic>('/users/me'),
      client.get<dynamic>('/me/wishlist'),
      client.get<dynamic>('/conversations'),
    ]);

    expect(refreshCount, 1);
    expect(results.every((r) => (r.data as Map)['ok'] == true), isTrue);
    expect(await tokenStorage.getAccessToken(), 'new_access');
    expect(await tokenStorage.getRefreshToken(), 'new_refresh');
  });

  test('gọi onSessionExpired khi refresh thất bại', () async {
    await tokenStorage.saveTokens(
      accessToken: 'expired_access',
      refreshToken: 'bad_refresh',
    );
    var expiredCalled = false;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'AUTH_INVALID_TOKEN',
              'message': 'Refresh invalid',
            },
          },
          statusCode: 401,
        );
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
      onSessionExpired: () => expiredCalled = true,
    );

    await expectLater(
      client.get<dynamic>('/users/me'),
      throwsA(isA<ApiException>()),
    );
    expect(expiredCalled, isTrue);
    expect(await tokenStorage.getAccessToken(), isNull);
    expect(await tokenStorage.getRefreshToken(), isNull);
  });

  test('gọi onAccountBanned khi nhận 403 ACCOUNT_BANNED và không refresh khi /auth/login trả 401', () async {
    var bannedCalled = false;
    var refreshCalled = false;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        refreshCalled = true;
        return _jsonBody(<String, dynamic>{'data': <String, dynamic>{}});
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        if (options.path == '/auth/login') {
          return _jsonBody(
            <String, dynamic>{
              'error': <String, dynamic>{
                'code': 'AUTH_INVALID_CREDENTIALS',
                'message': 'Wrong password',
              },
            },
            statusCode: 401,
          );
        }
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'ACCOUNT_BANNED',
              'message': 'Banned',
            },
          },
          statusCode: 403,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
      onAccountBanned: () => bannedCalled = true,
    );

    await expectLater(
      client.post<dynamic>('/auth/login', data: <String, String>{}),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'AUTH_INVALID_CREDENTIALS',
        ),
      ),
    );
    expect(refreshCalled, isFalse);

    await expectLater(
      client.get<dynamic>('/users/me'),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'ACCOUNT_BANNED'),
      ),
    );
    expect(bannedCalled, isTrue);
  });

  test('đọc header retry-after khi nhận 429', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'RATE_LIMITED',
              'message': 'Too many requests',
            },
          },
          statusCode: 429,
          headers: <String, List<String>>{
            'retry-after': <String>['90'],
          },
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
    );

    await expectLater(
      client.post<dynamic>('/auth/login'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 429)
            .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 90),
      ),
    );
  });

  test('chỉ gọi onSessionExpired một lần khi nhiều request cùng 401 và refresh fail', () async {
    await tokenStorage.saveTokens(
      accessToken: 'expired_access',
      refreshToken: 'bad_refresh',
    );
    var expiredCount = 0;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'AUTH_INVALID_CREDENTIALS',
              'message': 'Refresh invalid',
            },
          },
          statusCode: 401,
        );
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
      onSessionExpired: () => expiredCount += 1,
    );

    final results = await Future.wait<Object?>(<Future<Object?>>[
      client.get<dynamic>('/users/me').then<Object?>((v) => v, onError: (Object e) => e),
      client.get<dynamic>('/me/wishlist').then<Object?>((v) => v, onError: (Object e) => e),
      client.get<dynamic>('/conversations').then<Object?>((v) => v, onError: (Object e) => e),
    ]);

    expect(results.every((r) => r is ApiException), isTrue);
    expect(expiredCount, 1);
    expect(await tokenStorage.getAccessToken(), isNull);
  });

  test('refresh trả 403 ACCOUNT_BANNED chỉ gọi onAccountBanned và không gọi onSessionExpired', () async {
    await tokenStorage.saveTokens(
      accessToken: 'expired_access',
      refreshToken: 'valid_refresh',
    );
    var bannedCount = 0;
    var expiredCount = 0;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'ACCOUNT_BANNED',
              'message': 'Banned',
            },
          },
          statusCode: 403,
        );
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
      onAccountBanned: () => bannedCount += 1,
      onSessionExpired: () => expiredCount += 1,
    );

    await expectLater(
      client.get<dynamic>('/users/me'),
      throwsA(isA<ApiException>()),
    );
    expect(bannedCount, 1);
    expect(expiredCount, 0);
    expect(await tokenStorage.getAccessToken(), isNull);
  });

  test('refresh lỗi mạng hoặc 5xx không xóa token và không gọi onSessionExpired', () async {
    await tokenStorage.saveTokens(
      accessToken: 'expired_access',
      refreshToken: 'valid_refresh',
    );
    var expiredCount = 0;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'SERVICE_UNAVAILABLE',
              'message': 'Temporary outage',
            },
          },
          statusCode: 503,
        );
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
      onSessionExpired: () => expiredCount += 1,
    );

    await expectLater(
      client.get<dynamic>('/users/me'),
      throwsA(isA<ApiException>()),
    );
    expect(expiredCount, 0);
    expect(await tokenStorage.getAccessToken(), 'expired_access');
    expect(await tokenStorage.getRefreshToken(), 'valid_refresh');
  });

  test('request cũ nhận 401 sau khi token đã được làm mới sẽ không gọi refresh lần nữa', () async {
    await tokenStorage.saveTokens(
      accessToken: 'new_access',
      refreshToken: 'new_refresh',
    );
    var refreshCount = 0;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        refreshCount += 1;
        return _jsonBody(<String, dynamic>{
          'data': <String, dynamic>{
            'access_token': 'newer_access',
            'refresh_token': 'newer_refresh',
          },
        });
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        if (options.headers['Authorization'] == 'Bearer new_access') {
          return _jsonBody(<String, dynamic>{
            'data': <String, dynamic>{'ok': true},
          });
        }
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
    );

    final response = await client.get<Map<String, dynamic>>(
      '/users/me',
      options: Options(headers: <String, dynamic>{'Authorization': 'Bearer old_access'}),
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );

    expect(refreshCount, 0);
    expect(response.data['ok'], isTrue);
  });

  test('uploadMultipart clone FormData khi retry sau 401', () async {
    await tokenStorage.saveTokens(
      accessToken: 'old_access',
      refreshToken: 'old_refresh',
    );
    String? retryContentType;

    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        return _jsonBody(<String, dynamic>{
          'data': <String, dynamic>{
            'access_token': 'new_access',
            'refresh_token': 'new_refresh',
          },
        });
      });

    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = _FakeAdapter((options) async {
        if (options.headers['Authorization'] == 'Bearer new_access') {
          retryContentType = options.headers['content-type']?.toString() ??
              options.headers['Content-Type']?.toString();
          return _jsonBody(<String, dynamic>{
            'data': <String, dynamic>{'id': 'file_1'},
          });
        }
        return _jsonBody(
          <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'TOKEN_EXPIRED',
              'message': 'Expired',
            },
          },
          statusCode: 401,
        );
      });

    final client = ApiClient(
      tokenStorage: tokenStorage,
      baseUrl: 'http://test/api/v1',
      dio: dio,
      refreshDio: refreshDio,
    );

    final formData = FormData.fromMap(<String, dynamic>{
      'file': MultipartFile.fromBytes(
        Uint8List.fromList(<int>[1, 2, 3, 4]),
        filename: 'test.png',
      ),
    });

    final response = await client.uploadMultipart<Map<String, dynamic>>(
      '/files/images',
      formData: formData,
      fromJson: (json) => Map<String, dynamic>.from(json as Map),
    );

    expect(response.data['id'], 'file_1');
    expect(retryContentType, contains('multipart/form-data'));
    expect(retryContentType, contains('boundary='));
  });
}
