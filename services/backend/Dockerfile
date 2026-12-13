# Multi-stage production Dockerfile for jaga_backend (WBS 4.03)
FROM rust:1.100.1-bookworm@sha256:e8e9a26557403bec5a37ba8b0c3f57ec0992f984ade7dee820071ab418a86b85 AS builder

WORKDIR /app

# Copy manifests first for dependency layer caching
COPY Cargo.toml Cargo.lock ./
RUN mkdir -p src \
    && echo "fn main() {}" > src/main.rs \
    && cargo build --release --locked \
    && rm -rf src target/release/jaga_backend target/release/deps/jaga_backend*

# Copy actual source and embedded SQLx migrations
COPY src ./src
COPY migrations ./migrations

# Rebuild actual jaga_backend binary cleanly
RUN touch src/main.rs && cargo build --release --locked

FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --create-home --home-dir /home/jaga jaga

WORKDIR /app

COPY --from=builder /app/target/release/jaga_backend /usr/local/bin/jaga_backend

USER jaga

ENV BIND_ADDR=0.0.0.0:18081
ENV AUTO_MIGRATE=false
ENV RUST_LOG=info

EXPOSE 18081

HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:18081/health || exit 1

ENTRYPOINT ["/usr/local/bin/jaga_backend"]
