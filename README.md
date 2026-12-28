# sdrangelsrv-docker

Container images of [SDRangel](https://github.com/f4exb/sdrangel)'s headless
server, `sdrangelsrv`, for **linux/arm64** (Raspberry Pi 4/5, RK3588 boards
such as the Turing RK1, Apple Silicon hosts, ...).

```
docker pull chrisfu/sdrangelsrv:v8.3.0
docker pull ghcr.io/chrisfu/sdrangelsrv:v8.3.0
```

Images are built automatically for every SDRangel release tag from v8.3.0
onwards, usually within a few hours of the release. They are a drop-in
replacement for [`f4exb06/sdrangelsrv`](https://hub.docker.com/r/f4exb06/sdrangelsrv):
same user, groups, paths, entrypoint and plugins, and the
[sdrangel Helm chart](https://github.com/chrisfu/charts/tree/main/charts/sdrangel)
uses either.

## How these images compare with `f4exb06/sdrangelsrv`

|                          | `f4exb06/sdrangelsrv:v8.2.0` | `chrisfu/sdrangelsrv:v8.3.0` |
|--------------------------|------------------------------|------------------------------|
| Download (compressed)    | 1.6 GB                       | 340 MB                       |
| Size on disk             | 4.1 GB                       | 905 MB                       |
| Rx sample size           | 16 bit                       | 16 bit                       |
| User                     | `sdr` (1000:1000), groups incl. `plugdev` | same              |
| Entrypoint               | `/start.sh`                  | same                         |
| Plugins                  | all                          | all (plus those new since 8.2.0) |
| DSD voice (DMR, D-STAR, P25, YSF, NXDN) without an AMBE dongle | no | yes |
| Angel61 V1 voice         | no                           | yes                          |
| TETRA demodulator (8.4.0+) | n/a                        | yes                          |

**Parity.** f4exb's ARM recipe is not published, so these images are built from
the public [sdrangel-docker](https://github.com/f4exb/sdrangel-docker) recipe,
pinned to a reviewed commit and patched to match what the official image
contains, as reconstructed from its layer history and installed files:

- [`patches/0001-parity-plus.patch`](patches/0001-parity-plus.patch)
  - builds `libmirisdr-6` v1.2.0, needed by SDRangel 8.3.0's SDRplay plugin
    (upstream made the same change in its x86 recipe only);
  - builds `mbevocoder` v3.0.0 and `vocoscodec` v1, as the official image does,
    and drops `mbelib`, `dsdcc` and UHD, which it doesn't have;
  - **and** tells SDRangel's build where the two codecs are. The official image
    installs them but SDRangel never finds them, so its DSD demodulator and DSE
    modulator have no software vocoder and Angel61 V1 voice is unavailable.
  - from SDRangel 8.4.0, builds `libtetra` and `OpenACELP`, without which
    SDRangel skips its TETRA demodulator. They are built the way SDRangel's own
    bundled-libraries build does it, at the commits that SDRangel release pins;
  - compiles SDRangel for plain ARMv8-A (`-DARCH_OPT=armv8-a`) and LimeSuite
    without its CPU-specific flags. The recipe's default, `-march=native`,
    tunes the binaries to the build host: on GitHub's ARMv9 runners that adds
    SVE instructions, which crash (SIGILL) on the Cortex-A76/A72 cores of an
    RK3588 or a Raspberry Pi.
- [`patches/0002-slim-runtime.patch`](patches/0002-slim-runtime.patch) adds a
  `runtime` stage: a clean `ubuntu:24.04` with only the stripped contents of
  `/opt/install` and the Ubuntu packages that provide the libraries
  sdrangelsrv links to or loads at run time (worked out at build time with
  `ldd`, plus Qt's run-time plugins). The source tree, compilers, headers and
  `-dev` packages stay behind. The build fails if any binary contains SVE
  instructions. The base remains Ubuntu 24.04: it is what
  everything is compiled against, so Alpine or distroless would break parity.

Every build is checked before it is pushed:

- [`scripts/inspect.sh`](scripts/inspect.sh) lists the user, groups, plugins,
  libraries, unresolved libraries and tools, so any two images can be diffed;
- [`scripts/smoke-test.sh`](scripts/smoke-test.sh) starts sdrangelsrv the way
  the Helm chart does, then checks the REST API answers with the expected
  version and 16-bit samples, lists every channel, feature and device plugin,
  and fails if any plugin fails to load.

The image records the SDRangel commit it was built from in the
`org.opencontainers.image.revision` label, and the recipe commit in
`io.github.chrisfu.recipe-ref`.

## Tags

- `vX.Y.Z` - the SDRangel release.
- `latest` - the newest release.

Release candidates for testing (e.g. `v8.3.0-rc1`) are pushed by hand and may
disappear.

## Building locally

Requires Docker with buildx on an arm64 host (or QEMU emulation, much slower).

```
scripts/build.sh v8.3.0                 # -> chrisfu/sdrangelsrv:v8.3.0 (slim)
TARGET=server scripts/build.sh v8.3.0   # the full build image, like f4exb06's
scripts/smoke-test.sh chrisfu/sdrangelsrv:v8.3.0 v8.3.0
scripts/inspect.sh chrisfu/sdrangelsrv:v8.3.0 > new.txt
scripts/inspect.sh f4exb06/sdrangelsrv:v8.2.0 > old.txt && diff old.txt new.txt
```

`NB_CORES` sets parallel compile jobs (default: CPUs, at most 6; large C++
libraries run out of memory beyond that with 8 GB). A full build takes about
an hour on an Apple Silicon laptop.

## Automation

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs every 6 hours
and on demand:

1. `scripts/missing-tags.sh` lists SDRangel release tags (`vX.Y.Z`, from
   `MIN_VERSION` in [`upstream.env`](upstream.env)) missing from either
   registry;
2. each is built on a GitHub-hosted arm64 runner, inspected and smoke tested;
3. images that pass are pushed to Docker Hub and GHCR, and the newest release
   also as `latest`.

A manual run can build a specific tag, or build and test without pushing.

Repository secrets: `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` (a Docker Hub
access token with read/write scope). GHCR uses the workflow's `GITHUB_TOKEN`.

### Updating the recipe

`RECIPE_REF` in `upstream.env` pins sdrangel-docker to a reviewed commit. To
move it, update the ref, rebuild locally, and fix the patches if they no
longer apply (`scripts/build.sh` stops if a patch fails). Compare the result
with the previous image using `scripts/inspect.sh`.

## Running

The images behave like `f4exb06/sdrangelsrv`; see
[sdrangel-docker](https://github.com/f4exb/sdrangel-docker) for `docker run`
examples, or the [Helm chart](https://github.com/chrisfu/charts/tree/main/charts/sdrangel)
for Kubernetes. USB SDRs need access to `/dev/bus/usb` and udev rules on the
host.

## Licence

SDRangel and the libraries in these images are licensed under their own terms
(SDRangel: GPL-3.0-or-later). The corresponding source for each image is the
SDRangel tag in its `org.opencontainers.image.revision` label, the
sdrangel-docker commit in `io.github.chrisfu.recipe-ref`, and the patches in
this repository.
