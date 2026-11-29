#!/bin/bash
set -e
export TABLET_SERIAL=R5GYB56XWDN
mode=$1
sample=$2
date -u > "/tmp/omdroid-r17/$mode-$sample.info"
adb -s "$TABLET_SERIAL" shell 'pidof Hyprland quickshell' >> "/tmp/omdroid-r17/$mode-$sample.info"
if [[ $sample != idle ]]; then
    docs/omarchy/tools/hc.sh "/dispatch hl.dsp.exec_cmd(\"timeout -k 1 23 bash /tmp/r17-bench-direct.sh $sample >/tmp/r17-bench-$mode-$sample.log 2>&1\")" >> "/tmp/omdroid-r17/$mode-$sample.info"
fi
adb -s "$TABLET_SERIAL" shell top -b -n 11 -d 1 -s 2 -o PID,%CPU,NAME > "/tmp/omdroid-r17/$mode-$sample-top.txt"
if [[ $sample != idle ]]; then
    sleep 15
    adb -s "$TABLET_SERIAL" shell run-as com.phoshdroid.app cat "files/usr/tmp/r17-bench-$mode-$sample.log" >> "/tmp/omdroid-r17/$mode-$sample.info"
fi
