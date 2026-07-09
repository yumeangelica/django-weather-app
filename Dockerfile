# --- Builder stage: install dependencies with uv ---
FROM python:3.12-slim AS builder

# Copy the uv binary from the official image (pinned version)
COPY --from=ghcr.io/astral-sh/uv:0.11 /uv /bin/

WORKDIR /app

# Compile bytecode for faster container startup; copy instead of hardlink
# because the cache mount lives on a different filesystem
ENV UV_COMPILE_BYTECODE=1
ENV UV_LINK_MODE=copy

# Install dependencies from the lockfile (no dev group, exact versions)
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev --no-install-project

# --- Runtime stage ---
FROM python:3.12-slim

# Set environment variables
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
# Use the project virtualenv by default
ENV PATH="/app/.venv/bin:$PATH"

# Set work directory
WORKDIR /app

# Copy the virtualenv with installed dependencies from the builder
COPY --from=builder /app/.venv /app/.venv

# Copy project
COPY . .

# Collect static files
RUN SECRET_KEY=build-time-secret DEBUG=False ALLOWED_HOSTS=localhost python manage.py collectstatic --noinput

# Create a non-root user
RUN adduser --disabled-password --gecos '' appuser \
    && chown -R appuser:appuser /app
USER appuser

# Expose port
EXPOSE 8000

# Health check
HEALTHCHECK --interval=30s --timeout=10s --retries=3 CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health/', timeout=5).read()"

# Run gunicorn (access logs to stdout for container logging)
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "3", "--access-logfile", "-", "django_weather_app.wsgi:application"]
