/// Thông tin tài khoản người dùng trả về từ các API xác thực.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.displayName,
    this.email = '',
    required this.status,
    required this.role,
    this.emailVerified = false,
    this.createdAt,
  });

  final String id;
  final String displayName;
  final String email;
  final String status;
  final String role;
  final bool emailVerified;
  final DateTime? createdAt;

  /// Kiểm tra tài khoản có quyền quản trị viên hay không.
  bool get isAdmin => role.toUpperCase() == 'ADMIN';

  /// Kiểm tra tài khoản có đang bị khóa hay không.
  bool get isBanned => status.toUpperCase() == 'BANNED';

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at']?.toString();
    final parsedCreatedAt =
        (rawCreatedAt != null && rawCreatedAt.trim().isNotEmpty)
        ? DateTime.tryParse(rawCreatedAt.trim())?.toUtc()
        : null;

    return AuthUser(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      status: (json['status'] ?? 'ACTIVE').toString().toUpperCase(),
      role: (json['role'] ?? 'USER').toString().toUpperCase(),
      emailVerified: json['email_verified'] == true,
      createdAt: parsedCreatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'display_name': displayName,
      'email': email,
      'status': status,
      'role': role,
      'email_verified': emailVerified,
      if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    };
  }

  AuthUser copyWith({
    String? id,
    String? displayName,
    String? email,
    String? status,
    String? role,
    bool? emailVerified,
    DateTime? createdAt,
    bool clearCreatedAt = false,
  }) {
    return AuthUser(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      status: status ?? this.status,
      role: role ?? this.role,
      emailVerified: emailVerified ?? this.emailVerified,
      createdAt: clearCreatedAt ? null : (createdAt ?? this.createdAt),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthUser &&
        other.id == id &&
        other.displayName == displayName &&
        other.email == email &&
        other.status == status &&
        other.role == role &&
        other.emailVerified == emailVerified &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    displayName,
    email,
    status,
    role,
    emailVerified,
    createdAt,
  );

  @override
  String toString() {
    return 'AuthUser(id: $id, displayName: $displayName, email: $email, role: $role, status: $status, emailVerified: $emailVerified)';
  }
}

/// Kết quả trả về từ API đăng nhập hoặc đăng nhập Google.
class LoginResult {
  const LoginResult({
    required this.accessToken,
    this.tokenType = 'Bearer',
    required this.expiresIn,
    required this.refreshToken,
    this.refreshExpiresAt,
    required this.user,
  });

  final String accessToken;
  final String tokenType;
  final int expiresIn;
  final String refreshToken;
  final DateTime? refreshExpiresAt;
  final AuthUser user;

  factory LoginResult.fromJson(Map<String, dynamic> json) {
    final rawExpiresIn = json['expires_in'];
    final expiresIn = rawExpiresIn is int
        ? rawExpiresIn
        : int.tryParse(rawExpiresIn?.toString() ?? '') ?? 0;

    final rawRefreshExpiresAt = json['refresh_expires_at']?.toString();
    final refreshExpiresAt =
        (rawRefreshExpiresAt != null && rawRefreshExpiresAt.trim().isNotEmpty)
        ? DateTime.tryParse(rawRefreshExpiresAt.trim())?.toUtc()
        : null;

    final rawUser = json['user'];
    final userMap = rawUser is Map
        ? Map<String, dynamic>.from(rawUser)
        : <String, dynamic>{};

    return LoginResult(
      accessToken: (json['access_token'] ?? '').toString(),
      tokenType: (json['token_type'] ?? 'Bearer').toString(),
      expiresIn: expiresIn,
      refreshToken: (json['refresh_token'] ?? '').toString(),
      refreshExpiresAt: refreshExpiresAt,
      user: AuthUser.fromJson(userMap),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'access_token': accessToken,
      'token_type': tokenType,
      'expires_in': expiresIn,
      'refresh_token': refreshToken,
      if (refreshExpiresAt != null)
        'refresh_expires_at': refreshExpiresAt!.toUtc().toIso8601String(),
      'user': user.toJson(),
    };
  }
}

/// Kết quả trả về từ API đăng ký tài khoản mới.
class RegisterResult {
  const RegisterResult({
    required this.user,
    this.verificationRequired = false,
  });

  final AuthUser user;
  final bool verificationRequired;

  factory RegisterResult.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    final userMap = rawUser is Map
        ? Map<String, dynamic>.from(rawUser)
        : <String, dynamic>{};

    return RegisterResult(
      user: AuthUser.fromJson(userMap),
      verificationRequired: json['verification_required'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'user': user.toJson(),
      'verification_required': verificationRequired,
    };
  }
}

/// Kết quả trả về từ API làm mới phiên đăng nhập.
class RefreshTokenResult {
  const RefreshTokenResult({
    required this.accessToken,
    this.tokenType = 'Bearer',
    required this.expiresIn,
    required this.refreshToken,
  });

  final String accessToken;
  final String tokenType;
  final int expiresIn;
  final String refreshToken;

  factory RefreshTokenResult.fromJson(Map<String, dynamic> json) {
    final rawExpiresIn = json['expires_in'];
    final expiresIn = rawExpiresIn is int
        ? rawExpiresIn
        : int.tryParse(rawExpiresIn?.toString() ?? '') ?? 0;

    return RefreshTokenResult(
      accessToken: (json['access_token'] ?? '').toString(),
      tokenType: (json['token_type'] ?? 'Bearer').toString(),
      expiresIn: expiresIn,
      refreshToken: (json['refresh_token'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'access_token': accessToken,
      'token_type': tokenType,
      'expires_in': expiresIn,
      'refresh_token': refreshToken,
    };
  }
}
