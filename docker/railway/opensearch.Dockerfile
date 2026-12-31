# OpenSearch for Railway. Railway volumes mount as root, and the OpenSearch
# image runs as uid 1000, which cannot create /usr/share/opensearch/data/nodes.
# Build from the repository root:
#   docker build -f docker/railway/opensearch.Dockerfile .
FROM opensearchproject/opensearch:3.5.0
RUN /usr/share/opensearch/bin/opensearch-plugin install --batch analysis-icu \
    && for pass in 1 2 3 4; do \
        for plugin in $(/usr/share/opensearch/bin/opensearch-plugin list); do \
            [ "$plugin" = analysis-icu ] || /usr/share/opensearch/bin/opensearch-plugin remove "$plugin" || true; \
        done; \
    done \
    && [ "$(/usr/share/opensearch/bin/opensearch-plugin list)" = analysis-icu ]
USER root
COPY docker/railway/opensearch-entrypoint.sh /usr/local/bin/railway-opensearch-entrypoint.sh
RUN chmod +x /usr/local/bin/railway-opensearch-entrypoint.sh
ENTRYPOINT ["/usr/local/bin/railway-opensearch-entrypoint.sh"]
CMD ["opensearch"]
