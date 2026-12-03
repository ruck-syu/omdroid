#!/bin/bash
# Host test (R11 S4): the completeness hook, omdroid-session and the systemctl wrapper.
# No device: every path the hook touches is redirected into a scratch tree through the
# OMDROID_COMPLETE_* overrides, and a small background loop plays the host app that
# takes the guest request file. usage: complete-hook-test.sh   (exit 0 = all passed)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
D=$(cd "$HERE/../../../rootfs/overlay/etc/phoshdroid/complete" && pwd)
OMARCHY=${OMARCHY_DIR:-/nonexistent}   # an extracted usr/share/omarchy, optional (only the menu template comes from it)
T=$(mktemp -d "${TMPDIR:-/tmp}/complete-hook.XXXXXX")
fail=0
ok() { echo "PASS  $1"; }
bad() { echo "FAIL  $1  -- $2"; fail=1; }
check() { if eval "$2"; then ok "$1"; else bad "$1" "$2"; fi; }

export OMDROID_SESSION_LOG=$T/session.log HOME=$T/home OMDROID_COMPLETE_DIR=$D OMDROID_COMPLETE_BIN=$T/bin OMDROID_COMPLETE_OMARCHY_BIN=$T/omarchy-bin
export OMDROID_COMPLETE_REAL_XTE=$T/no-such-xte OMDROID_COMPLETE_NVIM=no-such-nvim OMDROID_COMPLETE_NANO=bash
# The clipboard bridge is a long-running process with its own start/stop section below;
# off here so its pkill does not shift the counters the session tests assert on.
export OMDROID_COMPLETE_CLIPBOARD=0
# The browser section links each Chromium-family name the image has; a fake /usr/bin keeps
# that independent of what this host happens to install.
# Each fake prints its arguments one per line, so the launcher section can read back
# exactly what the real browser would be started with. The desktop entries live in a
# scratch tree too: Chromium's names its binary by full path, Brave's does not.
mkdir -p "$T/usrbin" "$T/apps-src" "$T/etc"
for b in brave chromium; do printf '#!/bin/sh\nprintf "%%s\\n" "$@"\n' > "$T/usrbin/$b"; chmod 755 "$T/usrbin/$b"; done
printf '[Desktop Entry]\nName=Chromium\nExec=/usr/bin/chromium %%U\nActions=new-window;\n\n[Desktop Action new-window]\nName=New Window\nExec=/usr/bin/chromium\n' > "$T/apps-src/chromium.desktop"
printf '[Desktop Entry]\nName=Brave\nExec=brave %%U\n' > "$T/apps-src/brave.desktop"
export OMDROID_COMPLETE_USRBIN=$T/usrbin OMDROID_COMPLETE_APPS_SRC=$T/apps-src OMDROID_COMPLETE_APPS=$T/apps OMDROID_COMPLETE_ETC=$T/etc
unset XDG_CONFIG_HOME OMDROID_GPU
export OMDROID_COMPLETE_LOG=$T/hook.log OMDROID_HOST_DIR=$T/host OMDROID_SESSION_WAIT_DS=8
mkdir -p "$HOME/.config/hypr" "$HOME/.config/omarchy/extensions"
cat > "$HOME/.config/chromium-flags.conf" <<'FLAGS'
# image defaults
--ozone-platform=x11
--ozone-platform-hint=x11
--enable-features=TouchpadOverscrollHistoryNavigation,Vulkan,VulkanFromANGLE,DefaultANGLEVulkan
--use-gl=angle
--use-angle=vulkan
FLAGS
CHROMIUM_FLAGS=$HOME/.config/chromium-flags.conf
BRAVE_FLAGS=$HOME/.config/brave-flags.conf
cp "$CHROMIUM_FLAGS" "$T/chromium.orig"
printf -- '-- user looknfeel\nhl.config({ general = { gaps_in = 3 } })\n' > "$HOME/.config/hypr/looknfeel.lua"
LOOK=$HOME/.config/hypr/looknfeel.lua; cp "$LOOK" "$T/look.orig"
mkdir -p "$HOME/.config/omarchy/extensions" "$T/bin" "$T/omarchy-bin" "$T/host" "$T/stubs"
# The dev box may itself run Omarchy: stub every command omdroid-session calls that could reach a
# real desktop (window close, OSD, notification), and refuse to go on unless the stubs win in PATH.
for c in omarchy-osd omarchy-hyprland-window-close-all; do printf '#!/bin/bash\n: stub\n' > "$T/stubs/$c"; chmod 755 "$T/stubs/$c"; done
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/notified"\n' "$T" > "$T/stubs/omarchy-notification-send"; chmod 755 "$T/stubs/omarchy-notification-send"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/pkill.calls"\n' "$T" > "$T/stubs/pkill"; chmod 755 "$T/stubs/pkill"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/hyprctl.calls"\nexit ${HYPRCTL_RC:-0}\n' "$T" > "$T/stubs/hyprctl"; chmod 755 "$T/stubs/hyprctl"
export PATH=$T/stubs:$PATH
for c in omarchy-osd omarchy-hyprland-window-close-all omarchy-notification-send pkill hyprctl; do
    case "$(command -v $c)" in "$T"/stubs/*) ;; *) echo "refusing to run: $c is not stubbed"; exit 2 ;; esac
done
cp "$OMARCHY/config/omarchy/extensions/omarchy-menu.jsonc" "$HOME/.config/omarchy/extensions/" 2> /dev/null || printf '{\n}\n' > "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
for n in lock logout reboot shutdown; do
    printf '#!/bin/bash\necho original-%s\n' "$n" > "$T/omarchy-bin/omarchy-system-$n"; chmod 755 "$T/omarchy-bin/omarchy-system-$n"
    ln -s "$T/omarchy-bin/omarchy-system-$n" "$T/bin/omarchy-system-$n"
done
BIN=$T/bin
FLAG=$HOME/.local/state/omarchy/indicators/stay-awake
STATE_DIR=$HOME/.local/state/omdroid/complete
REC=$STATE_DIR/stay-awake.ours
EXTF=$HOME/.config/omarchy/extensions/omarchy-menu.jsonc
cp "$EXTF" "$T/ext.orig"

hook() { env "$@" bash "$D/session-start.sh" > "$T/hook.out" 2>&1; }

# --- default run
hook OMDROID_X=1
for n in lock logout reboot shutdown; do
    check "default: omarchy-system-$n is our wrapper" "[ \"\$(readlink $BIN/omarchy-system-$n)\" = $D/bin/omarchy-system-$n ]"
done
check "default: systemctl wrapper and omdroid-session are linked" "[ -L $BIN/systemctl ] && [ -L $BIN/omdroid-session ]"
check "agents: launcher linked without granting execution consent" "[ \"\$(readlink $BIN/omdroid-codex)\" = $D/bin/omdroid-codex ] && [ ! -e $HOME/.config/omdroid/codex-full-access ]"
check "agents: unsupported image reports failure through the session logger" "grep -q '^complete: agents: apply incomplete' $T/hook.log && grep -q '^complete: agents: kept bin/omarchy-agent:.*expected original sha256' $T/hook.out"
check "default: the stay-awake flag is created and recorded as ours" "[ -e $FLAG ] && [ \"\$(cat $REC)\" = created ]"
check "default: the menu block is in the extension" "grep -q 'omdroid:begin' $EXTF"
check "browser: the Chromium flags choose Wayland and text-input v3 by default" "grep -qx -- '--ozone-platform=wayland' $CHROMIUM_FLAGS && grep -qx -- '--enable-wayland-ime' $CHROMIUM_FLAGS && grep -qx -- '--wayland-text-input-version=3' $CHROMIUM_FLAGS && ! grep -q '^--ozone-.*=x11' $CHROMIUM_FLAGS"
check "browser: Wayland keeps the image's non-Vulkan feature" "grep -qx -- '--enable-features=TouchpadOverscrollHistoryNavigation' $CHROMIUM_FLAGS && ! grep -q '^--enable-features=.*Vulkan' $CHROMIUM_FLAGS"
check "browser: Brave's package flags choose Wayland and text input" "grep -qx -- '--ozone-platform=wayland' $BRAVE_FLAGS && grep -qx -- '--enable-wayland-ime' $BRAVE_FLAGS"
cp "$CHROMIUM_FLAGS" "$T/chromium.wayland"
hook OMDROID_X=1
check "second run changes nothing (idempotent)" "[ \"\$(cat $REC)\" = created ] && [ \$(grep -c 'omdroid:begin' $EXTF) = 1 ]"
check "browser: the Wayland flags are idempotent" "cmp -s $CHROMIUM_FLAGS $T/chromium.wayland"
hook OMDROID_CHROMIUM_WAYLAND=0
check "browser: Chromium's X11 opt-out restores its original switches" "grep -qx -- '--ozone-platform=x11' $CHROMIUM_FLAGS && grep -q '^--enable-features=.*Vulkan' $CHROMIUM_FLAGS && ! grep -q '^--ozone-platform=wayland' $CHROMIUM_FLAGS"
hook OMDROID_COMPLETE=0
check "browser: disabling the hook restores the original flags and removes the wrappers" "cmp -s $CHROMIUM_FLAGS $T/chromium.orig && [ ! -e $BRAVE_FLAGS ] && [ ! -e $BIN/brave ] && [ ! -e $BIN/chromium ]"
hook

# --- terminal shim, editor default, banners
check "default: the xdg-terminal-exec shim is linked while no real one exists" "[ \"\$(readlink $BIN/xdg-terminal-exec)\" = $D/bin/xdg-terminal-exec ]"
check "default: the default editor is nano (nvim missing), recorded" "[ \"\$(cat $HOME/.local/state/omarchy/defaults/editor)\" = nano ] && [ \"\$(cat $STATE_DIR/editor.ours)\" = created ]"
check "default: the banner block is in looknfeel.lua, the user's lines untouched" "grep -q 'disable_hyprland_guiutils_check' $LOOK && grep -q 'gaps_in = 3' $LOOK && [ \$(grep -c 'omdroid complete >>>' $LOOK) = 1 ]"
hook OMDROID_X=1
check "second run: one banner block, one record" "[ \$(grep -c 'omdroid complete >>>' $LOOK) = 1 ]"
hook OMDROID_COMPLETE_BANNERS=0
check "BANNERS=0 removes the block and restores looknfeel.lua byte for byte" "cmp -s $LOOK $T/look.orig"
hook OMDROID_COMPLETE_EDITOR=0
hook OMDROID_COMPLETE_TERMINAL=0
check "TERMINAL=0 removes the shim link" "[ ! -e $BIN/xdg-terminal-exec ]"
hook OMDROID_COMPLETE_NVIM=bash
check "nvim installed later: the editor file we created is taken away" "[ ! -e $HOME/.local/state/omarchy/defaults/editor ]"
printf '#!/bin/bash\n: real\n' > "$T/real-xte"; chmod 755 "$T/real-xte"
hook OMDROID_COMPLETE_REAL_XTE=$T/real-xte
check "a real xdg-terminal-exec in the image wins: no shim link" "[ ! -e $BIN/xdg-terminal-exec ]"
printf '#!/bin/bash\nprintf "%s|" "$@" > %s/foot-args\n' '%s' "$T" > "$T/stubs/foot"; chmod 755 "$T/stubs/foot"
terminal_id=$(bash "$D/bin/xdg-terminal-exec" --print-id)
check "the shim reports the default desktop entry without launching foot" '[ "$terminal_id" = foot.desktop ] && [ ! -e "$T/foot-args" ]'
bash "$D/bin/xdg-terminal-exec" --app-id=org.omarchy.terminal --title=Omarchy --dir= -e bash -c 'echo hi'
check "the shim maps app-id, title and the command onto foot (empty --dir ignored)" "[ \"\$(cat $T/foot-args)\" = '--app-id|org.omarchy.terminal|--title|Omarchy|bash|-c|echo hi|' ]"
bash "$D/bin/xdg-terminal-exec" --dir="$T" btop
check "the shim passes --dir and a bare command" "[ \"\$(cat $T/foot-args)\" = '--working-directory|$T|btop|' ]"
hook OMDROID_X=1


# --- switches
hook OMDROID_COMPLETE_AGENTS=0
check "AGENTS=0 removes only our Codex launcher link" "[ ! -L $BIN/omdroid-codex ]"
hook OMDROID_COMPLETE_POWER=0
check "POWER=0: the original links are back and systemctl is gone" "[ \"\$(readlink $BIN/omarchy-system-lock)\" = $T/omarchy-bin/omarchy-system-lock ] && [ ! -e $BIN/systemctl ]"
hook OMDROID_COMPLETE_IDLE=guest
check "IDLE=guest: the flag we created is removed with its record" "[ ! -e $FLAG ] && [ ! -e $REC ]"
hook OMDROID_COMPLETE_MENU=0
check "MENU=0: the block is removed and the file is as it was" "! grep -q 'omdroid:begin' $EXTF && cmp -s $EXTF $T/ext.orig"
hook OMDROID_X=1
hook OMDROID_COMPLETE=0
check "COMPLETE=0: everything is undone" "[ ! -e $FLAG ] && [ ! -e $BIN/systemctl ] && ! grep -q 'omdroid:begin' $EXTF && [ \"\$(readlink $BIN/omarchy-system-reboot)\" = $T/omarchy-bin/omarchy-system-reboot ]"
check "COMPLETE=0: agent launcher is removed" "[ ! -L $BIN/omdroid-codex ]"

# a flag the user already had is theirs: the guest switch must leave it
mkdir -p "$(dirname $FLAG)"; : > "$FLAG"
hook OMDROID_X=1
check "a stay-awake flag that was already there is recorded as preexisting" "[ \"\$(cat $REC)\" = preexisting ]"
hook OMDROID_COMPLETE_IDLE=guest
check "IDLE=guest does not remove a preexisting flag" "[ -e $FLAG ]"
hook OMDROID_COMPLETE=0

# --- the guest request: a fake host takes it
host_loop() { # records what it took into $T/seen
    : > "$T/seen"
    while [ ! -e "$T/stop-host" ]; do
        if [ -e "$OMDROID_HOST_DIR/request" ]; then cat "$OMDROID_HOST_DIR/request" >> "$T/seen"; rm -f "$OMDROID_HOST_DIR/request"; fi
        sleep 0.03
    done
}
host_loop &
HOST=$!
bash "$D/bin/omdroid-session" home; rc=$?
check "home: a host that takes the request gets 'home <epoch>' and the script exits 0" "[ $rc = 0 ] && grep -qE '^home [0-9]+\$' $T/seen"
bash "$D/bin/omdroid-session" lock
check "lock is mapped to home" "[ \$(grep -c '^home ' $T/seen) = 2 ]"
bash "$D/bin/omdroid-session" stop; bash "$D/bin/omdroid-session" restart; bash "$D/bin/omdroid-session" shutdown
check "stop, restart and shutdown are written as such" "grep -q '^stop ' $T/seen && grep -q '^restart ' $T/seen && grep -q '^shutdown ' $T/seen"
check "stop, restart and shutdown end the session through Hyprland's exit dispatcher (3 calls)" "[ \$(grep -c -F 'dispatch hl.dsp.exit()' $T/hyprctl.calls) = 3 ]"
check "... and tell the root broker to end each time, never signal Hyprland while the dispatcher works" "[ \$(grep -c -F '[o]mdroid-rootd' $T/pkill.calls) = 3 ] && ! grep -q -- '-x Hyprland' $T/pkill.calls"
check "home and lock never touch Hyprland or the broker" "[ \$(grep -c . $T/hyprctl.calls) = 3 ] && [ \$(grep -c . $T/pkill.calls) = 3 ]"
HYPRCTL_RC=1 bash "$D/bin/omdroid-session" stop
check "when the exit dispatcher fails the guest falls back to SIGTERM on Hyprland" "grep -q -- '-TERM -x Hyprland' $T/pkill.calls"
OMDROID_SESSION_END=term bash "$D/bin/omdroid-session" stop
check "OMDROID_SESSION_END=term skips the dispatcher" "[ \$(grep -c -- 'dispatch' $T/hyprctl.calls) = 4 ]"
bash "$D/bin/omdroid-session" nonsense 2> /dev/null; rc=$?
check "an unknown action is refused with status 2" "[ $rc = 2 ]"
: > "$T/seen"
bash "$D/bin/systemctl" suspend; bash "$D/bin/systemctl" --no-wall poweroff; bash "$D/bin/systemctl" reboot
check "systemctl suspend, poweroff and reboot become home, shutdown and restart" "[ \"\$(cut -d' ' -f1 $T/seen | tr '\\n' ' ')\" = 'home shutdown restart ' ]"
printf '#!/bin/bash\necho REAL "$@"\n' > "$T/real-systemctl"; chmod 755 "$T/real-systemctl"
out=$(OMDROID_REAL_SYSTEMCTL=$T/real-systemctl bash "$D/bin/systemctl" --user show-environment)
check "any other verb goes to the real systemctl unchanged" "[ \"$out\" = 'REAL --user show-environment' ]"
touch "$T/stop-host"; wait "$HOST" 2> /dev/null

# --- no host answers: the script must say so, not stay quiet
rm -f "$OMDROID_HOST_DIR/request"
pk_before=$(grep -c . "$T/pkill.calls"); hc_before=$(grep -c . "$T/hyprctl.calls")
bash "$D/bin/omdroid-session" stop > /dev/null 2>&1; rc=$?
check "no host: exit 1, a normal-urgency notification that names the cause, and the request file is cleaned up" "[ $rc = 1 ] && grep -q -- '-u normal.*does not answer' $T/notified && [ ! -e $OMDROID_HOST_DIR/request ]"
check "no host: the session is not ended (no extra pkill, no dispatcher call)" "[ \$(grep -c . $T/pkill.calls) = $pk_before ] && [ \$(grep -c . $T/hyprctl.calls) = $hc_before ]"

# --- clipboard bridge: started with the switch on, stopped with it off
printf '#!/bin/bash\nsleep 60\n' > "$T/bridge-stub"; chmod 755 "$T/bridge-stub"
OMDROID_COMPLETE_CLIPBOARD=1 OMDROID_COMPLETE_CLIPBOARD_CMD=$T/bridge-stub \
    bash "$D/session-start.sh" > /dev/null 2>&1
cbpid=$(cat "$HOME/.local/state/omdroid/complete/clipboard.pid" 2> /dev/null)
check "clipboard: the switch on starts the bridge" "grep -q 'clipboard: bridge started' $T/hook.log && [ -n '$cbpid' ]"
check "clipboard: the started process is alive" "kill -0 $cbpid 2> /dev/null"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_CLIPBOARD_CMD=$T/bridge-stub \
    bash "$D/session-start.sh" > /dev/null 2>&1
check "clipboard: the switch off stops it" "grep -q 'clipboard: bridge off' $T/hook.log && [ ! -e $HOME/.local/state/omdroid/complete/clipboard.pid ]"
tries=0; while kill -0 "$cbpid" 2> /dev/null && [ $tries -lt 20 ]; do sleep 0.1; tries=$((tries+1)); done
check "clipboard: the process is gone after the switch off" "! kill -0 $cbpid 2> /dev/null"

# A lost pid file still permits cleanup, but a matching filename or a command
# string mentioning the bridge is not permission to kill another process.
mkdir -p "$T/bridge path" "$T/unrelated"
cbpath="$T/bridge path/omdroid-clipboard.py"
printf 'import time\ntime.sleep(60)\n' > "$cbpath"
cp "$cbpath" "$T/unrelated/omdroid-clipboard.py"
python3 "$cbpath" & orphan_pid=$!
python3 "$T/unrelated/omdroid-clipboard.py" & unrelated_pid=$!
python3 -c 'import time; time.sleep(60)' "$cbpath" & wrapper_pid=$!
printf '%s\n' "$wrapper_pid" > "$HOME/.local/state/omdroid/complete/clipboard.pid"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_CLIPBOARD_CMD="$cbpath" \
    bash "$D/session-start.sh" > /dev/null 2>&1
tries=0; while kill -0 "$orphan_pid" 2>/dev/null && [ "$tries" -lt 20 ]; do sleep 0.1; tries=$((tries+1)); done
check "clipboard: orphan script with spaces in its path is stopped" "! kill -0 $orphan_pid 2>/dev/null"
check "clipboard: same filename in another directory stays alive" "kill -0 $unrelated_pid 2>/dev/null"
check "clipboard: reused pid mentioning the script stays alive" "kill -0 $wrapper_pid 2>/dev/null"
kill "$orphan_pid" "$unrelated_pid" "$wrapper_pid" 2>/dev/null || true
wait "$orphan_pid" "$unrelated_pid" "$wrapper_pid" 2>/dev/null || true

# --- browsers: one launcher, linked for each family member the image has
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=1 OMDROID_COMPLETE_USRBIN=$T/usrbin bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: the switch on links an installed browser to the launcher" "[ \"\$(readlink $T/bin/brave)\" = \"$D/bin/chromium-proot\" ] && [ -x $D/bin/chromium-proot ]"
check "browser: the second family member shares that launcher" "[ \"\$(readlink $T/bin/chromium)\" = \"$D/bin/chromium-proot\" ]"
check "browser: a browser the image lacks is not linked" "[ ! -e $T/bin/vivaldi-stable ]"
check "browser: an entry that names its binary by full path gets a copy that does not" "grep -qx 'Exec=chromium %U' $T/apps/chromium.desktop && grep -qx 'Exec=chromium' $T/apps/chromium.desktop && ! grep -q '^Exec=/usr/bin/' $T/apps/chromium.desktop"
check "browser: the copy keeps every other line of the entry" "[ \"\$(grep -v '^Exec=' $T/apps/chromium.desktop | sed '\$d')\" = \"\$(grep -v '^Exec=' $T/apps-src/chromium.desktop)\" ]"
check "browser: an entry that already names it bare gets no copy" "[ ! -e $T/apps/brave.desktop ]"
# A read of the source entry that fails keeps the good copy: a sed that fails on that one
# file stands in for the entry vanishing between the check and the read.
mkdir -p "$T/failsed"
printf '#!/bin/bash\nfor a; do case "$a" in */apps-src/chromium.desktop) exit 2 ;; esac; done\nexec %s "$@"\n' "$(command -v sed)" > "$T/failsed/sed"
chmod 755 "$T/failsed/sed"
PATH=$T/failsed:$PATH OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=1 bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: a failed read of the source entry keeps the previous copy" "grep -qx 'Exec=chromium %U' $T/apps/chromium.desktop && grep -qx '\[Desktop Entry\]' $T/apps/chromium.desktop && [ ! -e $T/apps/chromium.desktop.new ]"

