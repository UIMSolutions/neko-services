# The server with its web console, or with --build-arg PROGRAM=service only the API.
# Used by Podman, Docker, Kubernetes and Cloud Foundry (Docker images).
# Containerfile and Dockerfile are the same file for the two tools.
#   podman build -t uim-platform/translation .
#   podman run -p 8096:8096 -v translation-data:/data \
#     -e TRANSLATION_JWT_SECRET=... -e TRANSLATION_ADMIN_PASSWORD=... uim-platform/translation
FROM docker.io/library/debian:trixie-slim AS build
# server | service
ARG PROGRAM=server
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates dub gcc ldc libpq-dev libsqlite3-dev libssl-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY dub.sdl dub.selections.json ./
COPY source ./source
COPY views ./views
COPY public ./public
COPY resources ./resources
RUN dub build --build=release --config=$PROGRAM --compiler=ldc2 \
    && strip build/neko-translation-$PROGRAM && mv build/neko-translation-$PROGRAM build/translation

FROM docker.io/library/debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl libgcc-s1 libpq5 libsqlite3-0 libssl3t64 tzdata zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -u 999 -s /bin/false appuser && mkdir /data && chown appuser:appuser /data
WORKDIR /app
# Texts, templates and static files are part of the program
COPY --from=build /src/build/translation ./
COPY config ./config
USER 999

EXPOSE 8096
# The port is 8096 unless TRANSLATION_PORT or PORT (Cloud Foundry) is set
ENV TRANSLATION_HOST=0.0.0.0 \
    TRANSLATION_STORAGE=file \
    TRANSLATION_DATA_FILE=/data/translation.json \
    TRANSLATION_SQLITE_FILE=/data/translation.db
VOLUME ["/data"]

# Podman keeps this only with: podman build --format docker
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD p=${PORT:-${TRANSLATION_PORT:-8096}}; s=${TRANSLATION_HTTPS_PORT:-$p}; curl -fs http://localhost:$p/health/ready || curl -fsk https://localhost:$s/health/ready || exit 1

# The process handles SIGTERM itself: it finishes running requests, then ends
ENTRYPOINT ["./translation"]
