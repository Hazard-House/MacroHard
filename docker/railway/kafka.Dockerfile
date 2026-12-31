# Single-node KRaft Kafka for Railway. Railway volumes mount as root, and the
# apache/kafka image runs as uid 1000, which cannot write the log directory.
# Build from the repository root:
#   docker build -f docker/railway/kafka.Dockerfile .
FROM apache/kafka:3.9.1
USER root
