# Định Hướng Phong Cách Giao Diện — Chợ Đồ Cũ Sinh Viên

> Tài liệu đề xuất cho team Flutter (TV2–TV4). Bám theo `docs/SRS.md` mục 9 (quy ước UI, wireframe) và `docs/API.md`. Đây là **định hướng thiết kế**, không phải pixel-perfect; Figma vẫn là deliverable chính.

---

## 1. Tinh thần thiết kế

**Từ khóa:** *Gần gũi · Tin cậy · Tươi sáng · Gọn gàng* — cảm giác một "góc chợ trong khuôn viên trường", không phải sàn thương mại điện tử nặng nề.

| Nguyên tắc | Ý nghĩa khi thiết kế |
|---|---|
| **Ảnh là nhân vật chính** | Đồ cũ bán nhờ ảnh. Card sản phẩm ưu tiên ảnh lớn, ít chữ, giá nổi bật. |
| **Tin cậy hiển thị rõ** | Giao dịch C2C dễ lo lắng → luôn thấy tên người bán, đánh giá sao, khu vực chung, mẹo giao dịch an toàn. |
| **Thân thiện, không phô trương** | Bo góc mềm, màu dịu, câu chữ xưng "bạn", có chút hài hước nhẹ ở empty state. |
| **Một tay vẫn dùng được** | Hành động chính ở nửa dưới màn hình, vùng chạm ≥ 48×48dp (SRS 9.1). |
| **Không chỉ dựa vào màu** | Trạng thái luôn có icon + chữ kèm màu (SRS 9.1: Input/Accessibility). |

> Cố ý **không dùng cam đỏ** (Shopee/Chợ Tốt) để app có nhận diện riêng. Chọn **xanh teal** gợi "tái sử dụng / xanh / tin cậy", kèm **vàng nắng** làm điểm nhấn ấm.

---

## 2. Bảng màu (đã kiểm tra tương phản WCAG AA)

| Vai trò | Tên | Hex | Dùng cho |
|---|---|---|---|
| Primary | Teal đậm | `#08796B` | Nút chính, tab đang chọn, link, AppBar accent |
| Primary container | Teal nhạt | `#E3F4F1` | Nền chip chọn, banner nhẹ, bubble chat của mình |
| Accent | Vàng nắng | `#FFB020` | Nút "Đăng tin" nổi, sao đánh giá, badge "Cho tặng" |
| Background | Kem ấm | `#F7F6F2` | Nền toàn app (dịu mắt hơn trắng tinh) |
| Surface | Trắng | `#FFFFFF` | Card, bottom sheet, ô nhập |
| Text chính | Than xanh | `#1F2A2E` | Tiêu đề, nội dung |
| Text phụ | Xám xanh | `#5B686D` | Mô tả, thời gian, placeholder |
| Success | Xanh lá | `#067647` (nền `#E7F6EC`) | Đang bán, đã xác minh |
| Warning | Cam đất | `#B54708` (nền `#FFF4E5`) | Đang chờ xử lý, "Đã ẩn" |
| Danger | Đỏ | `#B42318` | Xóa, báo cáo, bị khóa, lỗi |
| Sold | Cam cháy | `#C2410C` | Badge "Đã bán" |

**Tỉ lệ tương phản đã tính:** Primary/Trắng **5.31:1** · Text chính/Nền **13.59:1** · Text phụ/Nền **5.33:1** · Text trên Vàng nắng **8.04:1** · Danger/Trắng **6.57:1** — tất cả đạt ≥ 4.5:1.

> Lưu ý: chữ **trắng trên vàng nắng** không đạt AA — trên nền vàng luôn dùng chữ than xanh `#1F2A2E`.

---

## 3. Typography, hình khối, chuyển động

