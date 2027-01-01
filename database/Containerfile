# The server with its web console, or with --build-arg PROGRAM=service only REST, OData and health.
#   podman build --format docker -t neko-platform/hdb .          (or docker build -f Containerfile -t neko-platform/hdb .)
#   podman run -p 127.0.0.1:8080:8080 -v hdb-data:/app/data -e HDB_ADMIN_PASSWORD=... -e HDB_SYSTEM_ADMIN_PASSWORD=... neko-platform/hdb
# The compiler needs about 14 GB of memory.
FROM docker.io/library/debian:trixie-slim AS build
# server | service
ARG PROGRAM=server
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates dub gcc ldc libsqlite3-dev libssl-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
# The dependencies in a layer of their own, so that a change of the source does not build them again. The empty program has
# another name, otherwise dub would take it for the finished server.
WORKDIR /dependencies
COPY dub.sdl dub.selections.json ./
RUN sed -i 's/^name .*/name "dependencies"/' dub.sdl && mkdir -p source views resources public \
    && echo 'void main() {}' >source/app.d && dub build --build=release --config=$PROGRAM --compiler=ldc2
WORKDIR /src
COPY dub.sdl dub.selections.json ./
COPY source ./source
COPY views ./views
COPY resources ./resources
COPY public ./public
RUN dub build --build=release --config=$PROGRAM --compiler=ldc2 \
    && dub build --build=release --config=cli --compiler=ldc2 \
    && build/neko-database-$PROGRAM --version | grep "NEKO Database" \
    && strip -o /hdb build/neko-database-$PROGRAM && strip -o /hdb-cli build/neko-database-cli

FROM docker.io/library/debian:trixie-slim
# libpq5 is loaded only for HDB_STORAGE=postgres
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl libgcc-s1 libpq5 libsqlite3-0 libssl3t64 tzdata zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --home /app hdb && mkdir -p /app/data && chown hdb /app/data
WORKDIR /app
COPY --from=build /hdb /hdb-cli ./
COPY config ./config
USER 10001

EXPOSE 8080 8443
# The port is 8080 unless HDB_PORT or PORT (Cloud Foundry) is set. 8443: HTTPS, if HTTP is on as well
ENV HDB_HOST=0.0.0.0 HDB_STORAGE=file
VOLUME ["/app/data"]

# Podman keeps this only with: podman build --format docker
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD p=${HDB_PORT:-${PORT:-8080}}; curl -fs http://localhost:$p/health/ready \
    || curl -fsk https://localhost:$p/health/ready || curl -fsk https://localhost:${HDB_HTTPS_PORT:-8443}/health/ready || exit 1

# The process handles SIGTERM itself: not ready, finish the running requests, close the storage, end
ENTRYPOINT ["./hdb"]
