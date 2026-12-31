#!/usr/bin/env bash
# Idempotently create the S3 buckets (with CORS), SQS queues (with attributes),
# DynamoDB tables, KMS aliases, and S3 -> SQS upload-finalizer notification the
# services expect when LOCAL_AWS_URL points at LocalStack.
#
# Keep in sync with tooling/xtask/crates/xtask_local/src/local/{resources,localstack}.rs.
set -euo pipefail

ENDPOINT="${LOCAL_AWS_URL:-http://localstack.railway.internal:4566}"
ENDPOINT="${ENDPOINT%/}"
ACCOUNT_ID="000000000000"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

aws_cmd=(aws --endpoint-url "$ENDPOINT" --region "$AWS_DEFAULT_REGION" --no-cli-pager)

# Run an AWS CLI command and tolerate only "already exists" conflicts so real
# endpoint, auth, or service errors fail loudly.
run_idempotent() {
  local err rc=0
  err="$("$@" 2>&1 >/dev/null)" || rc=$?
  if (( rc == 0 )); then
    return 0
  fi
  if grep -Eq 'BucketAlreadyOwnedByYou|BucketAlreadyExists|ResourceInUseException|AlreadyExistsException|QueueNameExists' <<<"$err"; then
    return 0
  fi
  printf '%s\n' "$err" >&2
  return "$rc"
}

cors_config='{
  "CORSRules": [{
    "AllowedOrigins": ["*"],
    "AllowedMethods": ["GET", "PUT", "POST", "DELETE", "HEAD"],
    "AllowedHeaders": ["*"],
    "ExposeHeaders": ["ETag"],
    "MaxAgeSeconds": 3600
  }]
}'

buckets=(
  macro-email-attachments
  doc-storage
  docx-upload
  static-file-storage
  bulk-upload-staging
  macro-call-recording-local
  agent-session-changes
  github-pull-request-patches
  local-teammate-runtime
)
for bucket in "${buckets[@]}"; do
  run_idempotent "${aws_cmd[@]}" s3api create-bucket --bucket "$bucket"
  "${aws_cmd[@]}" s3api put-bucket-cors --bucket "$bucket" --cors-configuration "$cors_config" >/dev/null
done

queues=(
  slack-import-queue
  slack-import-dlq
  notification-queue
  notification-ingress-queue
  push-delivery-queue
  webhook-event-queue.fifo
  email-service-backfill-queue
  email-service-crm-cleanup-queue
  email-service-crm-population-queue.fifo
  delete-chat-handler-queue
  contacts-queue
  convert-service-queue
  delete-document-handler-queue
  document-upload-finalizer-queue
  document-text-extractor-lambda-queue
  email-service-scheduled-queue
  email-service-gmail-inbox-sync-queue
  email-service-gmail-inbox-retry-queue
  email-service-gmail-ops-queue
  email-service-gmail-ops-retry-queue
  email-service-refresh-queue
  email-service-link-maintenance-queue
  search-event-queue
  email-sfs-delete-queue
  email-service-sfs-mapper-queue
  static-file-s3-event-notification-queue
  reminder-dispatch-queue
  calendar-reminder-dispatch-queue
  calendar-service-backfill-queue
)
for queue in "${queues[@]}"; do
  if [[ "$queue" == *.fifo ]]; then
    run_idempotent "${aws_cmd[@]}" sqs create-queue --queue-name "$queue" --attributes FifoQueue=true
  else
    run_idempotent "${aws_cmd[@]}" sqs create-queue --queue-name "$queue"
  fi
done

queue_url() {
  printf '%s/%s/%s' "$ENDPOINT" "$ACCOUNT_ID" "$1"
}

queue_arn() {
  printf 'arn:aws:sqs:%s:%s:%s' "$AWS_DEFAULT_REGION" "$ACCOUNT_ID" "$1"
}

"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$(queue_url slack-import-queue)" \
  --attributes "{\"VisibilityTimeout\":\"900\",\"RedrivePolicy\":\"{\\\"deadLetterTargetArn\\\":\\\"$(queue_arn slack-import-dlq)\\\",\\\"maxReceiveCount\\\":5}\"}" >/dev/null
"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$(queue_url slack-import-dlq)" \
  --attributes '{"MessageRetentionPeriod":"1209600"}' >/dev/null
"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$(queue_url email-service-crm-population-queue.fifo)" \
  --attributes '{"VisibilityTimeout":"60","DelaySeconds":"10"}' >/dev/null
"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$(queue_url email-service-refresh-queue)" \
  --attributes '{"VisibilityTimeout":"300"}' >/dev/null
