import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/core/widgets/product_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrapCard(Widget child, {double width = 200}) {
    return MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    );
  }

  testWidgets('hiển thị giá tiền, tình trạng và khu vực', (tester) async {
    await tester.pumpWidget(
      wrapCard(
        const ProductCard(
          title: 'Bàn phím cơ không dây còn rất mới',
          priceVnd: 420000,
          condition: 'LIKE_NEW',
          area: 'KTX Khu A',
        ),
      ),
    );

    expect(find.text('Bàn phím cơ không dây còn rất mới'), findsOneWidget);
    expect(find.text('420.000 đ'), findsOneWidget);
    expect(find.text('Như mới'), findsOneWidget);
    expect(find.text('KTX Khu A'), findsOneWidget);
    expect(find.text('Đã bán'), findsNothing);
    expect(find.text('Cho tặng'), findsNothing);
  });

  testWidgets('hiển thị badge Cho tặng khi giá bằng 0', (tester) async {
    await tester.pumpWidget(
      wrapCard(
        const ProductCard(
          title: 'Tập vở và bút dạ quang chưa dùng',
          priceVnd: 0,
          condition: 'NEW',
          area: 'Cổng sau',
        ),
      ),
    );

    expect(find.text('Cho tặng'), findsOneWidget);
    expect(find.text('0 đ'), findsNothing);
  });

  testWidgets('hiển thị lớp phủ Đã bán khi status là SOLD', (tester) async {
    await tester.pumpWidget(
      wrapCard(
        const ProductCard(
          title: 'Nồi cơm điện mini sinh viên',
          priceVnd: 180000,
          condition: 'GOOD',
          status: 'SOLD',
          area: 'Thủ Đức',
        ),
      ),
    );

    expect(find.text('Đã bán'), findsOneWidget);
    expect(find.text('180.000 đ'), findsOneWidget);
  });

  testWidgets('nút yêu thích kích hoạt callback và có vùng chạm tối thiểu 48x48', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      wrapCard(
        ProductCard(
          title: 'Áo khoác gió trường',
          priceVnd: 120000,
          condition: 'FAIR',
          isFavorite: false,
          onToggleFavorite: () => tapped = true,
        ),
      ),
    );

    final favFinder = find.byIcon(Icons.favorite_border_rounded);
    expect(favFinder, findsOneWidget);

    final inkWellSize = tester.getSize(
      find.ancestor(of: favFinder, matching: find.byType(InkWell)).first,
    );
    expect(inkWellSize.width, greaterThanOrEqualTo(48));
    expect(inkWellSize.height, greaterThanOrEqualTo(48));

    await tester.tap(favFinder);
    expect(tapped, isTrue);
  });

  testWidgets('không overflow ở bề rộng hẹp 180px với chữ dài', (tester) async {
    await tester.pumpWidget(
      wrapCard(
        ProductCard(
          title: 'Tiêu đề rất dài về máy tính cầm tay Casio FX-580VN X kèm bao da',
          priceVnd: 12500000,
          condition: 'POOR',
          status: 'SOLD',
          area: 'Khu vực Ký túc xá Đại học Quốc gia',
          isFavorite: true,
          onToggleFavorite: () {},
        ),
        width: 180,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Đã bán'), findsOneWidget);
    expect(find.text('Cũ / có lỗi'), findsOneWidget);
  });

  testWidgets('không overflow ở bề rộng 160px với textScaler 2.0 và badge Đã bán', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 160,
                child: ProductCard(
                  title: 'Tiêu đề rất dài Casio FX-580VN X',
                  priceVnd: 12500000,
                  condition: 'POOR',
                  status: 'SOLD',
                  area: 'KTX Khu B',
                  isFavorite: true,
                  onToggleFavorite: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('không overflow ở bề rộng 180px với textScaler 1.5 và badge Cho tặng', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 180,
                child: ProductCard(
                  title: 'Sách tham khảo luyện thi đại học cũ',
                  priceVnd: 0,
                  condition: 'LIKE_NEW',
                  area: 'Cổng chính ĐHQG',
                  isFavorite: false,
                  onToggleFavorite: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Cho tặng'), findsOneWidget);
  });
}
