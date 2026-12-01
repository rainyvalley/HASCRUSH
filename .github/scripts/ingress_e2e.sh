#!/usr/bin/env bash
# End-to-end test of the ingress source-IP gate and ttyd's header check (SEC-8).
#
# The unit tests pin the argv (socat `range=172.30.32.2/32`, ttyd `--auth-header
# X-Hass-Source`) but nothing ever opened a socket against a running add-on, so
# a wrong address, a missing range or a dropped header would only show up in
# production. This boots the built image on a Docker network whose subnet
# contains the Supervisor's fixed ingress address (172.30.32.2), then dials the
# gate from a helper container:
#
#   1. from an ordinary address: must NOT reach ttyd (the gate closes it);
#   2. from 172.30.32.2 without the header: ttyd rejects it (401/403/407);
#   3. from 172.30.32.2 with X-Hass-Source: HTTP 200.
#
# The helper adds 172.30.32.2/32 to its own interface (NET_ADMIN) and curl
# binds it as the source address. No real network is contacted: options turn
# the central-config fetch off.
#
# Usage: ingress_e2e.sh [IMAGE]     (CI passes the image it just built)
set -uo pipefail

IMAGE=${1:-charm-crush:e2e}
NET="hasscrush-e2e-net-$$"
ADDON="hasscrush-e2e-addon-$$"
HELPER="hasscrush-e2e-helper-$$"
# The Supervisor's ingress proxy address is the fixed constant lib.sh pins
# (INGRESS_ADDR); the harness subnet and its two container addresses are
# derived from it so the rest of the test has no other private literals.
SUPERVISOR_IP=172.30.32.2
NET_PREFIX="${SUPERVISOR_IP%.*}."
SUBNET="${NET_PREFIX}0/24"
ADDON_IP="${NET_PREFIX}3"
HELPER_IP="${NET_PREFIX}4"
rc=0
work=$(mktemp -d)
fail() { echo "::error::$*" >&2; rc=1; }

cleanup() {
  if [ "$rc" -ne 0 ]; then
    echo '--- add-on log ---' >&2
    docker logs "$ADDON" 2>&1 | tail -80 >&2 || true
  fi
  docker rm -f "$ADDON" "$HELPER" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

mkdir -p "$work/data"
printf '%s\n' \
  '{"provider":"ollama",' \
  ' "ollama_api_key":"e2e-not-a-real-key",' \
  ' "crush_config_url":"",' \
  ' "auto_update_crush":false,' \
  ' "mcp_servers":[]}' > "$work/data/options.json"

# A dedicated /24 around that address, so the helper can take it as a source
# address; the add-on itself takes .3 and the helper .4.
docker network create --subnet "$SUBNET" "$NET" >/dev/null || exit 1
docker run -d --name "$ADDON" --network "$NET" --ip "$ADDON_IP" \
  -e SUPERVISOR_TOKEN=e2e-supervisor-token \
  -v "$work/data:/data" "$IMAGE" >/dev/null || exit 1
docker run -d --name "$HELPER" --network "$NET" --ip "$HELPER_IP" \
  --cap-add NET_ADMIN --entrypoint sleep "$IMAGE" infinity >/dev/null || exit 1

# Wait for run.sh to exec ttyd and start the gate (same processes the
# image's own HEALTHCHECK probes).
ready=0
for _ in $(seq 1 120); do
  if [ "$(docker inspect -f '{{.State.Running}}' "$ADDON" 2>/dev/null)" != true ]; then
    fail 'add-on container exited before ttyd and the ingress gate were up'
    exit "$rc"
  fi
  if docker exec "$ADDON" sh -c "pgrep -f '^socat TCP4-LISTEN:7681' >/dev/null && pgrep -f 'ttyd.*--port 7682' >/dev/null" 2>/dev/null; then
    ready=1
    break
  fi
  sleep 2
done
[ "$ready" = 1 ] || { fail 'ttyd / ingress gate did not start within 240s'; exit "$rc"; }

# Give the helper the Supervisor address as a secondary source address.
if ! docker exec "$HELPER" ip addr add "$SUPERVISOR_IP/32" dev eth0 2>/dev/null; then
  fail "could not add $SUPERVISOR_IP/32 to the helper interface (needs NET_ADMIN; run this in CI docker)"
  exit "$rc"
fi

# curl -w prints 000 (and exits nonzero) when the connection is closed without
# an HTTP response, which is what a gate refusal looks like.
http_code() { # $1 = source address, rest = extra curl args
  _src=$1
  shift
  docker exec "$HELPER" curl -s -o /dev/null -w '%{http_code}' \
    --max-time 8 --interface "$_src" "$@" "http://${ADDON_IP}:7681/" 2>/dev/null || true
}

outside=$(http_code "$HELPER_IP")
[ "$outside" != 200 ] || fail "ingress gate relayed a connection from $HELPER_IP (only $SUPERVISOR_IP may pass)"
outside_hdr=$(http_code "$HELPER_IP" -H 'X-Hass-Source: core.ingress')
[ "$outside_hdr" != 200 ] || fail "ingress gate relayed $HELPER_IP with a forged header"

no_header=$(http_code "$SUPERVISOR_IP")
case "$no_header" in
  401|403|407) ;;
  *) fail "ttyd did not reject a Supervisor-address request without X-Hass-Source (HTTP '$no_header')" ;;
esac

with_header=$(http_code "$SUPERVISOR_IP" -H 'X-Hass-Source: core.ingress')
[ "$with_header" = 200 ] || fail "Supervisor-address request with X-Hass-Source got HTTP '$with_header', expected 200"

if [ "$rc" -eq 0 ]; then
  echo "ingress gate OK (outside=${outside}, no-header=${no_header}, with-header=${with_header})"
fi
exit "$rc"
