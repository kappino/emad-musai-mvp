FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DATA_DIR=/app/data \
    SQL_DIR=/app/sql \
    LANDING_DIR=/app/landing \
    WEB_PWA_DIR=/app/web

WORKDIR /app

COPY backend-fastapi/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY sql ./sql
COPY landing ./landing
COPY web-pwa ./web
COPY backend-fastapi/app ./app

RUN useradd --create-home --shell /bin/sh appuser \
    && mkdir -p /app/data /app/web \
    && chown -R appuser:appuser /app

USER appuser

EXPOSE 8001

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8001", "--proxy-headers", "--forwarded-allow-ips=127.0.0.1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"]
