#!/usr/bin/env python3
"""Render the README and marketplace images from the panel's real UI.

tools/preview/shell.qml puts the plugin's bar widget on a made-up desktop (a
stock theme's wallpaper under a stand-in for the Omarchy bar) and opens its
panel, expanded, as a click on the icon does. The panel talks to a fake
hyprmoncfg daemon served here on a private socket, with two fictional
displays and four saved profiles. It never reaches hyprmoncfgd, Hyprland's
IPC or this computer's monitors: the runtime directory is private, and the
commands the panel probes (hyprmoncfg, systemctl, pacman, hyprctl, omarchy,
brightness and text size) are stand-ins. Each run uses a stock Omarchy
theme, generated with Omarchy's own templates into a throwaway HOME, so the
images never show the theme in use here; fonts still come from ~/.config.

Quickshell is scaled to draw at exactly 2x device pixels and the windows
are grabbed directly, so nothing is resampled. It needs a running Wayland
session, since the desktop is a layer-shell surface: it is on screen for a
few seconds, and neither it nor the panel takes the keyboard.

    preview.png        the bar on a desktop, with the panel open on Layout.
                       The marketplace card shows only a band from the
                       middle, about 2.7 times as wide as it is tall, so the
                       bar and the canvas sit in that band, below a title.
    preview-pages.png  the Workspaces and Profiles pages side by side.

    screenshots/       individual panel captures, including compact and light.

    tools/render-preview.py [--only hero|pages|screenshots]... [--keep DIR]
"""

import argparse
import copy
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent.parent
OMARCHY = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy"))
SHELL = OMARCHY / "shell"
THEMES = OMARCHY / "themes"

THEME, WALLPAPER = "matte-black", "0-ship-at-sea.jpg"
SCALE = 2
TITLE = "hyprmoncfg"
TAGLINE = "Arrange your displays on a canvas, and the right layout comes back on every hotplug."

# The fake daemon is the one tests/panel-open.py serves.
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("panel_open", ROOT / "tests/panel-open.py")
panel_open = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(panel_open)


# Keep the 16" laptop to the right of the 32" 4K monitor, bottom edges aligned.

def display(name, make, model, serial, mode, x, y, scale, physical, internal=False, transform=0,
            focused=False, modes=(), scales=(1, 1.25, 1.5, 1.6, 2)):
    width, height, refresh = mode
    key = "|".join(part.lower() for part in (make, model, serial))
    return {
        "name": name, "make": make, "model": model, "serial": serial, "key": key,
        "description": " ".join((make, model, serial)), "width": width, "height": height,
        "refresh": refresh, "x": x, "y": y, "scale": scale, "transform": transform,
        "physical": physical, "internal": internal, "focused": focused,
        "modes": [mode] + list(modes), "scales": list(scales),
    }


LAPTOP = display("eDP-1", "Kite", "K4", "K4-20417", (2560, 1600, 120.0), 2560, 640, 2,
                 (345, 215), internal=True, modes=[(2560, 1600, 60.0), (1920, 1200, 60.0)])
STUDIO = display("DP-3", "Aster", "Studio 32U", "AS32U-7731", (3840, 2160, 144.0), 0, 0, 1.5,
                 (710, 400), focused=True, modes=[(3840, 2160, 120.0), (3840, 2160, 60.0), (2560, 1440, 144.0)])
DESK = [STUDIO, LAPTOP]


def fmt_mode(mode):
    return "%dx%d@%.2fHz" % mode


def logical(item):
    w, h = round(item["width"] / item["scale"]), round(item["height"] / item["scale"])
    return (h, w) if item["transform"] % 2 else (w, h)


def output(item, **changes):
    entry = {
        "key": item["key"], "match_key": item["key"], "name": item["name"],
        "description": item["description"], "make": item["make"], "model": item["model"],
        "serial": item["serial"], "mode": fmt_mode(item["modes"][0]), "width": item["width"],
        "height": item["height"], "refresh": item["refresh"], "x": item["x"], "y": item["y"],
        "scale": item["scale"], "transform": item["transform"], "enabled": True, "vrr": 0,
        "sdr_brightness": 1, "sdr_saturation": 1, "sdr_min_luminance": 0.2, "sdr_max_luminance": 80,
        "min_luminance": 0,
    }
    entry.update(changes)
    return entry


