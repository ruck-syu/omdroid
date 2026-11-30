#!/bin/bash

# omarchy:summary=Launch the Omarchy shell with its log kept in the journal
# omarchy:hidden=true

# Quickshell only logs to its instance runtime dir (tmpfs), so when the shell
# dies the idle/lock event trail is gone after a reboot. The journal keeps it
# across sessions, bounded and timestamped, under the omarchy-shell tag.
#
# Backgrounded because bash defers a trap until a foreground command returns but
# interrupts wait. systemd-cat execs, so the job is Quickshell itself.
#
# Quickshell's own reloading is off; Omarchy restarts the shell deliberately.
# A package upgrade rewriting $OMARCHY_PATH/shell would otherwise reload it
# against a half-written tree, and that failed reload leaves a second engine
# generation behind that turns the next restart's IPC kill into a crash.
prepare_proot_plugin_index() {
  local output="$XDG_RUNTIME_DIR/omarchy-plugin-scan.txt"
  local temporary="${output}.new"
  local manifest sub line
  local plugin_root="$OMARCHY_PATH/shell/plugins"
  local -a manifests

  : > "$temporary"
  shopt -s nullglob
  manifests=(
    "$plugin_root"/*/manifest.json
    "$plugin_root"/*/*/manifest.json
    "$plugin_root"/*/*/*.manifest.json
  )

  for manifest in "${manifests[@]}"; do
    if [[ ${manifest##*/} == manifest.json ]]; then
      sub=${manifest%/manifest.json}
    else
      sub=${manifest%/*}
    fi
    printf '===firstparty::%s===\n' "$sub" >> "$temporary"
    while IFS= read -r line || [[ -n $line ]]; do
      printf '%s\n' "$line" >> "$temporary"
    done < "$manifest"
    printf '\n=== EOM ===\n' >> "$temporary"
  done

  for sub in "$HOME/.config/omarchy/plugins"/*/; do
    [[ -f "$sub/manifest.json" ]] || continue
    printf '===thirdparty::%s===\n' "${sub%/}" >> "$temporary"
    while IFS= read -r line || [[ -n $line ]]; do
      printf '%s\n' "$line" >> "$temporary"
    done < "$sub/manifest.json"
    printf '\n=== EOM ===\n' >> "$temporary"
  done

  mv -f -- "$temporary" "$output"
}

if [[ $(uname -r) == *PRoot* ]]; then
  export OMARCHY_PROOT=1
  prepare_proot_plugin_index
fi

run_shell() {
  if [[ -S /run/systemd/journal/stdout ]]; then
    QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
      systemd-cat -t omarchy-shell -- quickshell -n -p "$OMARCHY_PATH/shell" &
  else
    # PRoot has no systemd journal. Keep the real Omarchy shell and supervision;
    # only bypass the journal transport that cannot exist in this environment.
    if [[ ${OMDROID_GPU:-} == mali && ! -e /tmp/r17-software ]]; then
      env -u QT_QUICK_BACKEND QT_QPA_PLATFORM=wayland QT_OPENGL=es2 \
        QT_WAYLAND_FORCE_NONBLOCKING_SWAP_SUPPORT=1 QSG_INFO=1 \
        QSG_RHI_BACKEND=opengl QSG_RENDER_LOOP=basic OMDROID_MALI_TRACE=1 \
        NO_AT_BRIDGE=1 QT_ACCESSIBILITY=0 QT_QPA_PLATFORMTHEME= \
        QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
        bash /tmp/r17-no-such-bridge.sh /usr/bin/quickshell -n -p "$OMARCHY_PATH/shell" \
        >>/tmp/r17-shell-gpu.log 2>&1 &
    elif [[ ${OMARCHY_GPU_MODE:-virgl} == kgsl ]]; then
      # Qt Quick's direct KGSL buffers can become permanently transparent
      # after the outer Termux:X11 Android surface reconnects. Use Qt's
      # reliable SHM renderer for the shell only; Hyprland, Weston, and apps
      # remain GPU accelerated.
      NO_AT_BRIDGE=1 QT_ACCESSIBILITY=0 QT_QPA_PLATFORMTHEME= \
        QT_QUICK_BACKEND=software QSG_RENDER_LOOP=basic \
        QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
        quickshell -n -p "$OMARCHY_PATH/shell" &
    else
      NO_AT_BRIDGE=1 QT_ACCESSIBILITY=0 QT_QPA_PLATFORMTHEME= \
        QT_QUICK_BACKEND=software QSG_RENDER_LOOP=basic \
        QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
        quickshell -n -p "$OMARCHY_PATH/shell" &
    fi
  fi
  shell_pid=$!

  local status
  while true; do
    wait "$shell_pid"
    status=$?

    # An interrupted wait and a shell killed by that signal report alike.
    kill -0 "$shell_pid" 2>/dev/null || break
  done

  shell_pid=""
  return $status
}

# A compositor busy reconfiguring outputs can miss a query without being gone,
# and that is when the shell dies.
compositor_alive() {
  local attempt

  for attempt in 1 2 3; do
    hyprctl -j monitors >/dev/null 2>&1 && return 0
    (( attempt < 3 )) && sleep 0.5
  done

  return 1
}

# Quickshell relaunches itself from its signal handlers, but Qt leaves through
# _exit() when the Wayland connection fails, raising no signal: no crash report,
# no relaunch, no bar. Supervise those deaths. A clean exit is a deliberate stop
# (omarchy-restart-shell starts its own replacement); a signal here means the
# session is going, and has to reach the shell the launcher used to exec.
terminating=0
shell_pid=""

stop() {
  terminating=1
  [[ -n $shell_pid ]] && kill -TERM "$shell_pid" 2>/dev/null
  return 0
}
trap stop HUP INT TERM

attempts=0
window_started=$SECONDS

while true; do
  # A signal during the backoff only reaches the trap once the sleep is over.
  (( terminating )) && exit 0

  run_shell
  status=$?

  (( terminating )) && exit 0
  (( status == 0 )) && exit 0

  if [[ ${OMDROID_GPU:-} == mali && ! -e /tmp/r17-software ]]; then
    echo "gpu: r17 Mali shell exit $status; using software" >> /tmp/r17-shell-gpu.log
    touch /tmp/r17-software
  fi

  # Relaunching into a session already tearing down burns the attempt budget.
  compositor_alive || exit 0

  if (( SECONDS - window_started > 60 )); then
    attempts=0
    window_started=$SECONDS
  fi

  if (( ++attempts > 5 )); then
    logger -t omarchy-shell "Giving up on the Omarchy shell after $attempts relaunches in under a minute."
    exit 1
  fi

  logger -t omarchy-shell "Omarchy shell exited with status $status; relaunching."
  sleep 1
done