# The launcher runs through the links the hook made. Only Chromium's flags request Vulkan.
SANDBOX_OFF="--no-sandbox --disable-dev-shm-usage --password-store=basic"
WAYLAND="$SANDBOX_OFF --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3"
SOFTWARE_GL="--use-angle=gles --disable-gpu-compositing"
run() { "$@" | tr '\n' ' ' | sed 's/ $//'; }   # the arguments the fake browser received, on one line
check "launcher: KGSL and the X11 opt-out keep the original graphics flags" "[ \"\$(OMDROID_GPU=kgsl OMDROID_CHROMIUM_WAYLAND=0 run $T/bin/chromium https://a.test)\" = \"$SANDBOX_OFF https://a.test\" ]"
check "launcher: a launch with no GPU mode still uses Wayland" "[ \"\$(run $T/bin/chromium https://a.test)\" = \"$WAYLAND https://a.test\" ]"
for mode in software mali kgsl; do
    check "launcher: $mode uses GLES and software compositing for Chromium on Wayland" "[ \"\$(OMDROID_GPU=$mode run $T/bin/chromium https://a.test)\" = \"$WAYLAND $SOFTWARE_GL https://a.test\" ]"
done
check "launcher: forwards the web app URL and keeps the caller's switches last" "[ \"\$(OMDROID_GPU=mali run $T/bin/chromium --use-angle=swiftshader --app=https://a.test)\" = \"$WAYLAND $SOFTWARE_GL --use-angle=swiftshader --app=https://a.test\" ]"
check "launcher: Brave uses Wayland with its default GL switches" "[ \"\$(OMDROID_GPU=mali run $T/bin/brave https://a.test)\" = \"$WAYLAND https://a.test\" ]"
printf '%s\n' '--use-angle=vulkan' > "$T/etc/brave-flags.conf"; printf '%s\n' '--use-angle=gl' > "$HOME/.config/brave-flags.conf"
check "launcher: the last --use-angle of the flags files decides, as it does for the browser" "[ \"\$(OMDROID_GPU=software run $T/bin/brave)\" = \"$WAYLAND\" ]"

