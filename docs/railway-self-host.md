# Self-host MacroHard on Railway

MacroHard is Hazard House's fork of [macro-inc/macro](https://github.com/macro-inc/macro) (AGPL-3.0). This guide is the Railway layout for a small team workspace. It does not deploy anything by itself.

A usable instance is the same shape as the local stack: one public gateway, the web app, the Rust services, FusionAuth, Postgres, Redis, OpenSearch, Kafka, and S3-compatible storage. Hosted Macro Inc URLs (`macro.com`, `*.macroverse.workers.dev`, PostHog, Google Analytics, Meta, Loops) stay off when `MACRO_SELF_HOST=true` and the web image is built with `VITE_SELF_HOST=true`.

Railway stopped treating `railway.json` / `railway.toml` as the source of truth on 1 January 2027. Set the Dockerfile path, root directory, start command, port, and variables on each Railway service. The files under `docker/railway/` are the build inputs those settings point at.

## What a working workspace needs

### Required for sign-in, chat, docs, tasks, and search

| Piece | Why |
| --- | --- |
| Postgres with `pgvector` and `pg_stat_statements` | MacroDB. Railway Postgres works if those extensions can be enabled. |
| Redis | Sessions, gateway fan-out, caches. The Railway Redis plugin is enough. |
| FusionAuth and its own Postgres | Passwordless email-code login. |
| SMTP | FusionAuth sends the login code. Mailpit is only for a private trial. |
| LocalStack, or S3/R2 plus SQS-compatible queues and DynamoDB | Documents, static files, upload finalization. The code talks the AWS APIs. |
| OpenSearch 3.5 with `analysis-icu` | Workspace search. Image: `docker/railway/opensearch.Dockerfile`. |
| Kafka | Agent harness and several workers. |
| Gateway, web, authentication, document storage, sync, lexical, connection gateway, notification, contacts, static file, search processing, unfurl, image proxy | The browser workspace. |
| Database migrator | `sqlx migrate run` before the API services start. |
| flagPig | Feature flags without PostHog. |
| Internal RPC certificates | Auth, document storage, email, calendar, search, event stream, agent harness, and Slack import workers require `INTERNAL_RPC_CERTIFICATE`, `INTERNAL_RPC_PRIVATE_KEY`, and `INTERNAL_RPC_CA_BUNDLE`. |

### Required for email, calendar, and agents

| Piece | Why |
| --- | --- |
| `email_service` and `email_pubsub_workers` | Inbox sync. Needs Google or Microsoft OAuth, or the service stays unused. |
| `calendar_service` | Calendar. Needs the same Google/Microsoft grant. |
| `agent_harness_service` | In-app agents. Needs an LLM key (`GOOGLE_GENERATIVE_AI_API_KEY` or `ANTHROPIC_API_KEY`). |
| `ai_editing_worker` | Agent document edits. |

### Optional

| Piece | Notes |
| --- | --- |
| Google / Microsoft / GitHub OAuth clients | Sign-in with those providers and mailbox connect. Passwordless email works without them. |
| Stripe | Billing. Leave the stub values in place and checkout stays off. New teams can still be created. |
| LiveKit, APNS, FCM | Calls and mobile push. |
| WhatsApp session service | Linked-device WhatsApp. |
| Code execution service | Agent code mode. Needs a privileged container and user namespaces, which Railway does not offer on ordinary services. |
| OpenBao | Team password vault. |
| Macro computers / Firecracker | Agent desktops. Not a Railway workload. |
| PostHog, Datadog, Grafana | Observability. Leave unset. |
| Connector service, Nango, Composio, Pipedream | Third-party app connectors. |

## Resource note

This is a heavy Railway project. OpenSearch wants about 1 GB, FusionAuth about 512 MB, Kafka about 1 GB, and each Rust service is a separate container. A minimal workspace is on the order of 15–25 services plus four data stores. Plan for a paid Railway plan and several GB of RAM. Do not expect the free tier to run the stack.

Hard external dependencies that stay paid or third-party if you turn the matching feature on: SMTP delivery, Google/Microsoft OAuth, LLM providers, and optionally Stripe, LiveKit, and push notification platforms.

## Deploy order

