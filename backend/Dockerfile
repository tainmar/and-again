# syntax=docker/dockerfile:1.7
FROM rust:1.100-bookworm AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock build.rs ./
COPY .cargo ./.cargo
COPY src ./src
COPY database ./database
COPY docs ./docs
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/app/target \
    cargo build --release --locked && cp target/release/and-again /usr/local/bin/and-again

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --home-dir /app and-again
WORKDIR /app
COPY --from=build /usr/local/bin/and-again /app/and-again
COPY --chown=and-again:and-again storage ./storage
ENV APP_ENV=production APP_DEBUG=false SERVER_HOST=0.0.0.0 LOG_CHANNEL=stderr LOG_FORMAT=json \
    SERVER_SHUTDOWN_TIMEOUT=25
USER and-again
EXPOSE 8000
CMD ["sh", "-c", "SERVER_PORT=${PORT:-8000} exec /app/and-again"]
