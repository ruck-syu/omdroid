#!/bin/bash
# Build the ARM64 glibc bridge and stage it for APK overlay sync and rootfs packaging.
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
output=$root/overlay/etc/phoshdroid/mali
work=$(mktemp -d "${TMPDIR:-/tmp}/omdroid-mali-build.XXXXXX")
trap 'rm -rf "$work"' EXIT

revision=4a03b179a986578d2c6685299ea9e7ae8fa387ec
builder=udroid-graphics-build:jammy-aarch64
if [ -n "${OMDROID_LIBHYBRIS_BUILD:-}" ]; then
    hybris=$(cd "$OMDROID_LIBHYBRIS_BUILD" && pwd)
else
    reference=$work/reference
    git init -q "$reference"
    git -C "$reference" remote add origin https://github.com/RandomCoderOrg/mesa-gfxstream.git
    git -C "$reference" config remote.origin.promisor true
    git -C "$reference" config remote.origin.partialclonefilter blob:none
    git -C "$reference" sparse-checkout set vendor-graphics
    git -C "$reference" fetch --depth=1 --filter=blob:none origin "$revision"
    git -C "$reference" checkout --detach FETCH_HEAD
    docker build --platform linux/arm64 --tag "$builder" \
        --file "$reference/vendor-graphics/build/Dockerfile.jammy-aarch64" "$reference"
    hybris=$work/libhybris
    "$reference/vendor-graphics/build/build-libhybris.sh" "$hybris"
fi

bridge=$hybris/stage/opt/udroid/graphics/lib/bridge
docker run --rm --platform linux/arm64 \
    --volume "$root/mali:/source:ro" --volume "$hybris:/hybris:ro" --volume "$work:/output" \
    "$builder" gcc -O2 -shared -fPIC -fstack-protector-strong \
    -I/hybris/src/libhybris/hybris/include \
    /source/bridge.c /source/dispatch.S \
    -L/hybris/stage/opt/udroid/graphics/lib/bridge -l:libhybris-common.so.1.0.0 \
    -Wl,-z,defs,-z,now,-z,relro,-z,noexecstack -o /output/libomdroid-mali.so

# libEGL.so for fastfetch: no libhybris dependency, it calls the preloaded bridge.
docker run --rm --platform linux/arm64 \
    --volume "$root/mali:/source:ro" --volume "$work:/output" \
    "$builder" gcc -O2 -Wall -Wextra -shared -fPIC -fstack-protector-strong \
    -Wl,-soname,libEGL.so,-z,defs,-z,now,-z,relro,-z,noexecstack \
    -o /output/libEGL.so /source/egl-probe.c -ldl

install -d "$output/libhybris/linker" "$output/licenses" "$output/egl-probe"
install -m 644 "$work/libEGL.so" "$output/egl-probe/libEGL.so"
install -m 644 "$work/libomdroid-mali.so" "$output/libomdroid-mali.so"
install -m 644 "$bridge/libhybris-common.so.1.0.0" "$output/libhybris-common.so.1"
install -m 644 "$bridge/libhybris/linker/q.so" "$output/libhybris/linker/q.so"
for license in "$hybris"/src/libhybris/LICENSE.*; do
    sed 's/[[:blank:]]*$//' "$license" > "$output/licenses/${license##*/}"
done
install -m 644 "$root/../LICENSE" "$output/licenses/OMDROID-MIT"
