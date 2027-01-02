# AI editing worker for Railway. The local image expects the repository to be
# bind-mounted at /app, so this image copies the workspace in and installs its
# dependencies at build time.
# Build from the repository root:
#   docker build -f docker/railway/ai-editing-worker.Dockerfile .
FROM node:22-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip \
  && rm -rf /var/lib/apt/lists/* \
  && curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash -s "bun-v1.3.5"

ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

WORKDIR /app
COPY . .
RUN bun install --frozen-lockfile --ignore-scripts

WORKDIR /app/services/ai_editing_service
EXPOSE 8933

CMD ["sh", "-c", "\
  bun scripts/generate-sandbox.ts && \
  printf 'OPENAI_API_KEY=%s\\nANTHROPIC_API_KEY=%s\\nCEREBRAS_API_KEY=%s\\n' \
    \"${OPENAI_API_KEY}\" \
    \"${ANTHROPIC_API_KEY}\" \
    \"${CEREBRAS_API_KEY}\" \
    > .dev.vars && \
  npx wrangler dev \
    --env local \
    --ip 0.0.0.0 \
    --var SYNC_WS_BASE:ws://sync-service:8787\
"]