"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$(queue_url email-service-link-maintenance-queue)" \
  --attributes '{"VisibilityTimeout":"300"}' >/dev/null

# DynamoDB tables
run_idempotent "${aws_cmd[@]}" dynamodb create-table \
  --table-name bulk-upload \
  --attribute-definitions \
    AttributeName=PK,AttributeType=S \
    AttributeName=SK,AttributeType=S \
  --key-schema \
    AttributeName=PK,KeyType=HASH \
    AttributeName=SK,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST \
  --global-secondary-indexes '[{"IndexName":"DocumentPkIndex","KeySchema":[{"AttributeName":"SK","KeyType":"HASH"}],"Projection":{"ProjectionType":"ALL"}}]'

run_idempotent "${aws_cmd[@]}" dynamodb create-table \
  --table-name connection-gateway-table \
  --attribute-definitions \
    AttributeName=PK,AttributeType=S \
    AttributeName=SK,AttributeType=S \
  --key-schema \
    AttributeName=PK,KeyType=HASH \
    AttributeName=SK,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST \
  --global-secondary-indexes '[{"IndexName":"ConnectionPkIndex","KeySchema":[{"AttributeName":"SK","KeyType":"HASH"},{"AttributeName":"PK","KeyType":"RANGE"}],"Projection":{"ProjectionType":"ALL"}}]'

run_idempotent "${aws_cmd[@]}" dynamodb create-table \
  --table-name static-file-metadata \
  --attribute-definitions AttributeName=file_id,AttributeType=S \
  --key-schema AttributeName=file_id,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST

# KMS aliases (check before creating keys so repeated runs do not orphan CMKs)
existing_aliases="$("${aws_cmd[@]}" kms list-aliases --query 'Aliases[].AliasName' --output text)"

ensure_kms_alias() {
  local alias="$1"
  local description="$2"
  shift 2
  if grep -Fqx "$alias" <<<"$(tr '\t' '\n' <<<"$existing_aliases")"; then
    return 0
  fi
  local key_id
  key_id="$("${aws_cmd[@]}" kms create-key --description "$description" "$@" --query 'KeyMetadata.KeyId' --output text)"
  run_idempotent "${aws_cmd[@]}" kms create-alias --alias-name "$alias" --target-key-id "$key_id"
}

ensure_kms_alias "alias/macro-local-cursor-api-key" "Cursor API key encryption key (self-host)"
ensure_kms_alias "alias/macro-local-codex-oauth" "ChatGPT OAuth envelope encryption key (self-host)"
ensure_kms_alias "alias/macro-local-mcp-oauth" "MCP OAuth authorization code encryption key (self-host)"
ensure_kms_alias "alias/macro-local-agent-browser-proxy" "Agent browser proxy credential encryption key (self-host)"
ensure_kms_alias "alias/macro-local-imap-credentials" "IMAP/SMTP link credential encryption key (self-host)"
ensure_kms_alias "alias/macro-local-microsoft-token" "Microsoft refresh token envelope encryption key (self-host)"
ensure_kms_alias "alias/macro-local-connector-grants" "Connector grant refresh token encryption key (self-host)"
ensure_kms_alias "alias/macro-local-connector-vault" "Connector service vault key (self-host)"
ensure_kms_alias "alias/whatsapp-session-service-local" "WhatsApp session data key encryption key (self-host)"
ensure_kms_alias "alias/macro-local-passwords-jwt" "Passwords OpenBao JWT signing key (self-host)" \
  --key-spec ECC_NIST_P256 --key-usage SIGN_VERIFY

# Wire doc-storage ObjectCreated -> document-upload-finalizer-queue
finalizer_queue_url="$(queue_url document-upload-finalizer-queue)"
finalizer_queue_arn="$(queue_arn document-upload-finalizer-queue)"
policy="$(printf '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":"*","Action":"sqs:SendMessage","Resource":"%s","Condition":{"ArnEquals":{"aws:SourceArn":"arn:aws:s3:::doc-storage"}}}]}' "$finalizer_queue_arn")"
"${aws_cmd[@]}" sqs set-queue-attributes \
  --queue-url "$finalizer_queue_url" \
  --attributes "$(printf '{"Policy":"%s"}' "${policy//\"/\\\"}")" >/dev/null

"${aws_cmd[@]}" s3api put-bucket-notification-configuration \
  --bucket doc-storage \
  --notification-configuration "$(printf '{"QueueConfigurations":[{"Id":"document-upload-finalizer","QueueArn":"%s","Events":["s3:ObjectCreated:*"]}]}' "$finalizer_queue_arn")" >/dev/null

echo "LocalStack resources provisioned at ${ENDPOINT}"
