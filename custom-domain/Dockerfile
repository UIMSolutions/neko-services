# The server with its web console, or with --build-arg PROGRAM=service only the API.
# Used by Podman, Docker, Kubernetes and Cloud Foundry (Docker images).
# Containerfile and Dockerfile are the same file for the two tools.
#   podman build -t uim-platform/custom-domain .
#   podman run -p 8101:8101 -v custom-domain-data:/data \
#     -e CUSTOM_DOMAIN_JWT_SECRET=... -e CUSTOM_DOMAIN_ADMIN_PASSWORD=... uim-platform/custom-domain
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
    && strip build/neko-custom-domain-$PROGRAM && mv build/neko-custom-domain-$PROGRAM build/custom-domain

FROM docker.io/library/debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl libgcc-s1 libpq5 libsqlite3-0 libssl3t64 tzdata zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -u 999 -s /bin/false appuser && mkdir /data && chown appuser:appuser /data
WORKDIR /app
# Texts, templates and static files are part of the program
COPY --from=build /src/build/custom-domain ./
COPY config ./config
USER 999

EXPOSE 8101
# The port is 8101 unless CUSTOM_DOMAIN_PORT or PORT (Cloud Foundry) is set
ENV CUSTOM_DOMAIN_HOST=0.0.0.0 \
    CUSTOM_DOMAIN_STORAGE=file \
    CUSTOM_DOMAIN_DATA_FILE=/data/custom-domain.json \
    CUSTOM_DOMAIN_SQLITE_FILE=/data/custom-domain.db
VOLUME ["/data"]

# Podman keeps this only with: podman build --format docker
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD p=${PORT:-${CUSTOM_DOMAIN_PORT:-8101}}; curl -fs http://localhost:$p/health/ready || curl -fsk https://localhost:$p/health/ready || exit 1

# The process handles SIGTERM itself: it finishes running requests, then ends
ENTRYPOINT ["./custom-domain"]
