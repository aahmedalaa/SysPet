FROM debian:bookworm-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends iproute2 procps && \
    rm -rf /var/lib/apt/lists/*

RUN groupadd -g 1001 guardgroup && \
    useradd -m -u 1001 -g guardgroup -s /usr/sbin/nologin guarduser

WORKDIR /app
COPY guard.sh /app/guard.sh
RUN chmod 0755 /app/guard.sh && chown -R guarduser:guardgroup /app

USER guarduser

CMD ["/app/guard.sh"]
