#!/bin/bash
# Scope the libhybris preload to the probe or Hyprland.
set -eu
dir=/etc/phoshdroid/mali
export HYBRIS_TLS_PRELOAD=/vendor/lib64/egl/libGLES_mali.so
for file in "$HYBRIS_TLS_PRELOAD" "$dir/libomdroid-mali.so" "$dir/libhybris-common.so.1" "$dir/libhybris/linker/q.so"; do
    if [ ! -r "$file" ]; then
        echo "gpu: Mali GLES bridge cannot read $file" >&2
        exit 78
    fi
done
export HYBRIS_FORCE_LEGACY_PROPERTY_HOOKS=1 HYBRIS_SKIP_BIONIC_PROPERTY_INIT=1 HYBRIS_PTHREAD_RAW_EXIT=1
export HYBRIS_LINKER_DIR="$dir/libhybris/linker"
export HYBRIS_LD_LIBRARY_PATH=/system/lib64:/system_ext/lib64:/product/lib64:/vendor/lib64:/vendor/lib64/egl:/vendor/lib64/hw:/odm/lib64:/apex/com.android.runtime/lib64/bionic:/apex/com.android.i18n/lib64:/apex/com.android.tethering/lib64
export ANDROID_ROOT=/system ANDROID_DATA=/data ANDROID_RUNTIME_ROOT=
export ANDROID_ART_ROOT=/apex/com.android.art ANDROID_I18N_ROOT=/apex/com.android.i18n ANDROID_TZDATA_ROOT=/apex/com.android.tzdata
export OMDROID_MALI_PREVIOUS_PRELOAD="${LD_PRELOAD:-}"
export LD_PRELOAD="$dir/libomdroid-mali.so:$dir/libhybris-common.so.1${LD_PRELOAD:+:$LD_PRELOAD}"
if [ "$1" = --probe ]; then
    export OMDROID_MALI_PROBE=1
    exec /usr/bin/true
fi
unset OMDROID_MALI_PROBE
exec "$@"
