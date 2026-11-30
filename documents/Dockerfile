# Multi-stage build for the NEKO Cloud Document Management Service (Docker and Podman)
# Build context: this directory (services/documents)

# ── Stage 1: build the D backend ─────────────────────────────────────────────
FROM dlang2/ldc-ubuntu:1.40.1 AS builder
WORKDIR /src/backend
COPY backend/dub.sdl ./
COPY backend/source/ source/
COPY backend/tests/ tests/
RUN dub build --build=release --config=defaultRun

# ── Stage 2: runtime ─────────────────────────────────────────────────────────
FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl libssl3 \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --create-home --home-dir /app appuser
WORKDIR /app
COPY --from=builder /src/backend/build/neko-documents-service ./
COPY backend/config/default.json config/default.json
COPY frontend/ frontend/
RUN rm -rf frontend/test frontend/localService && mkdir -p data && chown -R appuser /app/data
USER appuser

ENV DMS_HOST=0.0.0.0 \
    DMS_PORT=8094 \
    DMS_DATA_DIR=/app/data \
    DMS_FRONTEND_DIR=/app/frontend
# Required in production: DMS_JWT_SECRET (≥ 32 chars) and DMS_ADMIN_PASSWORD
VOLUME ["/app/data"]
EXPOSE 8094
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD curl -fs http://localhost:8094/api/v1/health || exit 1
ENTRYPOINT ["./neko-documents-service"]
