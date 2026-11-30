#!/bin/bash
set -e
mode=$1
rows=""
if [[ $mode == picker ]]; then
    rows=$(base64 -w 0 "$HOME/.cache/omarchy/image-selector/988c70d7a3397910428a7a9abcc37a24.rows")
fi
sleep 1
start=$EPOCHREALTIME
for i in {1..10}; do
    if [[ $mode == picker ]]; then
        [[ $(omarchy-shell image-selector open "" "$rows" "" "" "" false false) == ok ]]
        sleep 0.55
        omarchy-shell shell hide omarchy.image-picker >/dev/null
    else
        omarchy-shell shell summon omarchy.menu '{"menu":"root"}' >/dev/null
        sleep 0.55
        omarchy-shell shell hide omarchy.menu >/dev/null
    fi
    echo "$i $EPOCHREALTIME"
    sleep 0.30
done
echo "start=$start end=$EPOCHREALTIME"
