import 'package:campus_exchange/core/layout/mobile_frame_wrapper.dart';
import 'package:campus_exchange/core/theme/app_theme.dart';
import 'package:campus_exchange/core/widgets/app_text_field.dart';
import 'package:campus_exchange/core/widgets/condition_chip.dart';
import 'package:campus_exchange/core/widgets/empty_state_view.dart';
import 'package:campus_exchange/core/widgets/error_banner.dart';
import 'package:campus_exchange/core/widgets/rating_stars.dart';
import 'package:campus_exchange/core/widgets/shimmer_skeleton.dart';
import 'package:campus_exchange/core/widgets/status_badge.dart';
import 'package:campus_exchange/core/widgets/user_avatar.dart';
import 'package:campus_exchange/features/auth/widgets/auth_scaffold.dart';
import 'package:campus_exchange/features/shell/main_navigation_shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('MobileFrameWrapper', () {
    testWidgets('desktop > 520px đặt khung đúng 430x900 và override MediaQuery khớp chính xác', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Size? innerSize;
      final childKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MobileFrameWrapper(
            child: Builder(
              key: childKey,
              builder: (context) {
                innerSize = MediaQuery.sizeOf(context);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );

      final actualSize = tester.getSize(find.byKey(childKey));
      expect(innerSize, const Size(430, 900));
      expect(actualSize, const Size(430, 900));
    });

    testWidgets('cửa sổ thấp co giãn khung theo chiều cao và giữ padding/viewInsets còn lại an toàn', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Size? innerSize;
      EdgeInsets? innerPadding;
      EdgeInsets? innerViewInsets;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(900, 600),
              padding: EdgeInsets.only(top: 30, bottom: 10),
              viewInsets: EdgeInsets.only(bottom: 200),
            ),
            child: MobileFrameWrapper(
              child: Builder(
                builder: (context) {
                  innerSize = MediaQuery.sizeOf(context);
                  innerPadding = MediaQuery.paddingOf(context);
                  innerViewInsets = MediaQuery.viewInsetsOf(context);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );

      expect(innerSize, const Size(430, 552));
      expect(innerPadding, const EdgeInsets.only(top: 6, bottom: 0));
      expect(innerViewInsets, const EdgeInsets.only(bottom: 176));
    });

    testWidgets('mobile <= 520px hiển thị toàn màn hình bình thường', (
      tester,
    ) async {
      Size? innerSize;
      final childKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(size: Size(430, 844)),
            child: MobileFrameWrapper(
              child: Builder(
                key: childKey,
                builder: (context) {
                  innerSize = MediaQuery.sizeOf(context);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );

      expect(innerSize, const Size(430, 844));
    });
  });

  testWidgets('ConditionChip và StatusBadge hiển thị đúng nhãn tiếng Việt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Column(
            children: <Widget>[
              ConditionChip(condition: 'NEW'),
              ConditionChip(condition: 'LIKE_NEW'),
              ConditionChip(condition: 'GOOD'),
              ConditionChip(condition: 'FAIR'),
              ConditionChip(condition: 'POOR'),
              StatusBadge(status: 'AVAILABLE'),
              StatusBadge(status: 'SOLD'),
              StatusBadge(status: 'HIDDEN'),
              StatusBadge(status: 'BLOCKED'),
              StatusBadge(status: 'PENDING'),
              StatusBadge(status: 'COMPLETED'),
              StatusBadge(status: 'REJECTED'),
              StatusBadge(status: 'RESOLVED'),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Mới'), findsOneWidget);
    expect(find.text('Như mới'), findsOneWidget);
    expect(find.text('Tốt'), findsOneWidget);
    expect(find.text('Khá'), findsOneWidget);
    expect(find.text('Cũ / có lỗi'), findsOneWidget);
    expect(find.text('Đang bán'), findsOneWidget);
    expect(find.text('Đã bán'), findsOneWidget);
    expect(find.text('Đã ẩn'), findsOneWidget);
    expect(find.text('Bị gỡ'), findsOneWidget);
    expect(find.text('Chờ xử lý'), findsOneWidget);
    expect(find.text('Hoàn tất'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
    expect(find.text('Đã xử lý'), findsOneWidget);
  });

  testWidgets('UserAvatar tạo chữ cái đầu ổn định khi không có ảnh', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Row(
            children: <Widget>[
              UserAvatar(displayName: 'Nguyễn Minh Anh'),
              UserAvatar(displayName: ''),
            ],
          ),
        ),
      ),
    );

    expect(find.text('NA'), findsOneWidget);
    expect(find.text('U'), findsOneWidget);
  });

  testWidgets('RatingStars chế độ chọn sao có vùng chạm >= 48x48 và gọi callback', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: RatingStars(
            rating: 2,
            onChanged: (value) => picked = value,
          ),
        ),
      ),
    );

    final fourthStar = find.byTooltip('4 sao');
    final size = tester.getSize(fourthStar);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    await tester.tap(fourthStar);
    expect(picked, 4);
  });

  testWidgets('EmptyStateView và ErrorBanner gọi đúng callback hành động', (
    tester,
  ) async {
    var actionTapped = false;
    var retryTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: <Widget>[
              ErrorBanner(
                message: 'Lỗi tải dữ liệu',
                onRetry: () => retryTapped = true,
              ),
              EmptyStateView(
                icon: Icons.inbox_outlined,
                title: 'Trống',
                description: 'Chưa có dữ liệu',
                actionLabel: 'Đăng tin',
                onAction: () => actionTapped = true,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Thử lại'));
    await tester.tap(find.text('Đăng tin'));
    expect(retryTapped, isTrue);
    expect(actionTapped, isTrue);
  });

  testWidgets('AppTextField tôn trọng showCounter false dù có maxLength và tự hiện khi null', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Column(
            children: <Widget>[
              AppTextField(
                label: 'Ẩn đếm',
                maxLength: 50,
                showCounter: false,
              ),
              AppTextField(
                label: 'Tự hiện đếm',
                maxLength: 80,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('0/50'), findsNothing);
    expect(find.text('0/80'), findsOneWidget);
  });

  testWidgets('ProductGridSkeleton hỗ trợ EdgeInsetsDirectional không lỗi', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: ProductGridSkeleton(
            itemCount: 4,
            padding: EdgeInsetsDirectional.symmetric(horizontal: 16),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.byType(ProductCardSkeleton), findsWidgets);
  });

  testWidgets('UserAvatar có viền bọc ClipOval tránh lỗi cắt góc trên GPU', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: UserAvatar(
            displayName: 'Lê Thu Hà',
            radius: 36,
            borderColor: Colors.white,
            borderWidth: 3,
          ),
        ),
      ),
    );

    final clipOvalFinder = find.descendant(
      of: find.byType(UserAvatar),
      matching: find.byType(ClipOval),
    );
    expect(clipOvalFinder, findsOneWidget);
    final size = tester.getSize(find.byType(UserAvatar));
    expect(size, const Size(72, 72));
  });

  testWidgets(
    'AuthScaffold cộng thêm bottom inset cho footer và bật icon status bar sáng',
    (tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 892),
            padding: EdgeInsets.only(top: 24, bottom: 48),
          ),
          child: AuthScaffold(
            title: 'Đăng nhập',
            subtitle: 'Mô tả',
            footer: const Text('Liên kết đáy'),
            child: const SizedBox(height: 120),
          ),
        ),
      ),
    );

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);

    final footerPadding = tester.widget<Padding>(
      find.ancestor(
        of: find.text('Liên kết đáy'),
        matching: find.byType(Padding),
      ).first,
    );
    final resolved = footerPadding.padding.resolve(TextDirection.ltr);
    expect(resolved.bottom, 72);
  });

  testWidgets(
    'MainNavigationShell đổi màu icon status bar theo tab Cá nhân',
    (tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MainNavigationShell(
          currentIndex: 3,
          onSelectTab: (_) {},
          child: const SizedBox(),
        ),
      ),
    );
    var region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MainNavigationShell(
          currentIndex: 0,
          onSelectTab: (_) {},
          child: const SizedBox(),
        ),
      ),
    );
    region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.dark);
  });
}
