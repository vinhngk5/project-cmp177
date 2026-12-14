import os

os.environ.setdefault(
    "DB_WRITE_URL", "postgresql+asyncpg://postgres:postgres@localhost:5432/cmp177_test"
)
os.environ.setdefault(
    "DB_READ_URL", "postgresql+asyncpg://postgres:postgres@localhost:5432/cmp177_test"
)
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-at-least-32-characters-long")
os.environ.setdefault("LOG_TO_FILE", "false")