- **Font:** `Be Vietnam Pro` (Google Fonts) — thiết kế tối ưu dấu tiếng Việt, hiển thị đẹp ở cỡ nhỏ. Dự phòng: `Roboto`.
- **Thang chữ:** Tiêu đề màn 22/700 · Tiêu đề section 18/600 · Nội dung 15/400 · Phụ 13/400 · Giá 18–22/700 (màu Primary). Cho phép phóng chữ hệ thống (không cố định cứng chiều cao).
- **Bo góc:** Card 16 · Nút 14 · Chip 999 (pill) · Ảnh sản phẩm 12 · Bottom sheet 24 (góc trên).
- **Đổ bóng:** Rất nhẹ (`blur 12, y 2, opacity 6%`) hoặc viền 1px `#E8E6DF` thay bóng — tránh nặng nề.
- **Khoảng cách:** Lưới 8dp; lề màn hình 16dp; khoảng cách giữa card 12dp.
- **Icon:** Material Symbols Rounded, độ dày 400, đồng bộ toàn app.
- **Chuyển động:** 150–250ms, `easeOutCubic`; tim yêu thích "nảy" nhẹ; skeleton shimmer cho list; Hero transition ảnh từ card → chi tiết.

### Gợi ý `ThemeData` (Material 3)
```dart
final theme = ThemeData(
  useMaterial3: true,
  fontFamily: 'BeVietnamPro',
  scaffoldBackgroundColor: const Color(0xFFF7F6F2),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF08796B),
    primary: const Color(0xFF08796B),
    secondary: const Color(0xFFFFB020),
    surface: Colors.white,
    error: const Color(0xFFB42318),
  ),
  cardTheme: CardThemeData(
    elevation: 0,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFE8E6DF)),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
);
```

---

## 4. Thành phần dùng chung (UI Kit — TV2 sở hữu)

| Thành phần | Cách trang trí |
|---|---|
| **ProductCard** | Ảnh tỉ lệ 4:5 bo 12 → tiêu đề 2 dòng → **giá màu Primary đậm** → hàng nhỏ: chip tình trạng + khu vực. Tim yêu thích góc trên phải trong vòng tròn trắng mờ. Giá `0đ` hiện badge vàng **"Cho tặng"**. |
| **Chip tình trạng** | Mới = xanh lá · Như mới = teal · Tốt = xanh dương nhạt · Khá = vàng nhạt · Cũ/có lỗi = cam nhạt (kèm chữ, không chỉ màu). |
| **Badge trạng thái tin** | Đang bán (xanh lá) · Đã bán (cam cháy, phủ mờ ảnh) · Đã ẩn (xám) · Bị gỡ (đỏ). |
| **Avatar** | Tròn; chưa có ảnh → chữ cái đầu tên trên nền màu sinh từ hash tên (nhất quán mỗi người). |
| **Sao đánh giá** | Vàng nắng `#FFB020`, kèm số trung bình + số lượt. |
| **Skeleton** | Khối xám ấm `#ECEAE3` shimmer, đúng hình dạng card thật. |
| **Empty state** | Minh họa đường nét đơn giản + 1 câu thân thiện + CTA (xem mục 6). |
| **Error banner** | Nền đỏ rất nhạt, icon cảnh báo, nút **Thử lại**; giữ nguyên dữ liệu người dùng đã nhập. |
| **Snackbar** | Nổi, bo 14, icon theo loại; dùng thông báo chuẩn `MSG-xx` (SRS 15.5). |

---

## 5. Điều hướng chung

**BottomNavigationBar 4 tab** (SRS 9.1): `Trang chủ · Đăng tin · Tin nhắn · Cá nhân`.
- Dùng `NavigationBar` Material 3; tab đang chọn có pill Primary container.
- Tab **Đăng tin** là nút tròn nổi **vàng nắng** ở giữa (icon `+`, chữ than xanh) → nhấn mạnh hành động cốt lõi của chợ.
- Tab **Tin nhắn** có chấm đỏ + số tin chưa đọc (`unread_count` từ API).
- Tab **Admin** (chỉ khi `role == ADMIN`) nằm trong menu Cá nhân, không chiếm tab chính.

---

## 6. Thiết kế từng trang

