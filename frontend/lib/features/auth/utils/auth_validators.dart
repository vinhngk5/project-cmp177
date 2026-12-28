import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

/// Mức độ mạnh của mật khẩu để hiển thị thanh đánh giá 3 nấc.
class PasswordStrength {
  const PasswordStrength({
    required this.level,
    required this.label,
    required this.hasMinLength,
    required this.hasLetter,
    required this.hasDigit,
  });

  /// Giá trị từ 0 (rỗng) đến 3 (mạnh).
  final int level;
  final String label;
  final bool hasMinLength;
  final bool hasLetter;
  final bool hasDigit;

  bool get meetsRequirement => hasMinLength && hasLetter && hasDigit;

  Color get color {
    switch (level) {
      case 1:
        return AppColors.danger;
      case 2:
        return AppColors.warning;
      case 3:
        return AppColors.success;
      default:
        return AppColors.border;
    }
  }
}

final RegExp _emailPattern = RegExp(
  r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
);
final RegExp _letterPattern = RegExp(r'[A-Za-z]');
final RegExp _digitPattern = RegExp(r'[0-9]');
final RegExp _specialPattern = RegExp(r'[^A-Za-z0-9]');

/// Kiểm tra định dạng email cơ bản.
String? validateEmail(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return 'Vui lòng nhập email.';
  }
  if (!_emailPattern.hasMatch(trimmed)) {
    return 'Email chưa đúng định dạng.';
  }
  return null;
}

/// Kiểm tra tên hiển thị từ 2 đến 50 ký tự.
String? validateDisplayName(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return 'Vui lòng nhập tên hiển thị.';
  }
  if (trimmed.length < 2 || trimmed.length > 50) {
    return 'Tên hiển thị phải từ 2 đến 50 ký tự.';
  }
  return null;
}

/// Kiểm tra mật khẩu khi đăng nhập (không được để trống).
String? validateLoginPassword(String? value) {
  if (value == null || value.isEmpty) {
    return 'Vui lòng nhập mật khẩu.';
  }
  return null;
}

/// Kiểm tra mật khẩu mới: ≥ 8 ký tự, gồm cả chữ và số.
String? validateNewPassword(String? value) {
  final pwd = value ?? '';
  if (pwd.isEmpty) {
    return 'Vui lòng nhập mật khẩu.';
  }
  if (pwd.length < 8) {
    return 'Mật khẩu phải có ít nhất 8 ký tự.';
  }
  if (pwd.length > 128) {
    return 'Mật khẩu không được vượt quá 128 ký tự.';
  }
  if (!_letterPattern.hasMatch(pwd) || !_digitPattern.hasMatch(pwd)) {
    return 'Mật khẩu phải bao gồm cả chữ cái và chữ số.';
  }
  return null;
}

/// Đánh giá độ mạnh mật khẩu theo 3 nấc.
PasswordStrength evaluatePasswordStrength(String password) {
  final hasMinLength = password.length >= 8;
  final hasLetter = _letterPattern.hasMatch(password);
  final hasDigit = _digitPattern.hasMatch(password);
  final hasSpecial = _specialPattern.hasMatch(password);

  if (password.isEmpty) {
    return const PasswordStrength(
      level: 0,
      label: 'Chưa nhập mật khẩu',
      hasMinLength: false,
      hasLetter: false,
      hasDigit: false,
    );
  }

  final meetsBase = hasMinLength && hasLetter && hasDigit;
  if (!meetsBase) {
    return PasswordStrength(
      level: 1,
      label: 'Yếu',
      hasMinLength: hasMinLength,
      hasLetter: hasLetter,
      hasDigit: hasDigit,
    );
  }

  if (password.length >= 10 && (hasSpecial || password.length >= 12)) {
    return PasswordStrength(
      level: 3,
      label: 'Mạnh',
      hasMinLength: hasMinLength,
      hasLetter: hasLetter,
      hasDigit: hasDigit,
    );
  }

  return PasswordStrength(
    level: 2,
    label: 'Trung bình',
    hasMinLength: hasMinLength,
    hasLetter: hasLetter,
    hasDigit: hasDigit,
  );
}

/// Che bớt phần tên email để bảo vệ quyền riêng tư (vd: `vi***@gmail.com`).
String maskEmail(String email) {
  final trimmed = email.trim();
  final atIndex = trimmed.indexOf('@');
  if (atIndex <= 0 || atIndex == trimmed.length - 1) {
    return trimmed;
  }

  final local = trimmed.substring(0, atIndex);
  final domain = trimmed.substring(atIndex);

  if (local.length <= 2) {
    return '${local[0]}***$domain';
  }
  return '${local.substring(0, 2)}***$domain';
}
