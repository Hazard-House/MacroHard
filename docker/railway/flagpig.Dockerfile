# Self-hosted feature flags. Build from the repository root:
#   docker build -f docker/railway/flagpig.Dockerfile .
FROM oven/bun:1.2
WORKDIR /app
RUN mkdir -p /data
COPY feature-flags.json ./feature-flags.json
COPY packages/sdk ./packages/sdk
COPY tooling/flagpig ./tooling/flagpig
ENV PORT=8486
ENV FLAGPIG_DECLARED=/app/feature-flags.json
ENV FLAGPIG_OVERRIDES=/data/feature-flags.json.local
EXPOSE 8486
CMD ["bun", "tooling/flagpig/src/main.ts"]
