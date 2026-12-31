#!/usr/bin/env bash
set -euo pipefail
python3 /opt/macrohard/generate-kickstart.py
# A fresh Railway volume mounted at the config directory hides the image's
# fusionauth.properties. FusionAuth reads database settings from the
# environment, but still requires the file to exist.
if [ ! -f /usr/local/fusionauth/config/fusionauth.properties ]; then
  touch /usr/local/fusionauth/config/fusionauth.properties
fi
exec /usr/local/fusionauth/fusionauth-app/bin/start.sh
