# Public Railway gateway for MacroHard. Build from the repository root:
#   docker build -f docker/railway/gateway.Dockerfile .
FROM caddy:2.10-alpine
COPY docker/railway/Caddyfile /etc/caddy/Caddyfile
ENV PORT=8080
EXPOSE 8080
CMD ["caddy", "run", "--config", "/etc/caddy/Caddyfile", "--adapter", "caddyfile"]
