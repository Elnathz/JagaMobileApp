# Multi-stage production Dockerfile for jaga_backend (WBS 4.03)
FROM rust:1-bookworm AS builder

WORKDIR /app

# Copy manifests first for dependency layer caching
COPY Cargo.toml Cargo.lock ./
RUN mkdir -p src \
    && echo "fn main() {}" > src/main.rs \
    && cargo build --release --locked \
    && rm -rf src

# Copy actual source and embedded SQLx migrations
COPY src ./src
COPY migrations ./migrations

# Touch main.rs so Cargo rebuilds the binary with real sources
RUN touch src/main.rs && cargo build --release --locked

FROM debian:bookworm-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --create-home --home-dir /home/jaga jaga

WORKDIR /app

COPY --from=builder /app/target/release/jaga_backend /usr/local/bin/jaga_backend

USER jaga

ENV BIND_ADDR=0.0.0.0:18081
ENV RUST_LOG=info

EXPOSE 18081

HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:18081/health || exit 1

ENTRYPOINT ["/usr/local/bin/jaga_backend"]
