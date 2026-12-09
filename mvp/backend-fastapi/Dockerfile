FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DATA_DIR=/app/data \
    SQL_DIR=/app/sql

WORKDIR /app

COPY backend-fastapi/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY sql ./sql
COPY backend-fastapi/app ./app

RUN useradd --create-home --shell /bin/sh appuser \
    && mkdir -p /app/data \
    && chown -R appuser:appuser /app

USER appuser

EXPOSE 8001

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8001"]