### 6.1. Splash — kiểm tra phiên
- Nền Primary `#08796B` toàn màn hình, logo trắng ở giữa (hình túi/tag đồ cũ có dấu tích), tên app trắng 24/700.
- Dưới cùng: spinner mảnh màu vàng + dòng "Đang kiểm tra phiên…".
- Offline → hiện icon wifi gạch chéo + nút **Thử lại** (MSG-03).

### 6.2. Đăng nhập
- Nửa trên: nền Primary bo cong đáy, logo + câu chào "Chào bạn quay lại 👋".
- Nửa dưới: card trắng nổi chồng lên (bo 24 góc trên) chứa form: Email, Mật khẩu (nút ẩn/hiện), link *Quên mật khẩu?* căn phải.
- Nút **Đăng nhập** Primary full-width cao 52. Dưới có vạch "hoặc" + nút **Tiếp tục với Google** viền xám, logo Google (khớp `POST /auth/oauth/google`).
- Lỗi sai mật khẩu: viền ô đỏ + icon + dòng chữ đỏ (MSG-01); `429` hiện đồng hồ "Thử lại sau mm:ss" từ `Retry-After`.

### 6.3. Đăng ký
- Cùng bố cục với Đăng nhập để quen mắt. Form: Tên hiển thị, Email, Mật khẩu, Xác nhận mật khẩu.
- Thanh **độ mạnh mật khẩu** 3 nấc (đỏ → vàng → xanh) + checklist nhỏ "≥ 8 ký tự, có chữ và số".
- Nếu app bật giới hạn domain (`AUTH_EMAIL_DOMAIN_NOT_ALLOWED`) hiện gợi ý "Dùng email trường (vd. @…edu.vn)".

### 6.4. Xác minh email
- Minh họa phong thư có dấu tích ở giữa, tiêu đề "Kiểm tra hộp thư của bạn", hiển thị email đã gửi (che bớt: `vi***@gmail.com`).
- Ô nhập mã dán được; nút **Xác minh**; nút phụ **Gửi lại mã** có đếm ngược 60s (khớp rate limit `email/resend`).
- Thành công: hiệu ứng tích xanh lá + tự chuyển vào Trang chủ.

### 6.5. Quên / Đặt lại mật khẩu
- Giao diện tối giản, nền kem, icon ổ khóa lớn. Bước 1 nhập email → thông báo trung tính ("Nếu email hợp lệ, hướng dẫn sẽ được gửi") đúng như backend để không lộ email có tồn tại hay không. Bước 2 nhập mã + mật khẩu mới.

### 6.6. Trang chủ (Home)
- **Header:** lời chào nhỏ "Hôm nay bạn tìm gì?" + ô tìm kiếm bo pill, icon kính lúp, nút bộ lọc bên phải (chấm Primary khi đang có lọc).
- **Danh mục:** hàng ngang cuộn, 8 danh mục = icon tròn nền Primary container + nhãn 2 dòng (Sách & GT, Điện tử, Học tập, Phòng trọ, Quần áo, Xe, Thể thao, Khác). Danh mục đang chọn đổi sang nền Primary + icon trắng.
- **Lưới sản phẩm:** 2 cột, ProductCard (mục 4), khoảng cách 12. Kéo xuống tải thêm (phân trang), cuối trang có spinner nhỏ.
- **Sắp xếp:** chip ngang `Mới nhất · Giá thấp → cao · Giá cao → thấp`.
- **Loading:** 6 skeleton card. **Empty:** "Chưa có món nào ở đây — hãy là người đăng đầu tiên!" + nút **Đăng tin**. **Error:** banner + Thử lại.
- Pull-to-refresh với vòng quay màu Primary.

