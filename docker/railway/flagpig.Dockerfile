# Self-hosted feature flags. Build from the repository root:
#   docker build -f docker/railway/flagpig.Dockerfile .
FROM oven/bun:1.2
WORKDIR /app
COPY feature-flags.json ./feature-flags.json
COPY packages/sdk ./packages/sdk
COPY tooling/flagpig ./tooling/flagpig
ENV PORT=8486
ENV FLAGPIG_DECLARED=/app/feature-flags.json
EXPOSE 8486
CMD ["bun", "tooling/flagpig/src/main.ts"]