# A desktop entry somebody else put in the override directory is neither replaced nor removed.
printf '[Desktop Entry]\nName=Mine\nExec=/opt/mine\n' > "$T/apps/chromium.desktop"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=1 bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: an entry this hook did not write is not replaced" "grep -qx 'Exec=/opt/mine' $T/apps/chromium.desktop"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=0 bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: nor removed by the switch off" "grep -qx 'Exec=/opt/mine' $T/apps/chromium.desktop"
rm -f "$T/apps/chromium.desktop"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=1 bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: the copy comes back once that entry is gone" "grep -qx 'Exec=chromium %U' $T/apps/chromium.desktop"
OMDROID_COMPLETE_CLIPBOARD=0 OMDROID_COMPLETE_BROWSER=0 OMDROID_COMPLETE_USRBIN=$T/usrbin bash "$D/session-start.sh" > /dev/null 2>&1
check "browser: the switch off removes the links" "[ ! -e $T/bin/brave ] && [ ! -e $T/bin/chromium ]"
check "browser: the switch off removes the entry copy" "[ ! -e $T/apps/chromium.desktop ]"

# The pinned image sets DISPLAY again in Lua, after the session unsets it.
# Preserve the rest of the user's config while removing that one image line.
UI_ROOT=$T/ui
UI_CONFIG=$UI_ROOT/home/omarchy/.config
mkdir -p "$UI_CONFIG/hypr" "$UI_CONFIG/omdroid"
printf '%s\n' desktop > "$UI_CONFIG/omdroid/ui"
cp "$T/look.orig" "$UI_CONFIG/hypr/looknfeel.lua"
printf '%s\n' 'hl.env("DISPLAY", ":0")' >> "$UI_CONFIG/hypr/looknfeel.lua"
OMDROID_ROOT=$UI_ROOT bash "$D/../omdroid-ui.sh" > "$T/ui.log" 2>&1
check "display: the legacy Xlorie assignment is removed from the desktop config" "cmp -s $T/look.orig $UI_CONFIG/hypr/looknfeel.lua"

