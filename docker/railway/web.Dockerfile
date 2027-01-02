# syntax=docker/dockerfile:1
# Self-hosted MacroHard web bundle. Build from the repository root:
#   docker build -f docker/railway/web.Dockerfile .
#
# The production SPA is served under /app. VITE_SELF_HOST makes the bundle
# call the same origin that served it, so the Railway gateway host is enough.
FROM rust:1.94.0-bookworm AS wasm
ARG TARGETARCH
ARG WASM_PACK_VERSION=0.15.2
RUN apt-get update \
  && apt-get install -y --no-install-recommends binaryen curl tar \
  && rm -rf /var/lib/apt/lists/* \
  && rustup target add wasm32-unknown-unknown \
  && case "${TARGETARCH}" in \
       amd64) \
         WASM_PACK_TRIPLE="x86_64-unknown-linux-musl"; \
         WASM_PACK_SHA256="2de6f571dc0dcaa5e141930310b2ac63be16d93712f74897c110399a16203adf" ;; \
       arm64) \
         WASM_PACK_TRIPLE="aarch64-unknown-linux-musl"; \
         WASM_PACK_SHA256="67add01f837e0f1596606dd03aa7ff923dbc66abc2504ae2b480c31d6702307a" ;; \
       *) echo "unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
     esac \
  && archive="wasm-pack-v${WASM_PACK_VERSION}-${WASM_PACK_TRIPLE}.tar.gz" \
  && curl -fsSL "https://github.com/wasm-bindgen/wasm-pack/releases/download/v${WASM_PACK_VERSION}/${archive}" -o "/tmp/${archive}" \
  && echo "${WASM_PACK_SHA256}  /tmp/${archive}" | sha256sum -c - \
  && tar -xzf "/tmp/${archive}" -C /tmp \
  && mv "/tmp/wasm-pack-v${WASM_PACK_VERSION}-${WASM_PACK_TRIPLE}/wasm-pack" /usr/local/bin/wasm-pack \
  && chmod +x /usr/local/bin/wasm-pack \
  && rm -rf "/tmp/${archive}" "/tmp/wasm-pack-v${WASM_PACK_VERSION}-${WASM_PACK_TRIPLE}"

WORKDIR /src
COPY . .

# Build all ten gitignored browser WASM packages (matching apps/web/justfile
# `build-wasm` and nix/tauri-desktop.nix) before Vite bundles the SPA.
RUN wasm-pack build crates/local_cache/cache_wasm \
      --target web --release \
      --out-dir /src/apps/web/src/lib/graphql-cache/wasm \
  && wasm-pack build crates/ai/folds/agent_fold_wasm \
      --out-name agent_fold --target web --release \
      --out-dir /src/apps/web/src/lib/core/agent-fold/wasm -- --no-default-features \
  && wasm-pack build crates/databases/database_sql/database_sql_wasm \
      --out-name database_sql --target web --release \
      --out-dir /src/apps/web/src/lib/core/database-sql/wasm \
  && wasm-pack build crates/types/primitives/natural_time \
      --target web --release \
      --out-dir /src/apps/web/src/lib/core/natural-time/wasm \
  && wasm-pack build crates/passwords/import/password_import_wasm \
      --target web --release \
      --out-dir /src/apps/web/src/lib/core/password-import/wasm \
  && CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_RUSTFLAGS="-C target-feature=+simd128" \
      wasm-pack build crates/engines/pptx/pptx_engine_wasm \
      --out-name pptx_engine --target web --release \
      --out-dir /src/apps/web/src/lib/core/pptx-engine/wasm \
  && CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_RUSTFLAGS="-C target-feature=+simd128" \
      wasm-pack build crates/engines/docx/docx_engine_wasm \
      --out-name docx_engine --target web --release \
      --out-dir /src/apps/web/src/lib/core/docx-engine/wasm \
  && CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_RUSTFLAGS="-C target-feature=+simd128" \
      wasm-pack build crates/engines/fig/fig_engine_wasm \
      --out-name fig_engine --target web --profile fig-engine-wasm \
      --out-dir /src/apps/web/src/lib/core/fig-engine/wasm \
  && CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_RUSTFLAGS="-C target-feature=+simd128" \
      wasm-pack build crates/engines/psd/psd_engine_wasm \
      --out-name psd_engine --target web --profile psd-engine-wasm \
      --out-dir /src/apps/web/src/lib/core/psd-engine/wasm \
  && CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_RUSTFLAGS="-C target-feature=+simd128" \
      wasm-pack build crates/engines/illustrator/ai_engine_wasm \
      --out-name ai_engine --target web --profile ai-engine-wasm \
      --out-dir /src/apps/web/src/lib/core/ai-engine/wasm

FROM oven/bun:1.2 AS build
WORKDIR /src
COPY . .
COPY --from=wasm /src/apps/web/src/lib/graphql-cache/wasm /src/apps/web/src/lib/graphql-cache/wasm
COPY --from=wasm /src/apps/web/src/lib/core/agent-fold/wasm /src/apps/web/src/lib/core/agent-fold/wasm
COPY --from=wasm /src/apps/web/src/lib/core/database-sql/wasm /src/apps/web/src/lib/core/database-sql/wasm
COPY --from=wasm /src/apps/web/src/lib/core/natural-time/wasm /src/apps/web/src/lib/core/natural-time/wasm
COPY --from=wasm /src/apps/web/src/lib/core/password-import/wasm /src/apps/web/src/lib/core/password-import/wasm
COPY --from=wasm /src/apps/web/src/lib/core/pptx-engine/wasm /src/apps/web/src/lib/core/pptx-engine/wasm
COPY --from=wasm /src/apps/web/src/lib/core/docx-engine/wasm /src/apps/web/src/lib/core/docx-engine/wasm
COPY --from=wasm /src/apps/web/src/lib/core/fig-engine/wasm /src/apps/web/src/lib/core/fig-engine/wasm
COPY --from=wasm /src/apps/web/src/lib/core/psd-engine/wasm /src/apps/web/src/lib/core/psd-engine/wasm
COPY --from=wasm /src/apps/web/src/lib/core/ai-engine/wasm /src/apps/web/src/lib/core/ai-engine/wasm
RUN bun install --frozen-lockfile
WORKDIR /src/apps/web
ENV VITE_SELF_HOST=true
ENV VITE_FEATURE_FLAGS_SOURCE=flagpig
# VITE_SELF_HOST already makes the bundle call the origin that served it,
# and the build refuses VITE_LOCAL_BACKEND_ORIGIN outside MODE=development.
ENV MODE=production
ENV NODE_OPTIONS="--max-old-space-size=8192"
RUN bun run build \
  && bun scripts/cache-wasm/cli.ts package-dist --dist dist

FROM nginx:1.27-alpine
COPY docker/railway/web.nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/apps/web/dist /usr/share/nginx/html/app
ENV PORT=8080
EXPOSE 8080