1. Create the Railway project.
2. Add the **Postgres** plugin. Enable `pgvector` (`CREATE EXTENSION vector`) and `pg_stat_statements` if the plugin image does not already load them. Create database `macrodb`.
3. Add a second Postgres database (or a second plugin) named `fusionauth` for FusionAuth only.
4. Add the **Redis** plugin.
5. Deploy **LocalStack**, **OpenSearch**, **Kafka**, and **Mailpit** (or point FusionAuth at real SMTP). Give LocalStack and OpenSearch volumes.
6. Run `docker/railway/provision-localstack.sh` against LocalStack to create all S3 buckets (with CORS), SQS queues (with FIFO and redrive attributes where defined by the script), DynamoDB tables (`bulk-upload`, `connection-gateway-table`, `static-file-metadata`), KMS aliases, and the `doc-storage` `s3:ObjectCreated:*` → `document-upload-finalizer-queue` notification.
7. Generate internal RPC material with `ENVIRONMENT=local docker/railway/generate-internal-rpc.sh ./rpc-certs`. The script issues leaves for every RPC identity (`authentication-service`, `document-storage-service`, `email-service`, `calendar-service`, `search-processing-service`, `agent-harness-service`, `event-stream-service`, `slack-import-worker`, `code-execution-service`). Put the CA bundle and each service's leaf into that service's variables (`email-pubsub-workers` reuses the `email-service` leaf). Do not commit the PEMs. The certificate identity must match `ENVIRONMENT`.
8. Deploy **FusionAuth** after its database is healthy and give it a public Railway domain (or expose its browser OAuth/login routes publicly) so browser redirects to `/oauth2/authorize` succeed; set `FUSIONAUTH_PUBLIC_URL=https://<fusionauth-domain>` on `authentication-service` while keeping `FUSIONAUTH_BASE_URL=http://fusionauth.railway.internal:9011` private. Kickstart runs once on an empty FusionAuth database.
9. Run the **migrator** once against MacroDB. Wait for it to exit 0.
10. Deploy the private API services and workers.
11. Deploy **flagPig**, **web**, then **gateway**.
12. Give **gateway** the public domain. Set `FRONTEND_ORIGIN` and `ALLOWED_ORIGINS` to `https://<that-domain>` on every service that reads them, and redeploy FusionAuth if the public origin was not known at kickstart time. Kickstart runs only on an empty FusionAuth database, so set the public origin before the first FusionAuth boot.

## Shared variables

Set these on every Rust service unless a service section says otherwise. Values below are names and purpose only.

