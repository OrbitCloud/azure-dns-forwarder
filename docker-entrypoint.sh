#!/bin/sh
# Start dnsmasq as a plain DNS forwarder.
#
# Upstream servers come from the positional arguments (kept for backwards
# compatibility: `docker run <image> 1.1.1.1`) or from DNS_UPSTREAM. Arguments
# from the first one that starts with "-" on are passed to dnsmasq unchanged.
set -eu

servers=""
while [ $# -gt 0 ]; do
    case "$1" in
        -*) break ;;
        *) servers="$servers $1"; shift ;;
    esac
done
if [ -z "$servers" ]; then
    servers=$(printf '%s' "${DNS_UPSTREAM:-168.63.129.16}" | tr ',' ' ')
fi

# Prepend --server options in reverse so they keep their given order.
reversed=""
for server in $servers; do
    reversed="$server $reversed"
done
for server in $reversed; do
    set -- "--server=$server" "$@"
done

case "${DNS_LOG_QUERIES:-false}" in
    true | 1 | yes) set -- --log-queries "$@" ;;
esac

# --interface=* makes dnsmasq answer every client. Without an interface option
# it only answers clients on the container's own subnet, which silently drops
# queries from VPN, ExpressRoute and peered networks.
exec dnsmasq \
    --keep-in-foreground \
    --no-hosts \
    --no-resolv \
    --interface='*' \
    --log-facility=- \
    --port="${DNS_PORT:-53}" \
    --cache-size="${DNS_CACHE_SIZE:-1000}" \
    "$@"