### 6.7. Tìm kiếm & bộ lọc
- Bottom sheet 24 bo góc: khoảng giá (RangeSlider 0 → 100tr, hiển thị `đ` có dấu chấm ngăn cách), tình trạng (chip chọn nhiều), danh mục, sắp xếp. Nút **Áp dụng (n kết quả)** Primary dính đáy, **Xóa lọc** dạng text.
- Lịch sử tìm kiếm gần đây dạng chip có nút `×`. Kết quả rỗng: "Không tìm thấy 'xyz'" + gợi ý bỏ bớt bộ lọc.

### 6.8. Chi tiết sản phẩm
- **Gallery** ảnh full-width tỉ lệ 4:3, vuốt ngang, chấm chỉ vị trí; nhấn mở xem toàn màn hình + zoom. Hero transition từ card.
- AppBar trong suốt đè lên ảnh: nút Back, **Chia sẻ**, **Yêu thích** trong vòng tròn trắng mờ.
- Khối thông tin (card trắng bo 24 góc trên, kéo chồng lên ảnh): **giá lớn Primary**, tiêu đề, hàng chip `Tình trạng · Khu vực · Thương lượng được`, thời gian đăng.
- Khối **người bán:** avatar, tên, ⭐ trung bình (số lượt), nút xem hồ sơ.
- Mô tả: gập "Xem thêm" sau 4 dòng.
- Khối **"Mẹo giao dịch an toàn"** (Phụ lục F): nền Primary container, icon khiên, 2 mẹo đầu + "Xem thêm"; chữ nhỏ **Báo cáo tin này** (màu xám, icon cờ) ở cuối.
- **Thanh hành động dính đáy:** nút **Nhắn tin cho người bán** (Primary, chiếm phần lớn) + nút tim vuông viền. Tin `SOLD`: nút xám vô hiệu + badge "Đã bán" phủ ảnh. Chủ tin thấy **Sửa / Ẩn / Đã bán** thay cho nút nhắn tin.

### 6.9. Đăng tin
- Là màn quan trọng nhất của người bán → làm dạng **wizard 3 bước** có thanh tiến trình trên đầu: `Ảnh → Thông tin → Xem lại`.
- **Bước Ảnh:** ô vuông nét đứt Primary "Thêm ảnh" (camera/thư viện), tối đa 5 ảnh, thumbnail kéo-thả đổi thứ tự, ảnh đầu có nhãn **Ảnh bìa**; vòng tiến trình trên ảnh khi đang upload, lỗi thì viền đỏ + nút thử lại. Dòng nhắc nhỏ: "Chụp đủ sáng, thấy rõ vết xước".
- **Bước Thông tin:** Tên, Danh mục (chọn bằng bottom sheet icon), Tình trạng (5 chip có mô tả ngắn từ Phụ lục D), Giá (bàn phím số, tự định dạng `1.500.000 đ`, công tắc **Cho tặng** đặt giá 0), Thương lượng (switch), Khu vực, Mô tả (bộ đếm `0/2000`). Nhắc: "Chỉ ghi khu vực chung, không ghi địa chỉ nhà".
- **Bước Xem lại:** xem trước đúng ProductCard + trang chi tiết thu nhỏ; nút **Đăng tin** vàng nắng.
- Thoát giữa chừng → hỏi lưu nháp. Thành công → màn chúc mừng nhẹ (confetti ngắn) + nút Xem tin / Đăng tiếp.

### 6.10. Tin của tôi
- Tab trên cùng: `Đang bán · Đã ẩn · Đã bán`. Mỗi dòng là card ngang: ảnh vuông bên trái, tiêu đề, giá, badge trạng thái, số lượt yêu thích.
- Vuốt trái hiện **Ẩn / Xóa**, nút `⋮` mở menu: Sửa · Ẩn/Hiện · Đánh dấu đã bán · Xóa (xóa có hộp xác nhận chữ đỏ).
- Empty mỗi tab có câu riêng, ví dụ tab Đã bán: "Chưa món nào tìm được chủ mới".

