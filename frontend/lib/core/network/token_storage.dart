import 'package:shared_preferences/shared_preferences.dart';

/// Lưu trữ cục bộ token phiên đăng nhập và thông tin người dùng hiện tại.
class TokenStorage {
  TokenStorage({this._prefs});

  static const String accessTokenKey = 'access_token';
  static const String refreshTokenKey = 'refresh_token';
  static const String userJsonKey = 'user_json';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<String?> getAccessToken() async {
    final prefs = await _getPrefs();
    final value = prefs.getString(accessTokenKey);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<String?> getRefreshToken() async {
    final prefs = await _getPrefs();
    final value = prefs.getString(refreshTokenKey);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<String?> getUserJson() async {
    final prefs = await _getPrefs();
    final value = prefs.getString(userJsonKey);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> saveAccessToken(String token) async {
    final prefs = await _getPrefs();
    await prefs.setString(accessTokenKey, token);
  }

  Future<void> saveRefreshToken(String token) async {
    final prefs = await _getPrefs();
    await prefs.setString(refreshTokenKey, token);
  }

  Future<void> saveUserJson(String userJson) async {
    final prefs = await _getPrefs();
    await prefs.setString(userJsonKey, userJson);
  }

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    final prefs = await _getPrefs();
    await Future.wait(<Future<bool>>[
      prefs.setString(accessTokenKey, accessToken),
      prefs.setString(refreshTokenKey, refreshToken),
    ]);
  }

  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    String? userJson,
  }) async {
    final prefs = await _getPrefs();
    final writes = <Future<bool>>[
      prefs.setString(accessTokenKey, accessToken),
      prefs.setString(refreshTokenKey, refreshToken),
    ];
    if (userJson != null) {
      writes.add(prefs.setString(userJsonKey, userJson));
    }
    await Future.wait(writes);
  }

  Future<bool> hasTokens() async {
    final accessToken = await getAccessToken();
    final refreshToken = await getRefreshToken();
    return accessToken != null || refreshToken != null;
  }

  Future<void> clearTokens() async {
    final prefs = await _getPrefs();
    await Future.wait(<Future<bool>>[
      prefs.remove(accessTokenKey),
      prefs.remove(refreshTokenKey),
    ]);
  }

  Future<void> clearAll() async {
    final prefs = await _getPrefs();
    await Future.wait(<Future<bool>>[
      prefs.remove(accessTokenKey),
      prefs.remove(refreshTokenKey),
      prefs.remove(userJsonKey),
    ]);
  }
}
