# syntax=docker/dockerfile:1
FROM rust:1.100.1-bookworm@sha256:e8e9a26557403bec5a37ba8b0c3f57ec0992f984ade7dee820071ab418a86b85 AS builder
WORKDIR /app

COPY Cargo.toml Cargo.lock build.rs ./
COPY src ./src
COPY migrations ./migrations
RUN cargo build --release --locked --bin jaga_backend --bin seed

FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl postgresql-client \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system --gid 10001 jaga \
    && useradd --system --uid 10001 --gid 10001 --no-create-home jaga

WORKDIR /app
COPY --from=builder /app/target/release/jaga_backend /app/target/release/seed /usr/local/bin/

USER 10001:10001
ENV BIND_ADDR=0.0.0.0:18081 AUTO_MIGRATE=false RUST_LOG=info
EXPOSE 18081
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD ["curl", "-fsS", "http://127.0.0.1:18081/ready"]
ENTRYPOINT ["/usr/local/bin/jaga_backend"]