def plan_for(items, size=3):
    plan = []
    for index, item in enumerate(items):
        plan.append({"output_key": item["key"], "output_name": item["name"],
                     "workspaces": [str(index * size + n) for n in range(1, size + 1)]})
    return plan


def profile(name, outputs, order, updated, exec_=""):
    plan = plan_for(order)
    rules = [{"workspace": w, "output_key": row["output_key"], "output_name": row["output_name"]}
             for row in plan for w in row["workspaces"]]
    return {
        "name": name, "created_at": "2026-09-14T09:00:00Z", "updated_at": updated,
        "outputs": outputs, "exec": exec_,
        "workspaces": {"enabled": True, "strategy": "sequential", "max_workspaces": len(order) * 3, "group_size": 3,
                       "monitor_order": [item["key"] for item in order], "rules": rules},
    }


def documents():
    """Status and editor_state results shaped like hyprmoncfg 1.30's."""
    desk = profile("Desk", [output(item) for item in DESK], DESK, "2026-11-28T18:40:00Z",
                   exec_="notify-send 'Desk layout ready'")
    laptop = profile("Laptop only", [output(LAPTOP, x=0, y=0), output(STUDIO, enabled=False)],
                     [LAPTOP], "2026-11-20T08:15:00Z")
    monitor = profile("Monitor only", [output(STUDIO), output(LAPTOP, enabled=False)],
                     [STUDIO], "2026-10-30T21:05:00Z")
    projector = display("HDMI-A-1", "Vireo", "VP-4K Projector", "VP4K-1182", (3840, 2160, 60.0), 1440, 0, 2, (0, 0))
    meeting = profile("Meeting room", [output(LAPTOP, x=0, y=0), output(projector, x=0, y=-1080)],
                      [LAPTOP, projector], "2026-10-02T13:30:00Z")
    profiles = [desk, laptop, monitor, meeting]

    summaries, displays = [], []
    for item in DESK:
        width, height = logical(item)
        summaries.append(dict(output(item), refresh_rate=item["refresh"], logical_width=width,
                              logical_height=height, internal=item["internal"], focused=item["focused"],
                              enabled=True, usable=True, health="usable"))
        displays.append({
            "key": item["key"], "focused": item["focused"], "internal": item["internal"], "dpms": True,
            "physical_width": item["physical"][0], "physical_height": item["physical"][1],
            "workspace": "1" if item is STUDIO else "4",
            "available_modes": [fmt_mode(mode) for mode in item["modes"]],
            "scale_options": item["scales"], "rotation_auto_supported": False,
        })

    connected = {item["key"] for item in DESK}

    def summary(entry, score, active=False):
        outputs = entry["outputs"]
        on = [o for o in outputs if o["enabled"]]
        return {"name": entry["name"], "output_count": len(outputs), "enabled_outputs": len(on),
                "connected_outputs": sum(o["key"] in connected for o in outputs),
                "connected_enabled_outputs": sum(o["key"] in connected for o in on),
                "exact_display_match": all(o["key"] in connected for o in outputs) and len(outputs) == len(DESK),
                "match_score": score, "match_reasons": [], "updated_at": entry["updated_at"],
                "active": active, "recommended": active}

    plan = plan_for(DESK)
    status = {
        "monitor_set_hash": "fixture", "schema_version": 1, "version": "1.30.0",
        "daemon": {"running": True, "rename_supported": True},
        "active_profile": {"name": "Desk"}, "recommended_profile": {"name": "Desk", "score": 100},
        "profiles": [summary(desk, 100, True), summary(laptop, 72), summary(monitor, 64), summary(meeting, 31)],
        "monitors": summaries, "workspace_plan": plan,
        "per_display_workspaces": {"block_size": 10, "slots": 10, "delegate": "omarchy", "blocks": []},
        "rotation": {"calibration_supported": False, "sensor_upright": 0, "available": False,
                     "quarters": 0, "locked": False},
    }
    editor = {
        "monitor_set_hash": "fixture", "workspace_persistence_supported": True,
        "workspace_strategies": ["manual", "sequential", "interleave", "per_display"],
        "workspace_per_display_delegate": "omarchy", "vrr_modes": [0, 1, 2],
        "profile": copy.deepcopy(desk), "profiles": copy.deepcopy(profiles), "displays": displays,
        "workspace_plan": plan, "profile_workspace_plans": {p["name"]: plan_for(
            [d for d in DESK + [projector] if any(o["key"] == d["key"] and o["enabled"] for o in p["outputs"])])
            for p in profiles},
        "source_profile": "Desk", "suggested_profile": "Desk",
    }
    return status, editor


