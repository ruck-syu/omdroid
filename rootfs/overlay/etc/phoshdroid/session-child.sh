#!/bin/bash
# cage's only client. Starts Hyprland with no fixed sleep: fit-x11.py --wait
# resizes cage's X11 window to the X root (each side rounded down to even) and
# returns as soon as that geometry is confirmed, capped at FIT_WAIT seconds (on
# the cap it logs one line and Hyprland starts anyway).
#
# The confirmed size is then handed to Hyprland as OMARCHY_OUTPUT_WIDTH/HEIGHT,
# which is what monitors.lua turns into its mode: the mode is exactly the size
# cage has (never the odd host prediction, which cannot match the even-rounded
# window) and the refresh hint start.sh exported is kept.
#
# GPU fallback (launch-contract section 9): Mali first checks the Android GLES
# bridge. Mali and auto KGSL sessions retry an early Hyprland failure once on
# llvmpipe. A marker sends any host retry of this launch straight to software.
#
# Runs inside dbus-run-session, with the guest environment already exported.
X=${PHOSHDROID_XDISPLAY:-:0}
rm -f /tmp/omarchy-fit
python3 /etc/phoshdroid/fit-x11.py --wait "${FIT_WAIT:-10}" "$X"
if read -r fw fh < /tmp/omarchy-fit; then
    export OMARCHY_OUTPUT_WIDTH=$fw OMARCHY_OUTPUT_HEIGHT=$fh
fi

# cage connects to Xlorie. Hyprland sets DISPLAY itself after opening Xwayland.
unset DISPLAY
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-wayland}"

# The image's patched Mesa is for the compositor, not the Xwayland GLX server.
# Keep the stock-library wrapper on Hyprland's PATH for its Xwayland child.
xwayland_bin=/etc/phoshdroid/bin/xwayland
if [ -x /usr/bin/Xwayland ] && chmod 755 "$xwayland_bin/Xwayland"; then
    export PATH="$xwayland_bin:$PATH"
fi

HYPRLAND=/opt/omarchy-android/hyprland/bin/Hyprland
HYPRLAND_CONFIG=/home/omarchy/.config/hypr/hyprland.lua

# The software block of start.sh, for the one case where this script switches mode.
gpu_software_env() {
    export OMDROID_GPU=software
    export OMARCHY_GPU_MODE=software
    export MESA_LOADER_DRIVER_OVERRIDE=swrast LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe
    unset VK_ICD_FILENAMES FD_KGSL_ENABLE_DMABUF HYPRLAND_ANDROID_DMABUF
}

gpu_fallback() {
    : > "$XDG_RUNTIME_DIR/omdroid-gpu-fallback"
    gpu_software_env
    echo "gpu: mode=software source=$OMDROID_GPU_SOURCE from=fallback"
}

hyprland=("$HYPRLAND" --config "$HYPRLAND_CONFIG")
retry=0
case "${OMDROID_GPU:-}" in
    mali)
        bridge=/etc/phoshdroid/mali/run.sh
        preflight=$(timeout -k 1 5 bash "$bridge" --probe 2>&1)
        status=$?
        printf '%s\n' "$preflight"
        if [ "$status" -eq 0 ] && [[ "$preflight" == *"gpu: Mali GLES preflight renderer=Mali-"* ]]; then
            hyprland=(bash "$bridge" "${hyprland[@]}")
            retry=1
        else
            echo "gpu: Mali GLES preflight failed; starting Hyprland in software mode"
            gpu_fallback
        fi
        ;;
    kgsl)
        if [ "${OMDROID_GPU_SOURCE:-}" = auto ] && [ "${OMDROID_GPU_FALLBACK:-1}" != 0 ]; then
            retry=1
        fi
        ;;
esac

if [ "$retry" -eq 1 ]; then
    stopping=0
    started=$SECONDS
    "${hyprland[@]}" &
    hypr=$!
    # cage ends its client with a signal: pass it on, and never mistake it for a crash.
    trap 'stopping=1; kill -TERM "$hypr" 2>/dev/null' TERM INT HUP
    wait "$hypr"
    rc=$?
    while kill -0 "$hypr" 2>/dev/null; do
        wait "$hypr"
        rc=$?
    done
    trap - TERM INT HUP
    ran=$((SECONDS - started))
    if [ "$rc" -eq 0 ] || [ "$stopping" -eq 1 ] || [ "$ran" -ge "${OMDROID_GPU_FALLBACK_WINDOW:-15}" ]; then
        exit "$rc"
    fi
    echo "gpu: Hyprland exited $rc after ${ran}s in $OMDROID_GPU mode; starting it once more in software mode"
    # Whatever the failed start left behind: its instance dir, and a shell that holds
    # the one-shot launch lock the next Hyprland config takes.
    pkill -x quickshell 2>/dev/null
    pkill -f omarchy-launch-shell 2>/dev/null
    rm -rf "$XDG_RUNTIME_DIR"/hypr/* "$XDG_RUNTIME_DIR/omarchy-shell-launch.lock"
    gpu_fallback
    hyprland=("$HYPRLAND" --config "$HYPRLAND_CONFIG")
fi
exec "${hyprland[@]}"