| Name | Required | Purpose |
| --- | --- | --- |
| `ENVIRONMENT` | yes | `local`. Production mode reads FusionAuth, Stripe, and Google secrets from AWS Secrets Manager. Local mode reads those values from the process environment, which is what a Railway deploy can provide. |
| `MACRO_SELF_HOST` | yes | `true`. Host-only cookies, no Macro support channel, no PostHog/GA/Meta, flagPig allowed. |
| `FRONTEND_ORIGIN` | yes | Public gateway origin, `https://<gateway-domain>`. |
| `ALLOWED_ORIGINS` | yes | Same origin, comma-separated if you add more. |
| `DATABASE_URL` | yes | MacroDB URL from the Postgres plugin. |
| `MACRO_DB_URL` | yes | Same URL. Some services read this name. |
| `REDIS_URI` | yes | Redis plugin URL. |
| `REDIS_HOST` | yes | Same Redis URL. `connection_gateway` reads this name. |
| `OPENSEARCH_URL` | yes | `http://search.railway.internal:9200` (use the OpenSearch service's private hostname). |
| `OPENSEARCH_USERNAME` | yes | Any non-empty value. The self-host OpenSearch image has security disabled. |
| `OPENSEARCH_PASSWORD` | yes | Any non-empty value. |
| `KAFKA_BROKERS` | yes | Kafka private host and port, `kafka.railway.internal:9092`. |
| `LOCAL_AWS_URL` | yes | `http://localstack.railway.internal:4566` |
| `LOCAL_AWS_PUBLIC_URL` | yes | `https://<gateway-domain>/local-storage` |
| `AWS_ACCESS_KEY_ID` | yes | `test` when using LocalStack. |
| `AWS_SECRET_ACCESS_KEY` | yes | `test` when using LocalStack. |
| `AWS_REGION` | yes | `us-east-1` |
| `INTERNAL_API_SECRET_KEY` | yes | Shared service-to-service secret. Generate one. |
| `JWT_SECRET_KEY` | yes | FusionAuth HS256 secret. Must match the kickstart. |
| `AUDIENCE` | yes | FusionAuth application id. Default in the kickstart generator: `22222222-2222-4222-8222-222222222222`. |
| `ISSUER` | yes | Must match the FusionAuth tenant issuer. |
| `FEATURE_FLAGS_SOURCE` | yes | `flagpig` |
| `OVERRIDE_FLAG_PIG_URL` | yes | `http://flagpig.railway.internal:8486` |
| `POSTHOG_API_KEY` | boot | Config loaders require a value. Use a placeholder. Self-host mode does not call PostHog. |
| `INTERNAL_RPC_CA_BUNDLE` | yes | PEM of the CA from `generate-internal-rpc.sh`. |
| `INTERNAL_RPC_CERTIFICATE` | RPC services | That service's leaf certificate PEM. |
| `INTERNAL_RPC_PRIVATE_KEY` | RPC services | That service's leaf private key PEM. |

Point service discovery at Railway private DNS. Without these overrides, `ENVIRONMENT=local` falls back to localhost, which inside a container is the container itself:

| Name | Value |
| --- | --- |
| `OVERRIDE_AUTH_SERVICE_URL` | `http://authentication-service.railway.internal:8080` |
| `OVERRIDE_DOCUMENT_STORAGE_SERVICE_URL` | `http://document-storage-service.railway.internal:8080` |
| `OVERRIDE_EMAIL_SERVICE_URL` | `http://email-service.railway.internal:8080` |
| `OVERRIDE_CONNECTION_GATEWAY_URL` | `http://connection-gateway.railway.internal:8080` |
| `OVERRIDE_CONNECTION_GATEWAY_WEBSOCKET_URL` | `ws://connection-gateway.railway.internal:8080` |
| `OVERRIDE_NOTIFICATION_SERVICE_URL` | `http://notification-service.railway.internal:8080` |
| `OVERRIDE_CONTACTS_SERVICE_URL` | `http://contacts-service.railway.internal:8080` |
| `OVERRIDE_CALENDAR_SERVICE_URL` | `http://calendar-service.railway.internal:8080` |
| `OVERRIDE_UNFURL_SERVICE_URL` | `http://unfurl-service.railway.internal:8080` |
| `OVERRIDE_IMAGE_PROXY_SERVICE_URL` | `http://image-proxy-service.railway.internal:8080` |
| `OVERRIDE_STATIC_FILE_SERVICE_URL` | `http://static-file-service.railway.internal:8080` |
| `OVERRIDE_STATIC_FILE_PUBLIC_URL` | `https://<gateway-domain>/static-file` |
| `OVERRIDE_LEXICAL_SERVICE_URL` | `http://lexical-service.railway.internal:8096` |
| `OVERRIDE_SYNC_SERVICE_URL` | `http://sync-service.railway.internal:8787` |
| `OVERRIDE_AI_EDITING_WORKER_URL` | `http://ai-editing-worker.railway.internal:8933` |
| `OVERRIDE_AGENT_HARNESS_SERVICE_URL` | `http://agent-harness-service.railway.internal:8080` |
| `OVERRIDE_AUTH_SERVICE_RPC_URL` | `https://authentication-service.railway.internal:8445` |
| `OVERRIDE_DOCUMENT_STORAGE_SERVICE_RPC_URL` | `https://document-storage-service.railway.internal:8447` |
| `OVERRIDE_EMAIL_SERVICE_RPC_URL` | `https://email-service.railway.internal:8448` |
| `OVERRIDE_SEARCH_PROCESSING_SERVICE_RPC_URL` | `https://search-processing-service.railway.internal:8446` |
| `DOCUMENT_STORAGE_SERVICE_CLOUDFRONT_DISTRIBUTION_URL` | `https://<gateway-domain>/local-storage/doc-storage` |
| `OVERRIDE_DOCUMENT_CONTENT_PUBLIC_URL` | same as the document distribution URL |
| `EMAIL_SERVICE_CLOUDFRONT_DISTRIBUTION_URL` | `https://<gateway-domain>/local-storage/macro-email-attachments` |

Railway private hostnames follow the service name. Name each Railway service exactly as the left-hand host above, or change both the Caddyfile and these overrides together.

Each HTTP Rust service listens on **8080**. In Railway, set the service port to 8080. Do not rely on Railway's injected `PORT` unless that service's own port setting is also 8080.

Build every Rust service from the repository root with Dockerfile `docker/Dockerfile` and build argument `SERVICE_NAME=<binary>`. `docker/Dockerfile.dockerignore` keeps `packages/` in that build context, which authentication and other services need at compile time. The image entrypoint is the binary. Leave the start command empty.

## Railway services

### Plugins

| Plugin | Used by |
| --- | --- |
| Postgres | MacroDB (`macrodb`) and, separately, FusionAuth (`fusionauth`). |
| Redis | Auth, gateway, notifications, document storage, and the other cache clients. |

Railway has no S3, OpenSearch, Kafka, or FusionAuth plugin. Run those as services from the images below.

### Data and identity

| Service | Root / Dockerfile | Start | Port | Volume | Notes |
| --- | --- | --- | --- | --- | --- |
| `search` | `docker/railway/opensearch.Dockerfile` | image default | 9200, private | `/usr/share/opensearch/data` | Runs as `root` so Railway's root-owned volume is writable. Set `discovery.type=single-node`, `OPENSEARCH_JAVA_OPTS=-Xms512m -Xmx512m`, `DISABLE_INSTALL_DEMO_CONFIG=true`. Private only. |
| `kafka` | `docker/railway/kafka.Dockerfile` | image default | 9092, private | `/var/lib/kafka/data` | Single-node KRaft (`apache/kafka:3.9.1` running as `root` so Railway's root-owned volume is writable). Advertise the private hostname. |
| `localstack` | image `localstack/localstack:4` | image default | 4566, private | `/var/lib/localstack` | Enable `s3,sqs,dynamodb,kms`. Private only. |
| `mailpit` | image `axllent/mailpit:v1.20` | image default | 1025 SMTP private, 8025 UI | none | Trial only. Replace with real SMTP before inviting the team. |
| `fusionauth-db` | Postgres plugin or `postgres:16` | image default | 5432, private | yes | Database `fusionauth`. |
| `fusionauth` | `docker/railway/fusionauth.Dockerfile` | image entrypoint | 9011, public OAuth | FusionAuth config volume | Kickstart is generated at boot from the variables below. Set `FUSIONAUTH_PUBLIC_URL` to its public domain on `authentication-service`; keep `FUSIONAUTH_BASE_URL` on `fusionauth.railway.internal:9011`. |
| `migrator` | `docker/railway/migrator.Dockerfile` | `/usr/local/bin/migrate` | none | none | One-shot. Restart policy: never. |

FusionAuth variables:

| Name | Required | Purpose |
| --- | --- | --- |
| `DATABASE_URL` | yes | `jdbc:postgresql://<fusionauth-db-host>:5432/fusionauth` |
| `DATABASE_ROOT_USERNAME` / `DATABASE_ROOT_PASSWORD` | yes | FusionAuth database owner. |
| `DATABASE_USERNAME` / `DATABASE_PASSWORD` | yes | FusionAuth application role. |
| `FUSIONAUTH_APP_MEMORY` | yes | `512M` |
| `FUSIONAUTH_API_KEY` | yes | Admin API key written by kickstart. Set the same value on the auth service as `FUSIONAUTH_API_KEY` and `FUSIONAUTH_API_KEY_SECRET_KEY`. |
| `FUSIONAUTH_CLIENT_ID` | yes | Application id. Same as `AUDIENCE`. |
| `FUSIONAUTH_CLIENT_SECRET` | yes | Application client secret. Same as the auth service FusionAuth client secret. |
| `JWT_SECRET_KEY` | yes | HS256 secret. |
| `INTERNAL_API_SECRET_KEY` | yes | Webhook header. |
| `FRONTEND_ORIGIN` | yes | Public gateway origin, known before first boot. |
| `ISSUER` | yes | Tenant issuer. |
| `SMTP_HOST` / `SMTP_PORT` / `SMTP_SECURITY` | yes | `mailpit.railway.internal` / `1025` / `NONE` for a trial. |
| `FUSIONAUTH_ADMIN_EMAIL` | yes | FusionAuth admin console user. |
| `FUSIONAUTH_ADMIN_PASSWORD` | yes | That admin's password. Generate one. |
| `AUTH_WEBHOOK_BASE` | yes | `http://authentication-service.railway.internal:8080` |

Migrator variables: `DATABASE_URL` only.

### Public edge

| Service | Dockerfile | Start | Port | Public | Notes |
| --- | --- | --- | --- | --- | --- |
| `gateway` | `docker/railway/gateway.Dockerfile` | image default | 8080 | yes | Serves the web app and browser auth/API routes; restricts `flagpig` to read-only `GET /flagpig/api/flags` and LocalStack to browser S3 bucket prefixes under `/local-storage/*` (blocking SQS, DynamoDB, KMS, and flagPig mutations). |
| `web` | `docker/railway/web.Dockerfile` | nginx default | 8080 | no | Builds all ten browser WASM packages before bundling the SPA. |
| `flagpig` | `docker/railway/flagpig.Dockerfile` | image default | 8486 | no | Mount a Railway volume at `/data` so overrides at `FLAGPIG_OVERRIDES=/data/feature-flags.json.local` persist across redeploys. Admin mutations stay private on `flagpig.railway.internal:8486`. |

`web` build arguments are already in the Dockerfile: `VITE_SELF_HOST=true`, `VITE_FEATURE_FLAGS_SOURCE=flagpig`. The bundle calls the origin that served the page, so the gateway domain does not need to be baked in.

Gateway variables: `PORT=8080`. No secrets.

### Core API services

All use repository root, Dockerfile `docker/Dockerfile`, build arg `SERVICE_NAME`, port 8080, private networking. Health path is `/health` unless noted.

| Railway service | `SERVICE_NAME` | Extra requirements |
| --- | --- | --- |
| `authentication-service` | `authentication_service` | `FUSIONAUTH_BASE_URL` (private) and `FUSIONAUTH_PUBLIC_URL` (public), client id/secret, API key, Google/GitHub placeholders or real clients, Stripe stubs, `ACCOUNT_LINK_STATE_SECRET` (at least 32 bytes), `BASE_URL=https://<gateway-domain>`, `CURSOR_API_KEY_KMS_KEY_ID=alias/macro-local-cursor-api-key`, `MICROSOFT_TOKEN_KMS_KEY_ID=alias/macro-local-microsoft-token`, Macro API token key pair. RPC port 8445 private. |
| `connection-gateway` | `connection_gateway_service` | Redis, `CONNECTION_GATEWAY_TABLE=connection-gateway-table`. |
| `document-storage-service` | `document_storage_service` | Redis, S3, `BULK_UPLOAD_REQUESTS_TABLE=bulk-upload`, sync, lexical, CloudFront signer placeholders. RPC port 8447. |
| `contacts-service` | `contacts_service` | Postgres. |
| `notification-service` | `notification_service` | Redis, `LAST_ONLINE_REDIS_URI`. |
| `email-service` | `email_service` | Queues, attachment bucket, RPC port 8448. |
| `calendar-service` | `calendar_service` | Postgres, Redis, `calendar-service` internal RPC leaf (`INTERNAL_RPC_CERTIFICATE` / `INTERNAL_RPC_PRIVATE_KEY`), `CALENDAR_SERVICE_BACKFILL_QUEUE`, `CALENDAR_REMINDER_DISPATCH_QUEUE`. |
| `static-file-service` | `static_file_service` | S3 (`STATIC_STORAGE_BUCKET=static-file-storage`), `STATIC_FILE_SERVICE_DYNAMODB_TABLE_NAME=static-file-metadata`. Health path `/api/health`. |
| `search-processing-service` | `search_processing_service` | OpenSearch, lexical. RPC port 8446. |
| `unfurl-service` | `unfurl_service` | none beyond shared config the binary requires. |
| `image-proxy-service` | `image_proxy_service` | none beyond shared config the binary requires. |
| `event-stream-service` | `event_stream_service` | Redis, `event-stream-service` internal RPC leaf. |
| `agent-harness-service` | `agent_harness_service` | Kafka, `agent-harness-service` internal RPC leaf, LLM key placeholders, Pipedream placeholders, `MCP_CREDENTIALS_KEY_SECRET_NAME`, `DOCX_DOCUMENT_UPLOAD_BUCKET=docx-upload`, `AGENT_SESSION_CHANGES_BUCKET=agent-session-changes`, `TEAMMATE_RUNTIME_BUCKET=local-teammate-runtime`, `GITHUB_PULL_REQUEST_PATCH_BUCKET=github-pull-request-patches`. |
| `sync-service` | Dockerfile `docker/sync-service.Dockerfile` | Port 8787. Volume for `/app/.wrangler/state`. Secrets `INTERNAL_API_SECRET_KEY`, `DOCUMENT_PERMISSIONS_SECRET`, `DSS_INTERNAL_AUTH_KEY`. |
| `lexical-service` | Dockerfile `docker/lexical-service.local.Dockerfile` | Port 8096. `INTERNAL_AUTH_KEY`, `SYNC_SERVICE_AUTH_KEY`, `SYNC_SERVICE_URL`. |
| `websocket-service` | Dockerfile `docker/websocket-service.Dockerfile` | Port 6969. |
| `ai-editing-worker` | Dockerfile `docker/ai-editing-worker.Dockerfile` | Port 8933. Optional until agents edit docs. |
| `document-upload-finalizer` | `document_upload_finalizer_local_worker` | No public port. `DOCUMENT_UPLOAD_FINALIZER_QUEUE_URL`. |
| `email-pubsub-workers` | `pubsub_workers` | No public port. Needed for mailbox sync. |

Auth service boot variables that the local stack stubs, and that a self-host must still set to non-empty placeholders if the integration is unused: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET_KEY`, `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_IDP_ID`, `STRIPE_SECRET_KEY`, `STRIPE_PRICE_ID`, `STRIPE_WEBHOOK_SECRET_KEY`, `FUSIONAUTH_BASE_URL=http://fusionauth.railway.internal:9011`, `FUSIONAUTH_PUBLIC_URL=https://<fusionauth-domain>`, `FUSIONAUTH_OAUTH_REDIRECT_URI=https://<gateway-domain>/auth/oauth/redirect`.

Document storage also needs the bucket env names from the local catalog: `DOCUMENT_STORAGE_BUCKET=doc-storage`, `STATIC_STORAGE_BUCKET=static-file-storage`, and the queue URLs created by the provision script.

Generate the Macro API token RSA pair once and set `MACRO_API_TOKEN_PUBLIC_KEY`, `MACRO_API_TOKEN_PRIVATE_SECRET_KEY`, `MACRO_API_TOKEN_ISSUER`, and `MACRO_API_TOKEN_EXPIRY_SECONDS=3600`. The local stack's checked-in fixture keys are for localhost only. Do not reuse them on Railway.

## First admin user

There is no separate Macro admin role to seed.

1. Open `https://<gateway-domain>/app/login`.
2. Enter the first person's email.
3. Read the six-digit code from Mailpit (`https://<mailpit-domain>` if you published it) or from the real inbox once SMTP is configured.
4. Finish onboarding and create the team. The first account that creates the team is the team owner.

The FusionAuth admin user (`FUSIONAUTH_ADMIN_EMAIL`) is only for the FusionAuth console on port 9011. Protect the console with a strong password (or place a thin proxy in front of FusionAuth that exposes only `/oauth2/*`, `/login*`, `/password/*`, `/email/*`, `/js/*`, `/css/*`, `/images/*` while keeping `/admin` private).

To add teammates, invite them from team settings or have them sign in with their own email. Passwordless login creates the Macro user on first successful code.

## What stays off

With `MACRO_SELF_HOST=true` and a `VITE_SELF_HOST=true` web build:

- Browser and auth-service analytics do not call PostHog, Google Analytics, Meta, or Loops.
- New users are not added to a Macro Inc support channel.
- Session cookies are host-only, so a `*.up.railway.app` or custom domain works. Hosted production still sets `Domain=macro.com`.
- The web app calls the gateway origin. It does not call `gateway.macro.com` or `*.macroverse.workers.dev`.

Leave `LOOPS_API_KEY`, `GA_MEASUREMENT_ID`, `META_PIXEL_ID`, and `VITE_POSTHOG_API_KEY` unset.

## License

Keep `LICENSE.txt` and the existing third-party notices. MacroHard is a modified AGPL-3.0 work. If you run it as a network service, the AGPL requires offering the corresponding source to its users.
