import 'package:material_ui/material_ui.dart';

/// Bảng màu thống nhất cho toàn bộ ứng dụng, đảm bảo độ tương phản WCAG AA.
class AppColors {
  const AppColors._();

  // Màu thương hiệu & điểm nhấn
  static const Color primary = Color(0xFF08796B);
  static const Color primaryContainer = Color(0xFFE3F4F1);
  static const Color accent = Color(0xFFFFB020);
  static const Color onAccent = Color(0xFF1F2A2E);

  // Nền, bề mặt & viền
  static const Color background = Color(0xFFF7F6F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE8E6DF);
  static const Color skeleton = Color(0xFFECEAE3);

  // Màu chữ
  static const Color textPrimary = Color(0xFF1F2A2E);
  static const Color textSecondary = Color(0xFF5B686D);

  // Màu trạng thái ngữ nghĩa
  static const Color success = Color(0xFF067647);
  static const Color successContainer = Color(0xFFE7F6EC);

  static const Color warning = Color(0xFFB54708);
  static const Color warningContainer = Color(0xFFFFF4E5);

  static const Color danger = Color(0xFFB42318);
  static const Color dangerContainer = Color(0xFFFDECEC);

  static const Color sold = Color(0xFFC2410C);
  static const Color soldContainer = Color(0xFFFFEDD5);

  static const Color info = Color(0xFF175CD3);
  static const Color infoContainer = Color(0xFFEFF8FF);

  // Màu khu vực quản trị
  static const Color adminCharcoal = Color(0xFF1F2A2E);

  // Bảng màu ổn định cho ảnh đại diện chữ cái đầu (đảm bảo chữ trắng đạt AA)
  static const List<Color> avatarPalette = <Color>[
    Color(0xFF08796B),
    Color(0xFF067647),
    Color(0xFF175CD3),
    Color(0xFFB54708),
    Color(0xFFC2410C),
    Color(0xFF1F2A2E),
    Color(0xFF5B686D),
    Color(0xFFB42318),
  ];
}
