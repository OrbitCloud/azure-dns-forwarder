#!/usr/bin/env bash
# Smoke test for the DNS forwarder image. Needs docker and dig.
#
#   tests/smoke-test.sh [image]   (default: azure-dns-forwarder:test)
#
# Queries go to the host's own non-loopback IP, not localhost: Docker then
# DNATs them with the host IP as source, which is outside the container's
# subnet, the way VPN and on-premises clients reach the forwarder in Azure.
set -euo pipefail

IMAGE="${1:-azure-dns-forwarder:test}"
HOST_IP="$(hostname -I | awk '{print $1}')"
NAME="dns-forwarder-smoke-$$"
failures=0

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# query <port> <udp|tcp>: resolve example.com, retrying while dnsmasq starts.
query() {
    local port="$1" proto="$2" flag="+notcp" answer
    [ "$proto" = tcp ] && flag="+tcp"
    for _ in $(seq 1 10); do
        answer="$(dig "$flag" +short +time=2 +tries=1 -p "$port" "@$HOST_IP" example.com A 2>/dev/null | grep -E '^[0-9.]+$' | head -1 || true)"
        if [ -n "$answer" ]; then
            echo "$answer"
            return 0
        fi
        sleep 1
    done
    return 1
}

# check <description> <host port> <docker run args...>
check() {
    local desc="$1" port="$2"
    shift 2
    cleanup
    docker run -d --name "$NAME" -p "$port:$port/udp" -p "$port:$port/tcp" "$@" >/dev/null
    for proto in udp tcp; do
        if answer="$(query "$port" "$proto")"; then
            echo "ok   $desc ($proto): example.com -> $answer"
        else
            echo "FAIL $desc ($proto): no answer from $HOST_IP:$port"
            docker logs "$NAME" 2>&1 | tail -20
            failures=$((failures + 1))
        fi
    done
}

# Upstream as a positional argument, as in the README and earlier releases.
check "positional upstream" 8053 -e DNS_PORT=8053 "$IMAGE" 1.1.1.1

# Upstreams from the environment, without root, with query logging.
check "env upstream, non-root" 8054 \
    --user 100:101 --cap-drop ALL \
    -e DNS_UPSTREAM=1.1.1.1,9.9.9.9 -e DNS_PORT=8054 -e DNS_LOG_QUERIES=true \
    "$IMAGE"
if ! grep -q 'query\[A\] example.com' <<<"$(docker logs "$NAME" 2>&1)"; then
    echo "FAIL DNS_LOG_QUERIES=true did not log queries"
    failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
    echo "$failures check(s) failed"
    exit 1
fi
echo "All checks passed"
