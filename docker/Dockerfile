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
RUN apt-get update && apt-get install -y --no-install-recommends cmake && \
  apt-get clean && rm -rf /var/lib/apt/lists/*

COPY . .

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
# Railway only supports cache mounts, so copy the staged files in instead of
# bind-mounting them from other stages or the build context.
COPY --from=deno /usr/bin/deno /tmp/deno
COPY --from=builder /app/code_sandbox_init /app/code_sandbox_spawner /tmp/
COPY docker/code_execution_service/entrypoint.sh /tmp/code-execution-entrypoint.sh
RUN if [ "$SERVICE_NAME" = "code_execution_service" ]; then \
    apt-get update \
    && apt-get install -y --no-install-recommends bubblewrap libseccomp2 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && install -m 755 /tmp/deno /usr/local/bin/deno \
    && install -m 755 /tmp/code_sandbox_init /app/code_sandbox_init \
    && install -m 755 /tmp/code_sandbox_spawner /app/code_sandbox_spawner \
    && install -m 755 /tmp/code-execution-entrypoint.sh /app/code-execution-entrypoint.sh; \
  fi

ENV PORT=8080
EXPOSE ${PORT}

ENTRYPOINT ["dumb-init", "./svc"]
