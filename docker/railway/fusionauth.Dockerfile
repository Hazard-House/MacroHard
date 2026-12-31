# FusionAuth with a generated kickstart. Build from the repository root:
#   docker build -f docker/railway/fusionauth.Dockerfile .
FROM fusionauth/fusionauth-app:1.62.1
USER root
RUN apt-get update \
  && apt-get install -y --no-install-recommends python3 util-linux \
  && rm -rf /var/lib/apt/lists/* \
  && command -v setpriv
COPY infra/stacks/fusionauth-instance/templates/populate_jwt_local.js /opt/macrohard/populate_jwt_local.js
COPY docker/railway/generate-kickstart.py /opt/macrohard/generate-kickstart.py
COPY docker/railway/fusionauth-entrypoint.sh /opt/macrohard/fusionauth-entrypoint.sh
RUN chmod +x /opt/macrohard/fusionauth-entrypoint.sh \
  && mkdir -p /usr/local/fusionauth/kickstart \
  && chown -R fusionauth:fusionauth /usr/local/fusionauth/kickstart /opt/macrohard
# Start as root so the entrypoint can initialize a fresh root-owned Railway
# config volume before dropping privileges to fusionauth via setpriv.
ENV FUSIONAUTH_APP_KICKSTART_FILE=/usr/local/fusionauth/kickstart/kickstart.json
ENTRYPOINT ["/opt/macrohard/fusionauth-entrypoint.sh"]
