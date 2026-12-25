FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8000 \
    HOME=/app \
    PGSSLMODE=require \
    DATABASE_URL=sqlite:////data/omni_hub.db

WORKDIR /app
COPY pyproject.toml alembic.ini manifest.schema.json ./
COPY app ./app
COPY alembic ./alembic
COPY site/index.html ./site/index.html
COPY entrypoint.sh /app/entrypoint.sh
RUN pip install --no-cache-dir . \
    && apt-get update \
    && apt-get install -y --no-install-recommends util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && adduser --disabled-password --gecos "" --uid 10001 appuser \
    && mkdir -p /data \
    && chown appuser:appuser /data

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD python -c "from urllib.request import urlopen; urlopen('http://127.0.0.1:${PORT:-8000}/health', timeout=2)"

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["sh", "-c", "alembic upgrade head && exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
