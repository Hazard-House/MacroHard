# Single-node KRaft Kafka for Railway. Railway volumes mount as root and contain
# a lost+found directory that Kafka refuses to start with, and the apache/kafka
# image runs as uid 1000. Run as root and clear lost+found before Kafka starts.
# Build from the repository root:
#   docker build -f docker/railway/kafka.Dockerfile .
FROM apache/kafka:3.9.1
USER root
ENTRYPOINT ["/bin/bash", "-c", "rm -rf /var/lib/kafka/data/lost+found; exec /__cacert_entrypoint.sh /etc/kafka/docker/run"]
