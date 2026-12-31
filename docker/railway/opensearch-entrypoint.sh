#!/bin/bash
# Railway volumes mount as root. Fix ownership, then drop to the opensearch
# user, which OpenSearch requires.
set -e
if [ "$(id -u)" = "0" ]; then
  mkdir -p /usr/share/opensearch/data
  if [ "$(stat -c '%u:%g' /usr/share/opensearch/data)" != "$(id -u opensearch):$(id -g opensearch)" ]; then
    chown -R opensearch:opensearch /usr/share/opensearch/data
  fi
  exec chroot --userspec=opensearch:opensearch / /usr/share/opensearch/opensearch-docker-entrypoint.sh "$@"
fi
exec /usr/share/opensearch/opensearch-docker-entrypoint.sh "$@"