### 6.11. Yêu thích (Wishlist)
- Lưới 2 cột giống Home, tim đỏ đặc. Bỏ tim → card biến mất bằng animation thu nhỏ + snackbar **Hoàn tác**.
- Tin đã bán/ẩn vẫn hiện nhưng phủ mờ + nhãn "Không còn khả dụng" (MSG-11).
- Empty: minh họa trái tim + "Chạm ♡ ở món bạn thích để lưu lại ở đây" + CTA **Khám phá ngay**.

### 6.12. Danh sách hội thoại
- Mỗi dòng: avatar + **ảnh sản phẩm nhỏ góc dưới** (để biết đang nói về món nào), tên người, tên sản phẩm (xám), tin cuối cắt 1 dòng, giờ. Chưa đọc: tên in đậm + chấm/số Primary.
- Hội thoại read-only (người kia bị khóa/tin đã bán): làm mờ nhẹ + nhãn nhỏ.
- Empty: "Chưa có cuộc trò chuyện nào — nhắn người bán để hỏi thêm về món bạn thích".

### 6.13. Phòng chat
- **AppBar:** avatar, tên, và **thanh sản phẩm dính** bên dưới (ảnh nhỏ + tên + giá, nhấn mở chi tiết) → luôn biết đang trao đổi món nào.
- **Bong bóng:** của mình = Primary container `#E3F4F1` căn phải; của người kia = trắng viền xám căn trái; bo 18 (góc gần avatar bo 4). Tin hệ thống (xác nhận giao dịch) = pill xám giữa màn hình.
- **Trạng thái gửi:** đồng hồ nhỏ (đang gửi) → ✓ (đã gửi) → ✓✓ Primary (đã đọc); lỗi: icon đỏ + chạm để gửi lại (outbox).
- **Gợi ý nhanh (Phụ lục B):** hàng chip cuộn ngang phía trên ô nhập, chỉ điền vào ô, không tự gửi.
- **Banner mẹo an toàn** dismiss được ở đầu cuộc trò chuyện đầu tiên.
- Ô nhập bo pill, nút gửi tròn Primary. Mất kết nối: dải vàng nhạt "Đang kết nối lại…".
- Người bán thấy nút **Xác nhận đã bán cho bạn này**; người mua thấy **Tôi đã mua món này**.

### 6.14. Xác nhận giao dịch & Đánh giá
- Bottom sheet xác nhận: ảnh món + giá + 2 nút rõ ràng. Sau khi hoàn tất → màn đánh giá: 5 ngôi sao lớn (vàng, nảy khi chọn), ô nhận xét `0/500`, nút **Gửi đánh giá**.
- Danh sách "Chờ đánh giá" ở tab Cá nhân hiện chấm nhắc.

### 6.15. Cá nhân (Hồ sơ của tôi)
- Header gradient Primary → Primary đậm, avatar lớn viền trắng, tên, trường/khu vực, ⭐ điểm + số đánh giá, nút `Sửa hồ sơ`.
- Hàng thống kê 3 ô: `Đang bán · Đã bán · Đánh giá`.
- Danh sách menu dạng card nhóm: *Tin của tôi · Yêu thích · Chờ đánh giá · Báo cáo của tôi · (Quản trị — chỉ Admin)* và nhóm *Cài đặt · Mẹo an toàn · Đăng xuất* (Đăng xuất chữ đỏ).

### 6.16. Sửa hồ sơ
- Avatar tròn có nút máy ảnh nhỏ; ảnh đại diện ≤ 2MB/1024×1024 → hiện gợi ý cắt vuông. Ô Tên, Trường, Bio `0/200`, Khu vực. Nút **Lưu** chỉ sáng khi có thay đổi.

### 6.17. Hồ sơ công khai & đánh giá
- Giống header hồ sơ cá nhân nhưng **không** có thông tin riêng tư. Hai tab: `Đang bán` (lưới) và `Đánh giá` (danh sách: avatar người đánh giá, ⭐, nhận xét, ngày).
- Thanh phân bố sao 5→1 dạng thanh ngang màu vàng.