# The commands the panel probes, answered as on a machine with hyprmoncfg
# running and the workspace picker in the bar.
FAKE_TOOLS = dict(panel_open.FAKE_TOOLS, omarchy=(
    'if [ "$1 $2" = "plugin list" ]; then '
    'echo \'[{"id":"crmne.hyprmoncfg","enabled":true},{"id":"crmne.hyprmoncfg-workspaces","enabled":true}]\'; '
    'else exit 1; fi'))


# ---- The harness.

def monitor_scale():
    monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
    focused = next((m for m in monitors if m.get("focused")), monitors[0])
    return focused["name"], float(focused["scale"])


def theme_colors(theme):
    colors = {}
    for line in (THEMES / theme / "colors.toml").read_text().splitlines():
        m = re.match(r'\s*([a-z_]+)\s*=\s*"(#[0-9A-Fa-f]{6})"', line)
        if m:
            colors[m.group(1)] = m.group(2)
    return colors


def fake_home(work, theme):
    """A HOME whose current theme is a stock one, rendered from templates."""
    home = Path(tempfile.mkdtemp(prefix=f"home-{theme}.", dir=work))
    state = home / ".local/state/omarchy/current"
    (state / "next-theme").mkdir(parents=True)
    (home / ".config").symlink_to(Path.home() / ".config")
    (home / ".local/share").symlink_to(Path.home() / ".local/share")
    for name in ("colors.toml", "shell.toml"):
        if (THEMES / theme / name).exists():
            shutil.copy(THEMES / theme / name, state / "next-theme" / name)
    subprocess.run([str(OMARCHY / "bin/omarchy-theme-set-templates")], check=True,
                   env=dict(os.environ, HOME=str(home), OMARCHY_PATH=str(OMARCHY)))
    if (THEMES / theme / "shell.toml").exists():
        shutil.copy(THEMES / theme / "shell.toml", state / "next-theme/shell.toml")
    (state / "next-theme").rename(state / "theme")
    return home


def quiet_ui(source, target):
    """The shell's Ui, with the panel's layer never taking the keyboard.

    The real panel primes exclusive keyboard focus when it opens. Here it is
    opened by the harness on a live desktop, so it must leave the keyboard
    where it is, and must not put click-catching layers on other outputs.
    Nothing the panel draws changes."""
    shutil.copytree(source, target)
    path = target / "KeyboardPanel.qml"
    text = path.read_text()
    edits = [
        (r"WlrLayershell\.keyboardFocus: open && !yielding(\n\s+[?:][^\n]*)*",
         "WlrLayershell.keyboardFocus: WlrKeyboardFocus.None"),
        (r"model: root\.open && !root\.yielding \? Quickshell\.screens : \[\]", "model: []"),
    ]
    for pattern, replacement in edits:
        text, count = re.subn(pattern, replacement, text)
        if count == 0:
            sys.exit("KeyboardPanel.qml changed; update quiet_ui for " + pattern)
    path.write_text(text)


