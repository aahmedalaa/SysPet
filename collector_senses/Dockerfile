FROM debian:bookworm-slim

RUN groupadd -g 1001 collector \
 && useradd -u 1001 -g 1001 -M -s /usr/sbin/nologin collector

WORKDIR /app
COPY --chmod=0755 collector.sh /app/collector.sh
RUN sed -i 's/\r$//' /app/collector.sh

USER 1001:1001
ENV DATA_DIR=/data
CMD ["/app/collector.sh"]
