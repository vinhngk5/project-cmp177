/// Định dạng số nguyên thành chuỗi ngăn cách hàng nghìn bằng dấu chấm.
///
/// Ví dụ: `420000` -> `"420.000"`, `1500000` -> `"1.500.000"`, `0` -> `"0"`.
String formatVndNumber(int amount) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();

  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    buffer.write(digits[i]);
    if (remaining > 1 && (remaining - 1) % 3 == 0) {
      buffer.write('.');
    }
  }

  return isNegative ? '-$buffer' : buffer.toString();
}

/// Định dạng giá tiền sản phẩm bằng tiếng Việt.
///
/// Ví dụ: `0` -> `"Cho tặng"`, `420000` -> `"420.000 đ"`.
String formatVnd(int amount) {
  if (amount == 0) {
    return 'Cho tặng';
  }
  return '${formatVndNumber(amount)} đ';
}

/// Định dạng số tiền luôn kèm đơn vị `đ`.
///
/// Ví dụ: `0` -> `"0 đ"`, `420000` -> `"420.000 đ"`.
String formatVndPrice(int amount) {
  return '${formatVndNumber(amount)} đ';
}
