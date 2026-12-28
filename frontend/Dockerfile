# Yêu cầu chạy build Flutter Web trước khi đóng gói image:
#   cd frontend && flutter build web --release --dart-define=API_BASE_URL=/api/v1 --dart-define=DEMO_MODE=true --no-tree-shake-icons
FROM nginx:1.27-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY build/web /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=15s --timeout=5s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1/ > /dev/null || exit 1
