#!/usr/bin/env bash
# Build sdrangelsrv for one SDRangel release tag, from SDRangel's own Docker
# recipe (pinned in upstream.env) plus our patches/, and load it into the
# local Docker image store. Nothing is pushed.
#
# Usage: scripts/build.sh <sdrangel-tag> [image-tag]
#   e.g. scripts/build.sh v8.3.0                  -> chrisfu/sdrangelsrv:v8.3.0
#        scripts/build.sh v8.3.0 v8.3.0-local
#
# Environment:
#   NB_CORES  parallel compile jobs (default: number of CPUs, at most 6, as
#             large C++ libraries such as UHD run out of memory beyond that)
#   BUILDER   buildx builder to use (default: the current one)
#   TARGET    Dockerfile stage to build: runtime (default, the slim image) or
#             server (the full build image, as f4exb06/sdrangelsrv ships)
#   EXTRA_BUILD_ARGS  extra arguments for docker buildx build
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck source=../upstream.env
. ./upstream.env

tag=${1:?usage: build.sh <sdrangel-tag> [image-tag]}
image_tag=${2:-$tag}
image=chrisfu/sdrangelsrv:$image_tag

cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
nb_cores=${NB_CORES:-$(( cpus < 6 ? cpus : 6 ))}

# Fresh copy of the recipe at the pinned commit, with our patches applied.
work=.work/recipe
rm -rf "$work"
mkdir -p "$work"
git -C "$work" init -q
git -C "$work" fetch -q --depth 1 "$RECIPE_REPO" "$RECIPE_REF"
git -C "$work" checkout -q FETCH_HEAD
for p in patches/*.patch; do
    [ -e "$p" ] || continue
    echo "applying $p"
    git -C "$work" apply --whitespace=nowarn "../../$p"
done

context=$work/$(dirname "$RECIPE_DOCKERFILE")
# The SDRangel commit the tag points to, recorded as a label: the slim image
# has no source tree to read it from.
revision=$(git ls-remote "$SDRANGEL_REPO" "refs/tags/$tag^{}" "refs/tags/$tag" | head -1 | cut -f1)
echo "building $image from sdrangel $tag (recipe ${RECIPE_REF:0:7}, $nb_cores jobs)"
# shellcheck disable=SC2086
docker buildx build ${BUILDER:+--builder "$BUILDER"} --load --platform linux/arm64 \
    --build-arg branch=master \
    --build-arg sdrangel_tag="$tag" \
    --build-arg clone_label="$tag" \
    --build-arg rx_24bits="$RX_24BITS" \
    --build-arg nb_cores="$nb_cores" \
    --build-arg uid=1000 \
    --label org.opencontainers.image.title=sdrangelsrv \
    --label org.opencontainers.image.version="${tag#v}" \
    --label org.opencontainers.image.source=https://github.com/chrisfu/sdrangelsrv-docker \
    --label org.opencontainers.image.licenses=GPL-3.0-or-later \
    --label org.opencontainers.image.description="Headless SDRangel server (sdrangelsrv) $tag, built from f4exb/sdrangel-docker" \
    --label org.opencontainers.image.revision="$revision" \
    --label io.github.chrisfu.recipe-ref="$RECIPE_REF" \
    --target "${TARGET:-runtime}" \
    -f "$work/$RECIPE_DOCKERFILE" \
    -t "$image" \
    ${EXTRA_BUILD_ARGS:-} \
    "$context"
echo "built $image"
