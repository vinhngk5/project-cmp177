import 'package:campus_exchange/core/utils/money_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatVndNumber', () {
    test('định dạng số 0 và số nhỏ', () {
      expect(formatVndNumber(0), '0');
      expect(formatVndNumber(5), '5');
      expect(formatVndNumber(999), '999');
    });

    test('ngăn cách hàng nghìn bằng dấu chấm', () {
      expect(formatVndNumber(1000), '1.000');
      expect(formatVndNumber(45000), '45.000');
      expect(formatVndNumber(420000), '420.000');
      expect(formatVndNumber(1500000), '1.500.000');
      expect(formatVndNumber(100000000), '100.000.000');
    });

    test('xử lý số âm đúng định dạng', () {
      expect(formatVndNumber(-420000), '-420.000');
      expect(formatVndNumber(-99), '-99');
    });
  });

  group('formatVnd', () {
    test('trả về Cho tặng khi giá bằng 0', () {
      expect(formatVnd(0), 'Cho tặng');
    });

    test('trả về số tiền kèm đơn vị đ khi lớn hơn 0', () {
      expect(formatVnd(420000), '420.000 đ');
      expect(formatVnd(1500000), '1.500.000 đ');
    });
  });

  group('formatVndPrice', () {
    test('luôn kèm đơn vị đ kể cả khi bằng 0', () {
      expect(formatVndPrice(0), '0 đ');
      expect(formatVndPrice(420000), '420.000 đ');
    });
  });
}
