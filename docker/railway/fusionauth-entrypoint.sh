#!/usr/bin/env bash
set -euo pipefail
# A fresh Railway volume mounted at the config directory is root-owned and hides
# the image's fusionauth.properties. Initialize and fix ownership as root, then
# drop privileges to fusionauth before generating kickstart and starting.
if [ "$(id -u)" = "0" ]; then
  mkdir -p /usr/local/fusionauth/config /usr/local/fusionauth/kickstart
  if [ ! -f /usr/local/fusionauth/config/fusionauth.properties ]; then
    touch /usr/local/fusionauth/config/fusionauth.properties
  fi
  target_owner="$(id -u fusionauth):$(id -g fusionauth)"
  if [ "$(stat -c '%u:%g' /usr/local/fusionauth/config)" != "$target_owner" ]; then
    chown -R fusionauth:fusionauth /usr/local/fusionauth/config
  elif [ "$(stat -c '%u:%g' /usr/local/fusionauth/config/fusionauth.properties)" != "$target_owner" ]; then
    chown fusionauth:fusionauth /usr/local/fusionauth/config/fusionauth.properties
  fi
  if [ "$(stat -c '%u:%g' /usr/local/fusionauth/kickstart)" != "$target_owner" ]; then
    chown -R fusionauth:fusionauth /usr/local/fusionauth/kickstart
  fi
  exec setpriv --reuid=fusionauth --regid=fusionauth --init-groups "$0" "$@"
fi
python3 /opt/macrohard/generate-kickstart.py
if [ ! -f /usr/local/fusionauth/config/fusionauth.properties ]; then
  touch /usr/local/fusionauth/config/fusionauth.properties
fi
exec /usr/local/fusionauth/fusionauth-app/bin/start.sh
