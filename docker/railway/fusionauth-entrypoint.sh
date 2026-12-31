#!/usr/bin/env bash
set -euo pipefail
python3 /opt/macrohard/generate-kickstart.py
exec /usr/local/fusionauth/fusionauth-app/bin/start.sh
