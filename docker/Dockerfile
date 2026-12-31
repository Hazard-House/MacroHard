# syntax=docker/dockerfile:1
FROM denoland/deno:2.9.6 AS deno
FROM rust:latest AS chef
ARG SERVICE_NAME
ENV SQLX_OFFLINE=true
WORKDIR /app

FROM chef AS builder
ARG SERVICE_NAME

# cmake is needed to compile librdkafka (via rdkafka-sys, pulled in
# transitively by workspace-hack for every binary) from source; rust:latest
# doesn't include it by default.
RUN apt-get update && apt-get install -y --no-install-recommends cmake curl unzip ca-certificates && \
  apt-get clean && rm -rf /var/lib/apt/lists/*

# Some services embed code-mode assets that a build script generates with bun.
RUN curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash -s "bun-v1.3.5"

COPY . .

# The code-mode asset generator needs the workspace JS dependencies installed.
RUN bun install --frozen-lockfile --ignore-scripts

# Build the service
# Railway rejects cache mounts whose id is not prefixed with its service id,
# so this build runs without them.
RUN cargo build --release --bin ${SERVICE_NAME} && \
  strip /app/target/release/${SERVICE_NAME} && \
  cp /app/target/release/${SERVICE_NAME} /app/svc && \
  # The code execution service starts each sandbox with its own init.
  if [ "$SERVICE_NAME" = "code_execution_service" ]; then \
    cargo build --release --bin code_sandbox_init --bin code_sandbox_spawner && \
    strip /app/target/release/code_sandbox_init /app/target/release/code_sandbox_spawner && \
    cp /app/target/release/code_sandbox_init /app/code_sandbox_init && \
    cp /app/target/release/code_sandbox_spawner /app/code_sandbox_spawner; \
  else \
    : > /app/code_sandbox_init; \
    : > /app/code_sandbox_spawner; \
  fi

# Stage code-execution assets outside the runner so non-code-execution images
# never contain Deno, sandbox binaries, or the entrypoint script. Railway only
# supports cache mounts, so use COPY in this helper stage instead of bind or
# stage mounts.
FROM debian:trixie-slim AS code-exec-assets
ARG SERVICE_NAME
COPY --from=deno /usr/bin/deno /tmp/deno
COPY --from=builder /app/code_sandbox_init /app/code_sandbox_spawner /tmp/
COPY docker/code_execution_service/entrypoint.sh /tmp/code-execution-entrypoint.sh
RUN mkdir -p /staged/bin /staged/app && \
  if [ "$SERVICE_NAME" = "code_execution_service" ]; then \
    install -m 755 /tmp/deno /staged/bin/deno && \
    install -m 755 /tmp/code_sandbox_init /staged/app/code_sandbox_init && \
    install -m 755 /tmp/code_sandbox_spawner /staged/app/code_sandbox_spawner && \
    install -m 755 /tmp/code-execution-entrypoint.sh /staged/app/code-execution-entrypoint.sh; \
  fi

# Create slim runner to run the service
FROM debian:trixie-slim AS runner
ARG SERVICE_NAME
WORKDIR /app

RUN : \
  && apt-get update \
  && apt-get install -y --no-install-recommends \
  ca-certificates \
  dumb-init \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

COPY --chmod=755 --from=builder /app/svc /app/svc

# search_processing_service loads PDFium from ./pdfium-lib/linux at startup.
RUN mkdir -p /app/pdfium-lib/linux
COPY --from=builder /app/services/search_processing_service/pdfium-lib/linux/libpdfium.so /app/pdfium-lib/linux/libpdfium.so

# agent_harness_service spawns `git http-backend` for agent git remotes.
RUN if [ "$SERVICE_NAME" = "agent_harness_service" ]; then \
    apt-get update \
    && apt-get install -y --no-install-recommends git \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*; \
  fi

# Only the code execution service runs code-mode programs, each in a
# bubblewrap sandbox (docker/code_execution_service/entrypoint.sh,
# docs/architecture/code-execution.md); the agent harness never has Deno.
# util-linux (setpriv, for the entrypoint) is already in the base image.
COPY --from=code-exec-assets /staged/bin/ /usr/local/bin/
COPY --from=code-exec-assets /staged/app/ /app/
RUN if [ "$SERVICE_NAME" = "code_execution_service" ]; then \
    apt-get update \
    && apt-get install -y --no-install-recommends bubblewrap libseccomp2 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*; \
  fi

ENV PORT=8080
EXPOSE ${PORT}

ENTRYPOINT ["dumb-init", "./svc"]