def run(work, shots, wallpaper=None, theme=THEME):
    """Runs the harness once; returns its output directory and geometries."""
    home = fake_home(work, theme)
    cfg = Path(tempfile.mkdtemp(prefix=f"cfg-{theme}.", dir=work))
    runtime, tools = cfg / "runtime", cfg / "bin"
    runtime.mkdir(mode=0o700)
    tools.mkdir()
    (cfg / "Commons").symlink_to(SHELL.resolve() / "Commons")
    quiet_ui(SHELL.resolve() / "Ui", cfg / "Ui")
    (cfg / "plugin").symlink_to(ROOT)
    (cfg / "shell.qml").write_text((ROOT / "tools/preview/shell.qml").read_text())
    for name, body in FAKE_TOOLS.items():
        tool = tools / name
        tool.write_text("#!/bin/sh\n" + body + "\n")
        tool.chmod(0o755)
    out = cfg / "out"
    out.mkdir()

    screen, monitor = monitor_scale()
    wayland = os.environ.get("WAYLAND_DISPLAY", "wayland-1")
    if not wayland.startswith("/"):
        wayland = os.path.join(os.environ["XDG_RUNTIME_DIR"], wayland)
    env = {key: value for key, value in os.environ.items()
           if key not in ("HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY")}
    env.update({
        "HOME": str(home), "XDG_RUNTIME_DIR": str(runtime), "WAYLAND_DISPLAY": wayland,
        "QT_QPA_PLATFORM": "wayland",
        "PATH": str(tools) + ":" + os.environ.get("PATH", "/usr/bin"),
        "HYPRMONCFG_PREVIEW_OUT": str(out), "HYPRMONCFG_PREVIEW_SHOTS": ",".join(shots),
        "HYPRMONCFG_PREVIEW_WALLPAPER": str(wallpaper or ""), "HYPRMONCFG_PREVIEW_SCREEN": screen,
        "QT_SCALE_FACTOR": f"{SCALE / monitor:.6f}",
    })
    status, editor = documents()
    daemon = panel_open.FakeDaemon(runtime / "hyprmoncfgd.sock", status, editor)
    daemon.start()
    try:
        log = subprocess.run(["timeout", "90s", "quickshell", "-p", str(cfg), "--no-color"],
                             env=env, capture_output=True, text=True)
    finally:
        daemon.stop()
    text = log.stdout + log.stderr
    # A script error in the plugin is a bug even when an image comes out.
    errors = [line for line in text.splitlines()
              if re.search(r"TypeError|ReferenceError|SyntaxError|is not a function|is not defined"
                           r"|not attached to a window|Unable to assign|HYPRMONCFG-PREVIEW-", line)]
    if errors:
        sys.exit("QML errors while rendering:\n" + "\n".join(errors))
    geometry = {}
    for line in text.splitlines():
        if "HYPRMONCFG-GEOMETRY " in line:
            data = json.loads(line.split("HYPRMONCFG-GEOMETRY ", 1)[1])
            geometry[data["name"]] = data
    for shot in shots:
        kind, page = shot.split(":")
        if not (out / f"{kind}-{page}.png").exists():
            sys.exit(f"missing {kind}-{page}.png\n{text}")
    return out, geometry


# ---- Composition.

def font(size, weight="Regular"):
    for family in (f"IBM Plex Sans:style={weight}", f"sans:style={weight}"):
        path = subprocess.check_output(["fc-match", "-f", "%{file}", family], text=True)
        if path:
            return ImageFont.truetype(path, size)


def rgb(hex_):
    return tuple(int(hex_[i:i + 2], 16) for i in (1, 3, 5))


def rounded(image, radius, corners=(True, True, True, True)):
    """Rounds the chosen corners: top left, top right, bottom left, bottom right."""
    w, h = image.size
    big = 4  # drawn large and scaled down, for a smooth edge
    mask = Image.new("L", (w * big, h * big), 255)
    draw = ImageDraw.Draw(mask)
    r = radius * big
    spots = ((0, 0), (w * big - r, 0), (0, h * big - r), (w * big - r, h * big - r))
    for on, (x, y), (cx, cy) in zip(corners, spots, ((r, r), (0, r), (r, 0), (0, 0))):
        if on:
            draw.rectangle((x, y, x + r, y + r), fill=0)
            draw.ellipse((x + cx - r, y + cy - r, x + cx + r, y + cy + r), fill=255)
    image = image.convert("RGBA")
    image.putalpha(mask.resize((w, h), Image.LANCZOS))
    return image


def shadow(canvas, box, radius, blur, opacity):
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).rounded_rectangle(box, radius, fill=(0, 0, 0, int(255 * opacity)))
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))


