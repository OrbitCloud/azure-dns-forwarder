FROM alpine:3.25.1

LABEL org.opencontainers.image.title="Azure DNS Forwarder" \
      org.opencontainers.image.description="A lightweight containerized DNS forwarder for Azure Virtual Networks and Private Link resources." \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.authors="Team Orbit <hello@orbit.is>" \
      org.opencontainers.image.vendor="Orbit Cloud ehf." \
      org.opencontainers.image.url="https://github.com/OrbitCloud/azure-dns-forwarder" \
      org.opencontainers.image.documentation="https://github.com/OrbitCloud/azure-dns-forwarder/blob/main/README.md" \
      org.opencontainers.image.source="https://github.com/OrbitCloud/azure-dns-forwarder"

RUN apk upgrade --no-cache \
    && apk add --no-cache dnsmasq

COPY --chmod=0755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

ENV DNS_UPSTREAM=168.63.129.16 \
    DNS_PORT=53 \
    DNS_CACHE_SIZE=1000 \
    DNS_LOG_QUERIES=false

EXPOSE 53/udp 53/tcp

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s \
    CMD nc -z 127.0.0.1 "$DNS_PORT" || exit 1

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
