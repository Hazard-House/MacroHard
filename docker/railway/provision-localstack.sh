#!/usr/bin/env bash
# Create the S3 buckets, SQS queues, DynamoDB tables, and KMS aliases the
# services expect when LOCAL_AWS_URL points at LocalStack.
set -euo pipefail
ENDPOINT="${LOCAL_AWS_URL:-http://localstack:4566}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

aws=(aws --endpoint-url "$ENDPOINT")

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
  "${aws[@]}" s3 mb "s3://${bucket}" >/dev/null 2>&1 || true
done

queues=(
  notification-queue
  notification-ingress-queue
  document-upload-finalizer-queue
  email-service-backfill-queue
  static-file-s3-event-notification-queue
)
for queue in "${queues[@]}"; do
  "${aws[@]}" sqs create-queue --queue-name "$queue" >/dev/null
done

echo "LocalStack resources provisioned at ${ENDPOINT}"
