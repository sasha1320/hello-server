# ---------- Stage 1: install Python packages ----------
FROM python:3.12-slim AS builder
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---------- Stage 2: small runtime image ----------
FROM python:3.12-slim
WORKDIR /app

# Only the installed packages and the app, no build leftovers
COPY --from=builder /install /usr/local
COPY app.py .

# Version is passed by Jenkins: --build-arg APP_VERSION=<build number>
ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION} \
    PORT=5001 \
    PYTHONUNBUFFERED=1

# Do not run as root
RUN useradd --create-home --uid 10001 appuser
USER appuser

EXPOSE 5001

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:5001/health')" || exit 1

CMD ["python", "app.py"]
