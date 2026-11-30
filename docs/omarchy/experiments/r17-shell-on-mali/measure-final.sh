#!/bin/bash
set -euo pipefail
export TABLET_SERIAL=R5GYB56XWDN
d=/tmp/omdroid-r17
hc=docs/omarchy/tools/hc.sh
push=docs/omarchy/tools/gpush.sh
launcher=/usr/share/omarchy/bin/omarchy-launch-shell
remote=files/usr/tmp

restart() {
    "$hc" '/dispatch hl.dsp.exec_cmd("omarchy-restart-shell >/tmp/r17-restart.log 2>&1")'
    sleep 7
    "$hc" j/layers
}

restore() {
    "$push" "$d/launch-original.sh" "$launcher"
    adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app rm -f "$remote/r17-software"
    restart
    "$hc" '/dispatch hl.dsp.focus({workspace = "2"})'
}
trap restore EXIT

# Exercise the same retry used for an early driver or Qt exit.
"$push" "$d/launch-fallback.sh" "$launcher"
restart > "$d/fallback-layers.txt"
adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app tail -8 "$remote/r17-shell-gpu.log" > "$d/fallback.log"
adb -s "$TABLET_SERIAL" shell 'p=$(pidof -s quickshell); run-as com.phoshdroid.app cat /proc/$p/environ' |
  tr '\0' '\n' | grep -x 'QT_QUICK_BACKEND=software' >> "$d/fallback.log"
"$hc" '/dispatch hl.dsp.exec_cmd("omarchy-shell shell ping >/tmp/r17-fallback-ping; timeout 10 omarchy-theme-bg-switcher >/tmp/r17-fallback-picker.log 2>&1")' > "$d/fallback-picker-dispatch.txt"
sleep 2
adb -s "$TABLET_SERIAL" exec-out screencap -p > "$d/fallback-picker.png"
"$hc" '/dispatch hl.dsp.exec_cmd("omarchy-shell shell hide omarchy.image-picker")'
sleep 3
adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app cat "$remote/r17-fallback-ping" >> "$d/fallback.log"
for workload in idle menu picker; do
    bash "$d/sample.sh" software-final "$workload"
done

adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app rm -f "$remote/r17-software"
"$push" "$d/launch-fbo.sh" "$launcher"
restart > "$d/optimized-layers.txt"
adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app tail -12 "$remote/r17-shell-gpu.log" > "$d/optimized-start.log"
grep -q 'renderer=Mali-G68' "$d/optimized-start.log"
adb -s "$TABLET_SERIAL" exec-out screencap -p > "$d/optimized-desktop.png"
for workload in idle menu picker; do
    bash "$d/sample.sh" mali-fbo "$workload"
done
"$hc" '/dispatch hl.dsp.exec_cmd("timeout 10 omarchy-theme-bg-switcher >/tmp/r17-picker-fbo.log 2>&1")'
sleep 2
adb -s "$TABLET_SERIAL" exec-out screencap -p > "$d/optimized-picker.png"
"$hc" '/dispatch hl.dsp.exec_cmd("omarchy-shell shell hide omarchy.image-picker")'
adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app tail -20 "$remote/r17-shell-gpu.log" > "$d/optimized-end.log"
adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app tail -80 "$remote/omarchy-watch.log" > "$d/watch-comparison.txt"
