#!/usr/bin/env bash
# Issue one internal-RPC leaf per service. ENVIRONMENT=prod identities use
# spiffe://macro.com/prd/<service>, matching the service URL identity types.
set -euo pipefail
out="${1:?output directory}"
environment="${ENVIRONMENT:-local}"
case "$environment" in
  prod|prd) lane=prd ;;
  dev) lane=dev ;;
  local) lane=local ;;
  *) echo "ENVIRONMENT must be prod, dev, or local" >&2; exit 1 ;;
esac

mkdir -p "$out"
if [[ ! -f "$out/ca.pem" ]]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout "$out/ca-key.pem" -out "$out/ca.pem" -days 825 \
    -subj "/CN=macrohard-internal-rpc"
fi

# Keep in sync with infra/stacks/internal-pki/doppler-projects.ts.
services=(
  authentication-service
  document-storage-service
  email-service
  calendar-service
  search-processing-service
  agent-harness-service
  event-stream-service
  slack-import-worker
  code-execution-service
)
for service in "${services[@]}"; do
  dir="$out/$service"
  mkdir -p "$dir"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$dir/private-key.pem"
  openssl req -new -key "$dir/private-key.pem" -out "$dir/request.csr" -subj "/CN=$service"
  openssl x509 -req -in "$dir/request.csr" -CA "$out/ca.pem" -CAkey "$out/ca-key.pem" \
    -set_serial "0x$(openssl rand -hex 16)" -days 825 -out "$dir/certificate.pem" \
    -extfile <(printf '%s\n' \
      "subjectAltName=URI:spiffe://macro.com/${lane}/${service}" \
      'basicConstraints=critical,CA:FALSE' \
      'keyUsage=critical,digitalSignature' \
      'extendedKeyUsage=serverAuth,clientAuth')
  rm -f "$dir/request.csr"
  echo "wrote $dir"
done
