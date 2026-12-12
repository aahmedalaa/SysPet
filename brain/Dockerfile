FROM debian:bookworm-slim

# Non-root user, same uid/gid (1001) as the guard container so that both
# services can write to the shared ./data volume.
RUN groupadd -g 1001 brain \
 && useradd -u 1001 -g 1001 -M -s /usr/sbin/nologin brain

WORKDIR /app
COPY --chmod=0755 brain.sh /app/brain.sh

USER 1001:1001
ENV DATA_DIR=/data
CMD ["/app/brain.sh"]
