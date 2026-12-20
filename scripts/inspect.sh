#!/usr/bin/env bash
# Print the characteristics of an sdrangelsrv image, one section per heading,
# so that two images can be compared with diff:
#
#   scripts/inspect.sh f4exb06/sdrangelsrv:v8.2.0 > a.txt
#   scripts/inspect.sh chrisfu/sdrangelsrv:v8.3.0 > b.txt
#   diff a.txt b.txt
#
# Version numbers in file names are normalised (libfoo.so.1.2.3 -> libfoo.so.*)
# so that a version bump does not hide real differences.
set -euo pipefail

image=${1:?usage: inspect.sh <image>}

section() { printf '\n## %s\n' "$1"; }

section "config"
docker image inspect "$image" --format '
architecture: {{.Architecture}}
user: {{.Config.User}}
workdir: {{.Config.WorkingDir}}
entrypoint: {{json .Config.Entrypoint}}
cmd: {{json .Config.Cmd}}
ports: {{json .Config.ExposedPorts}}'

section "labels"
docker image inspect "$image" --format '{{range $k, $v := .Config.Labels}}{{$k}}={{$v}}
{{end}}' | grep -v '^$' | sort

section "build args"
docker history --no-trunc --format '{{.CreatedBy}}' "$image" |
    grep -o '^RUN |[0-9]* [^/]*' | sed 's/^RUN |[0-9]* //' | sort -u

# Everything else runs inside the image. LD_LIBRARY_PATH matches what the
# image's /start.sh and the Helm chart set.
docker run --rm --entrypoint bash \
    -e LD_LIBRARY_PATH=/opt/install/libsdrplay/lib:/opt/install/xtrx-images/lib \
    "$image" -c '
section() { printf "\n## %s\n" "$1"; }
norm() { sed -E "s/\.so(\.[0-9]+)+/.so.*/; s/-[0-9]+(\.[0-9]+)+\.so/-*.so/"; }

section "user"
id

section "os"
. /etc/os-release && echo "$PRETTY_NAME"

section "/opt/install"
ls /opt/install

section "sdrangel version"
cd /opt/build/sdrangel 2>/dev/null && git log -1 --format="commit %H (%cd)" --date=short 2>/dev/null || echo "no source tree"
sed -nE "s/^set\(sdrangel_VERSION_(MAJOR|MINOR|PATCH) \"([0-9]+)\"\)/\2/p" /opt/build/sdrangel/CMakeLists.txt 2>/dev/null | paste -sd. - | sed "s/^/version /"

section "sample size"
grep -E "^RX_SAMPLE_24BIT" /opt/build/sdrangel/build/CMakeCache.txt 2>/dev/null || echo "no CMakeCache"

section "plugins"
find /opt/install/sdrangel/lib -path "*plugins*" -name "*.so" -printf "%P\n" | sort

section "sdrangel libraries"
find /opt/install/sdrangel/lib -name "*.so*" ! -path "*plugins*" -printf "%P\n" | norm | sort -u

section "LimeSuite"
ls /opt/install/LimeSuite/lib 2>/dev/null | grep -E "^libLimeSuite\.so\." | sort | tail -1

section "unresolved libraries"
missing=$(for f in /opt/install/sdrangel/bin/sdrangelsrv $(find /opt/install/sdrangel/lib -name "*.so"); do
    ldd "$f" 2>/dev/null | grep "not found" | sed "s|^|$(basename "$f"): |"
done | sort -u)
echo "${missing:-none}"

section "tools"
for t in fftwf-wisdom LimeUtil rtl_test hackrf_info SoapySDRUtil; do
    command -v "$t" >/dev/null && echo "$t: yes" || echo "$t: no"
done

section "packages (count)"
dpkg -l | grep -c "^ii"
'
