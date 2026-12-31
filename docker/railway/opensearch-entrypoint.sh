#!/bin/bash
# Railway volumes mount as root. Fix ownership, then drop to the opensearch
# user, which OpenSearch requires.
set -e
if [ "$(id -u)" = "0" ]; then
  mkdir -p /usr/share/opensearch/data
  chown -R opensearch:opensearch /usr/share/opensearch/data
  exec setpriv --reuid=opensearch --regid=opensearch --init-groups /usr/share/opensearch/opensearch-docker-entrypoint.sh "$@"
fi
exec /usr/share/opensearch/opensearch-docker-entrypoint.sh "$@"
