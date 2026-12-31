# syntax=docker/dockerfile:1
# Self-hosted MacroHard web bundle. Build from the repository root:
#   docker build -f docker/railway/web.Dockerfile .
#
# The production SPA is served under /app. VITE_SELF_HOST makes the bundle
# call the same origin that served it, so the Railway gateway host is enough.
FROM rust:1.94.0-bookworm AS wasm
RUN rustup target add wasm32-unknown-unknown
WORKDIR /src
COPY . .
# wasm-pack is installed by the web app's prepare scripts when missing; the
# Railway build image needs the binary on PATH.
RUN curl https://rustwasm.github.io/wasm-pack/installer/init.sh -sSf | sh

FROM oven/bun:1.2 AS build
COPY --from=wasm /usr/local/cargo/bin/wasm-pack /usr/local/bin/wasm-pack
COPY --from=wasm /usr/local/rustup /usr/local/rustup
COPY --from=wasm /usr/local/cargo /usr/local/cargo
ENV RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo
ENV PATH="/usr/local/cargo/bin:${PATH}"
WORKDIR /src
COPY . .
RUN bun install --frozen-lockfile
WORKDIR /src/apps/web
ENV VITE_SELF_HOST=true
ENV VITE_FEATURE_FLAGS_SOURCE=flagpig
ENV VITE_LOCAL_BACKEND_ORIGIN=same-origin
ENV MODE=production
RUN bun run build

FROM nginx:1.27-alpine
COPY docker/railway/web.nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/apps/web/dist /usr/share/nginx/html/app
ENV PORT=8080
EXPOSE 8080
