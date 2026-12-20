#!/usr/bin/env bash
# Start sdrangelsrv from an image the way the Helm chart does (no SDR
# attached), query its REST API and print what it reports, then check:
#
#   - the API answers,
#   - the reported version matches the expected one (if given),
#   - samples are 16 bit (or the value of EXPECT_RX_BITS),
#   - no plugin failed to load.
#
# Usage: smoke-test.sh <image> [expected-version, e.g. 8.3.0]
# The report goes to stdout, so two images' reports can be compared with diff.
set -euo pipefail

image=${1:?usage: smoke-test.sh <image> [expected-version]}
expect_version=${2:-}
expect_bits=${EXPECT_RX_BITS:-16}
port=${SMOKE_PORT:-18091}
name=sdrangelsrv-smoke-$$

cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --name "$name" -p "127.0.0.1:$port:8091" \
    -e LD_LIBRARY_PATH=/opt/install/libsdrplay/lib:/opt/install/xtrx-images/lib \
    --entrypoint /opt/install/sdrangel/bin/sdrangelsrv \
    "$image" --api-address 0.0.0.0 --api-port 8091 >/dev/null

api="http://127.0.0.1:$port/sdrangel"
for _ in $(seq 1 90); do
    curl -sf -m 3 "$api" >/dev/null && break
    if [ "$(docker inspect -f '{{.State.Running}}' "$name")" != true ]; then
        docker logs "$name" 2>&1 | tail -30
        echo "FAIL: sdrangelsrv exited" >&2
        exit 1
    fi
    sleep 2
done
if ! curl -sf -m 3 "$api" >/dev/null; then
    docker logs "$name" 2>&1 | tail -30
    echo "FAIL: the REST API did not answer within 3 minutes" >&2
    exit 1
fi

fail=0
get() { curl -sf -m 10 "$api${1:+/$1}"; }

info=$(get "")
version=$(jq -r .version <<<"$info")
bits=$(jq -r .dspRxBits <<<"$info")
echo "## server"
jq -r '"version: \(.version)\nqt: \(.qtVersion)\nrx bits: \(.dspRxBits)\ntx bits: \(.dspTxBits)\narchitecture: \(.architecture)\nos: \(.os)"' <<<"$info"

for spec in "rx channels|channels?direction=0|.channels[].id" \
            "tx channels|channels?direction=1|.channels[].id" \
            "features|features|.features[].id" \
            "rx devices found without hardware|devices?direction=0|.devices[].hwType" \
            "tx devices found without hardware|devices?direction=1|.devices[].hwType"; do
    IFS='|' read -r title path filter <<<"$spec"
    list=$(get "$path" | jq -r "$filter" | sort -u)
    printf '\n## %s (%d)\n%s\n' "$title" "$(grep -c . <<<"$list" || true)" "$list"
done

logs=$(docker logs "$name" 2>&1)
loaded=$(grep -c "PluginManager::loadPluginsDir: fileName:" <<<"$logs" || true)
errors=$(grep -E "Cannot load library|undefined symbol|not a valid Qt plugin|PluginManager::loadPluginsDir: .*(error|failed)" <<<"$logs" || true)
printf '\n## plugin files loaded\n%s\n' "$loaded"
printf '\n## plugin load errors\n%s\n' "${errors:-none}"

[ -n "$errors" ] && { echo "FAIL: plugins failed to load" >&2; fail=1; }
[ "$bits" = "$expect_bits" ] || { echo "FAIL: dspRxBits is $bits, expected $expect_bits" >&2; fail=1; }
if [ -n "$expect_version" ] && [ "$version" != "${expect_version#v}" ]; then
    echo "FAIL: version is $version, expected ${expect_version#v}" >&2
    fail=1
fi
[ "$fail" = 0 ] && echo "PASS: $image" >&2
exit "$fail"
