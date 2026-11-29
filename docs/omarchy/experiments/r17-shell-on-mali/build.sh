#!/bin/bash
set -e
rtk proxy docker run --rm --platform linux/arm64 -v /tmp/omdroid-r17:/trial -v /tmp/omdroid-mali-bridge-v2/libhybris-build:/hybris:ro omdroid-r17-builder sh -ec '
cd /trial/source
gcc -O2 -shared -fPIC -fstack-protector-strong -I/hybris/src/libhybris/hybris/include bridge.c dispatch.S -L/hybris/stage/opt/udroid/graphics/lib/bridge -l:libhybris-common.so.1.0.0 -Wl,-z,defs,-z,now -o ../libomdroid-mali.so
gcc -O2 -shared -fPIC -fstack-protector-strong -I. -I/hybris/src/libhybris/hybris/include wayland.c -L/trial -l:libomdroid-mali.so -lwayland-client -Wl,-rpath,\$ORIGIN,-z,defs,-z,now -o ../libomdroid-mali-wayland.so
'
for pair in libomdroid-mali.so:libomdroid-mali.so libomdroid-mali-wayland.so:r17-wayland.so; do
    rtk proxy adb -s R5GYB56XWDN push "/tmp/omdroid-r17/${pair%:*}" /data/local/tmp/r17-upload >/dev/null
    rtk proxy adb -s R5GYB56XWDN shell run-as com.phoshdroid.app cp /data/local/tmp/r17-upload "files/usr/tmp/${pair#*:}"
done
