# Campus Exchange — Flutter Client

Ứng dụng di động và web cho sàn giao dịch đồ cũ sinh viên **Campus Exchange** (*Chợ Đồ Cũ Sinh Viên*), xây dựng bằng **Flutter** (Material 3, Provider, GoRouter, Dio, WebSocket).

## Yêu cầu

- Flutter SDK (Dart `>= 3.14.4`)
- Android Studio / Chrome (cho Android hoặc Flutter Web)

## Cài đặt & chạy local

```bash
cd frontend
flutter pub get

# Chạy trên Android Emulator (API mặc định http://10.0.2.2:8000)
flutter run

# Chạy trên Web với API local
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000
```

## Kiểm thử & phân tích tĩnh

```bash
cd frontend
flutter analyze
flutter test
```

## Build phát hành

```bash
# Android Release APK
flutter build apk --release --dart-define=API_BASE_URL=https://api.your-domain.com

# Flutter Web (đóng gói Nginx qua frontend/Dockerfile)
docker build -t campus-exchange-web frontend/
```
