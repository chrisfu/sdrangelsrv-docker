#!/usr/bin/env bash
# Print, as a JSON array, the SDRangel release tags (vX.Y.Z, from MIN_VERSION
# on) that are missing from at least one of our registries, oldest first.
# Pre-releases and other tags are ignored. At most MAX_TAGS (default 3) are
# printed, so a first run or a long outage doesn't queue a day of builds.
#
# Also prints `latest=vX.Y.Z` (the newest release) on stderr for logs.
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck source=../upstream.env
. ./upstream.env

max=${MAX_TAGS:-3}

releases=$(git ls-remote --tags --refs "$SDRANGEL_REPO" 'v*' |
    sed 's|.*refs/tags/||' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' |
    sort -V |
    awk -v min="$MIN_VERSION" '
        function key(v,  a) { sub(/^v/, "", v); split(v, a, "."); return sprintf("%06d%06d%06d", a[1], a[2], a[3]) }
        key($0) >= key(min)')

echo "latest=$(tail -1 <<<"$releases")" >&2

exists() { docker buildx imagetools inspect "$1" >/dev/null 2>&1; }

missing=()
for tag in $releases; do
    for image in $IMAGES; do
        if ! exists "$image:$tag"; then
            echo "missing: $image:$tag" >&2
            missing+=("$tag")
            break
        fi
    done
    [ "${#missing[@]}" -ge "$max" ] && break
done

if [ "${#missing[@]}" -eq 0 ]; then
    echo '[]'
else
    printf '%s\n' "${missing[@]}" | jq -R . | jq -cs .
fi