### 6.18. Báo cáo vi phạm
- Bottom sheet/full-screen nền trắng, tiêu đề "Báo cáo tin đăng". Hiển thị thẻ sản phẩm đang báo cáo ở đầu.
- Danh sách lý do (Phụ lục C) dạng radio tile, icon nhỏ bên trái. Chọn `Khác` → mở ô mô tả bắt buộc (≥ 10 ký tự, đếm `0/500`).
- Nút **Gửi báo cáo** màu Danger. Trang thành công: tích xanh + MSG-08 "Cảm ơn bạn…". Báo cáo trùng: hiện MSG-07 dạng banner vàng.
- **Báo cáo của tôi:** card theo trạng thái (Chờ xử lý vàng · Đã xử lý xanh · Từ chối xám) kèm ghi chú xử lý.

### 6.19. Admin
- **Nhận diện riêng nhưng cùng hệ màu:** AppBar xám than `#1F2A2E`, nhãn "Quản trị" để tránh nhầm với màn người dùng.
- **Hàng đợi báo cáo:** card có dải màu bên trái theo lý do (đỏ = lừa đảo/cấm, cam = sai thông tin, xám = khác), thời gian chờ, tab lọc `Chờ xử lý · Đã xử lý`.
- **Chi tiết báo cáo:** ảnh + tiêu đề + giá từ snapshot, thông tin người báo, lý do, mô tả; khối **Hành động** dính đáy với 3 lựa chọn: *Không vi phạm* (xám) · *Gỡ tin* (cam) · *Gỡ tin + khóa chủ tin* (đỏ). Mọi hành động mở hộp xác nhận bắt buộc nhập ghi chú ≥ 5 ký tự. Báo cáo đã xử lý → các nút bị vô hiệu + hiển thị người xử lý.

### 6.20. Màn bị khóa (Banned)
- Nền kem, icon khiên đỏ lớn, "Tài khoản của bạn đã bị khóa", lý do (MSG-06) trong card đỏ nhạt, nút liên hệ hỗ trợ và **Đăng xuất**. Không có BottomNav.

### 6.21. Trạng thái dùng chung
| Trạng thái | Mô tả |
|---|---|
| Mất mạng | Dải vàng nhạt trên đầu màn hình + MSG-03; dữ liệu đã tải vẫn hiển thị |
| Hết phiên | Snackbar MSG-10 rồi chuyển Đăng nhập, giữ lại màn đích để quay về |
| 404 tin | Minh họa + MSG-05 + nút Về trang chủ |
| 403 | MSG-04 |
| Lỗi chung | MSG-09 + Thử lại |

---

## 7. Gợi ý cấu trúc code cho UI Kit (`lib/core/`)
```
lib/core/
  theme/        app_colors.dart · app_text_styles.dart · app_theme.dart
  widgets/      product_card.dart · status_badge.dart · condition_chip.dart
                user_avatar.dart · rating_stars.dart · empty_state.dart
                error_banner.dart · skeletons.dart · app_text_field.dart
  utils/        money_format.dart (1.500.000 đ) · time_ago.dart
```
Quy tắc: **màn hình không tự tạo màu/nút riêng** nếu UI Kit đã có (đúng yêu cầu `FR-FOUND-02` và `docs/TASKS.md`).

## 8. Checklist nghiệm thu giao diện
- [ ] Không còn `RenderFlex overflow` ở màn nhỏ, bàn phím mở, chữ hệ thống lớn.
- [ ] Mọi nút/icon chạm được ≥ 48×48dp, icon có `semanticLabel`.
- [ ] Mỗi danh sách đủ 4 trạng thái: loading (skeleton) · empty · error (Thử lại) · dữ liệu.
- [ ] Không màn nào dùng màu hex ngoài bảng ở mục 2.
- [ ] Mọi lỗi API hiển thị bằng thông báo tiếng Việt chuẩn (Phụ lục E), giữ dữ liệu đã nhập.
- [ ] Không hiển thị email, SĐT, địa chỉ nhà người khác ở bất kỳ màn nào.