# --- chromium flags: the proot sandbox flags reach the desktop-entry launch path too
# Arch's chromium.desktop runs /usr/bin/chromium by absolute path, so the launcher linked in
# /usr/local/bin never sees that launch. The user's flags file is the channel that does, and
# Brave's script already writes the same pair for the same reason.
unset XDG_CONFIG_HOME
CF=$HOME/.config/chromium-flags.conf
printf '%s\n' '--ozone-platform=x11' > "$CF"
python3 "$D/omdroid-chromium-flags.py" apply > /dev/null 2>&1
check "chromium flags: the proot sandbox flags are written" "grep -qx -- '--no-sandbox' $CF && grep -qx -- '--disable-dev-shm-usage' $CF && grep -qx -- '--password-store=basic' $CF"
check "chromium flags: the image's own lines survive" "grep -qx -- '--ozone-platform=x11' $CF"
python3 "$D/omdroid-chromium-flags.py" apply > /dev/null 2>&1
check "chromium flags: a second apply adds nothing" "[ \$(grep -c -- '--no-sandbox' $CF) = 1 ]"
python3 "$D/omdroid-chromium-flags.py" remove > /dev/null 2>&1
check "chromium flags: remove takes back only our block" "! grep -q -- '--no-sandbox' $CF && grep -qx -- '--ozone-platform=x11' $CF"

rm -rf "$T"
[ $fail = 0 ] && echo "all passed" || echo FAILED
exit $fail