def backdrop(wallpaper, colors, W, H):
    """The wallpaper, cover-cropped, blurred and sunk toward the background."""
    canvas = Image.open(wallpaper).convert("RGB")
    scale = max(W / canvas.width, H / canvas.height)
    canvas = canvas.resize((round(canvas.width * scale), round(canvas.height * scale)), Image.LANCZOS)
    left, top = (canvas.width - W) // 2, (canvas.height - H) // 2
    canvas = canvas.crop((left, top, left + W, top + H)).filter(ImageFilter.GaussianBlur(40))
    return Image.blend(canvas, Image.new("RGB", (W, H), rgb(colors["background"])), 0.72).convert("RGBA")


def hero(work):
    """The bar on a desktop, the panel open on Layout beneath it, under a title."""
    wallpaper = THEMES / THEME / "backgrounds" / WALLPAPER
    out, geometry = run(work, ["desktop:layout"], wallpaper)
    g = geometry["desktop-layout"]
    s = SCALE
    desk = Image.open(out / "desktop-layout.png").convert("RGBA")
    card = Image.open(out / "desktop-layout-card.png").convert("RGBA")
    desk.alpha_composite(card, (round(g["card"]["x"] * s), round(g["card"]["y"] * s)))

    W, H, left, top = 2560, 1600, 180, 320
    colors = theme_colors(THEME)
    canvas = backdrop(wallpaper, colors, W, H)

    # The screen's top right corner: the right part of the bar and the panel.
    view = desk.crop((desk.width - (W - left), 0, desk.width, H - top))
    view = rounded(view, 30, (True, False, False, False))
    shadow(canvas, (left, top, W + 60, H + 60), 30, 36, 0.55)
    canvas.alpha_composite(view, (left, top))

    draw = ImageDraw.Draw(canvas)
    draw.text((left, 86), TITLE, font=font(92, "SemiBold"), fill=rgb(colors["foreground"]))
    draw.text((left + 4, 204), TAGLINE, font=font(40), fill=rgb(colors["foreground"]) + (170,))
    return canvas.convert("RGB")


def pages(work):
    """The Workspaces and Profiles pages side by side."""
    names = ["workspaces", "profiles"]
    out, _ = run(work, [f"card:{p}" for p in names])
    cards = [Image.open(out / f"card-{p}.png").convert("RGBA") for p in names]
    colors = theme_colors(THEME)
    pad, gap, head = 110, 70, 230
    W = pad * 2 + sum(c.width for c in cards) + gap * (len(cards) - 1)
    H = head + max(c.height for c in cards) + pad
    canvas = Image.new("RGBA", (W, H), tuple(max(0, c - 4) for c in rgb(colors["background"])) + (255,))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 86), "Plan which workspaces open on each display, and keep a saved profile for every desk.",
              font=font(46), fill=rgb(colors["foreground"]) + (210,))
    x = pad
    for c in cards:
        shadow(canvas, (x, head, x + c.width, head + c.height), 24, 30, 0.5)
        canvas.alpha_composite(c, (x, head))
        x += c.width + gap
    return canvas.convert("RGB")


def screenshots(work):
    out, _ = run(work, ["card:layout", "card:profiles", "card:workspaces", "compact:layout"])
    for page in ("layout", "profiles", "workspaces"):
        shutil.copyfile(out / f"card-{page}.png", ROOT / f"screenshots/{page}.png")
    shutil.copyfile(out / "compact-layout.png", ROOT / "screenshots/compact.png")
    light, _ = run(work, ["card:layout"], theme="rose-pine")
    shutil.copyfile(light / "card-layout.png", ROOT / "screenshots/layout-light.png")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", help="keep the work directory here")
    parser.add_argument("--only", choices=["hero", "pages", "screenshots"], action="append")
    args = parser.parse_args()
    work = Path(tempfile.mkdtemp(prefix="hyprmoncfg-preview."))
    try:
        jobs = {"hero": ("preview.png", hero), "pages": ("preview-pages.png", pages)}
        for key in args.only or [*jobs, "screenshots"]:
            if key == "screenshots":
                screenshots(work)
                continue
            name, make = jobs[key]
            image = make(work)
            image.save(ROOT / name, optimize=True)
            print(f"{name}: {image.width}x{image.height}")
    finally:
        if args.keep:
            shutil.copytree(work, args.keep, dirs_exist_ok=True, symlinks=True,
                            ignore=shutil.ignore_patterns("*.sock"))
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
