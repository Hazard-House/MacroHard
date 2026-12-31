# Applies MacroDB migrations. Build from the repository root:
#   docker build -f docker/railway/migrator.Dockerfile .
# Run once after Postgres is healthy, before the API services:
#   DATABASE_URL=postgres://... /usr/local/bin/migrate
FROM rust:1.94.0-bookworm
RUN cargo install sqlx-cli --version 0.8.6 --locked --no-default-features --features rustls,postgres
WORKDIR /app
COPY crates/macro_db/macro_db_client/migrations ./migrations
COPY docker/railway/migrate.sh /usr/local/bin/migrate
RUN chmod +x /usr/local/bin/migrate
CMD ["/usr/local/bin/migrate"]
