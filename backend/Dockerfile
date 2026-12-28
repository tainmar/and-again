# syntax=docker/dockerfile:1.7
FROM rust:1.100-bookworm AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock build.rs ./
COPY .cargo ./.cargo
COPY src ./src
COPY database ./database
COPY docs ./docs
# Railway refuses a cache mount whose id doesn't start with s/<service id>. A copy deployed to another
# service must change both; everywhere else the id is only a name.
RUN --mount=type=cache,id=s/e206cf31-c61d-430d-a03f-c7a4e69c6b97-/usr/local/cargo/registry,target=/usr/local/cargo/registry \
    --mount=type=cache,id=s/e206cf31-c61d-430d-a03f-c7a4e69c6b97-/app/target,target=/app/target \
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
