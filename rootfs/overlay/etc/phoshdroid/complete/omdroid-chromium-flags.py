#!/usr/bin/env python3
"""Make the image's Chromium a text-input client, from the user's own flags file.

Chromium only speaks the compositor's text-input protocol (`zwp_text_input_v3`) as a Wayland
client started with `--enable-wayland-ime`; that is the signal the session's sensor turns into
the `omdroid-text-focus` record the host reads (docs/omarchy/ime-text-focus-host.md).

Where the flags go. The image's `/usr/bin/chromium` is Arch's Chromium launcher (a compiled
launcher, not the shell wrapper): `--help` lists the files it reads and in which order —
`/etc/chromium-flags.conf`, then `$XDG_CONFIG_HOME/chromium-flags.conf` (or
`$HOME/.config/chromium-flags.conf`). The desktop entry runs an absolute
`Exec=/usr/bin/chromium %U`, which `/usr/local/bin/chromium` (our `chromium-proot` link) cannot
shadow, so the user's flags file is the one place that reaches every launch path — dock, menu,
`omarchy-launch-browser` and a terminal alike.

With `--wayland`, park the image's X11 switches and its Vulkan feature list. The image's
Chromium rejects Vulkan on Wayland. Keep its unrelated touchpad feature enabled.

Usage: omdroid-chromium-flags.py apply [--wayland] | remove | show
Every mode is idempotent and only ever touches its own marked lines. The file is written as
text, so it ends with a newline even where the image's copy did not — the launcher splits on
whitespace, and a missing final newline is not part of what it reads.
"""

import argparse
import os
import pathlib
import sys

BEGIN = "# >>> omdroid: text focus drives the Android keyboard (ime-text-focus-host.md)"
END = "# <<< omdroid"

# Match whole lines so other browser settings remain intact.
IMAGE_FEATURES = "--enable-features=TouchpadOverscrollHistoryNavigation,Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
WAYLAND_CONFLICTS = ("--ozone-platform=x11", "--ozone-platform-hint=x11", IMAGE_FEATURES)
PARKED = "# omdroid parked: "


def flags_path() -> pathlib.Path:
    home = os.environ.get("HOME") or str(pathlib.Path.home())
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
    return pathlib.Path(config) / "chromium-flags.conf"


def block(wayland: bool, image_features: bool = False) -> list[str]:
    lines = [
        BEGIN,
        "# Chromium reaches the compositor's text-input protocol only this way.",
        "--enable-wayland-ime",
        # Under proot no Chromium-family browser can sandbox itself: the helper must be
        # root-owned mode 4755 and the zygote needs user namespaces, neither of which exists
        # here. `/usr/local/bin/chromium` carries these flags, but a desktop entry runs
        # `Exec=/usr/bin/chromium` by absolute path and cannot be shadowed from that link —
        # the same reason setup.sh gives for Brave, whose flags script already writes them.
        # This file is the one channel that reaches every launch path.
        "--no-sandbox",
        "--disable-dev-shm-usage",
        "--password-store=basic",
    ]
    if wayland:
        lines.extend(("--ozone-platform=wayland", "--wayland-text-input-version=3"))
    if image_features:
        lines.append("--enable-features=TouchpadOverscrollHistoryNavigation")
    lines.append(END)
    return lines


def strip_block(lines: list[str]) -> list[str]:
    out: list[str] = []
    inside = False
    for line in lines:
        if line.strip() == BEGIN:
            inside = True
            continue
        if inside and line.strip() == END:
            inside = False
            continue
        if not inside:
            out.append(line)
    return out


def unpark(lines: list[str]) -> list[str]:
    return [line[len(PARKED):] if line.startswith(PARKED) else line for line in lines]


def park(lines: list[str]) -> list[str]:
    return [PARKED + line if line.strip() in WAYLAND_CONFLICTS else line for line in lines]


def trailing(text: str) -> str:
    """The text as it should end: one newline and no blank run before it."""
    stripped = text.rstrip("\n")
    return stripped + "\n" if stripped.strip() else ""


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Chromium text-input flags for the guest session")
    parser.add_argument("mode", choices=("apply", "remove", "show"))
    parser.add_argument("--wayland", action="store_true", help="also move the ozone platform to wayland")
    args = parser.parse_args(argv)

    path = flags_path()
    original = path.read_text() if path.is_file() else ""

    lines = unpark(strip_block(original.splitlines()))

    if args.mode == "show":
        print("\n".join(block(args.wayland)))
        return 0

    if args.mode == "apply":
        image_features = False
        if args.wayland:
            feature_flags = [line.strip() for line in lines if line.strip().startswith("--enable-features=")]
            image_features = bool(feature_flags and feature_flags[-1] == IMAGE_FEATURES)
            lines = park(lines)
        lines += block(args.wayland, image_features)

    text = trailing("\n".join(lines)) if lines else ""
    if text == original:
        print(f"chromium-flags: unchanged ({path})")
        return 0

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    what = "applied" if args.mode == "apply" else "removed"
    extra = " (ozone platform moved to wayland)" if args.mode == "apply" and args.wayland else ""
    print(f"chromium-flags: {what}{extra} in {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
