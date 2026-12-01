#!/usr/bin/env python3
"""Open the real panel against a fake daemon and fail if the shell stops answering.

Run with python3 tests/panel-open.py [path/to/omarchy/shell] (requires quickshell
and an Omarchy shell). Uses an isolated offscreen shell, a private runtime
directory, and stand-ins for hyprmoncfg, systemctl and the other commands the
panel probes, so it never contacts hyprmoncfgd, Hyprland or the running shell.

Each scenario serves one monitor set and opens the panel on one screen. The
shell logs a heartbeat from a timer; a binding or layout loop starves the event
loop, the heartbeat stops, and the scenario fails instead of spinning forever
(crmne/hyprmoncfg#133, crmne/omarchy-hyprmoncfg#50).
"""

import copy
import json
import os
from pathlib import Path
import selectors
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import re
import unittest

ROOT = Path(__file__).resolve().parent.parent
SHELL = Path(sys.argv[1] if len(sys.argv) > 1 else
             os.environ.get("OMARCHY_PATH", "/usr/share/omarchy") + "/shell")
# A starved event loop stops the heartbeat; ordinary startup never pauses this long.
STALL_SECONDS = 6
SETTLE_SECONDS = 3


def monitor(name, make, model, serial, mode, x, y, scale, key, focused=False):
    width, height, refresh = mode
    return {
        "name": name, "make": make, "model": model, "serial": serial,
        "description": " ".join(part for part in (make, model, serial) if part),
        "key": key, "x": x, "y": y, "scale": scale, "width": width, "height": height,
        "refresh": refresh, "focused": focused,
    }


SAMSUNG = ("Samsung Electric Company", "LS49AG95", "HNTT600080")
TWIN = ("Invalid Vendor Codename - RTK", "Wimaxit FHD", "demoset-1")
TWIN_KEY = "invalid vendor codename - rtk|wimaxit fhd|demoset-1"
SAMSUNG_KEY = "samsung electric company|ls49ag95|hntt600080"


def twins(twin_keys):
    """The reporter's desk: a 5120x1440 at 1.6 (900 logical px tall) above two identical portables."""
    return [
        monitor("DP-3", *SAMSUNG, (5120, 1440, 239.76), -1480, 0, 1.6, SAMSUNG_KEY, focused=True),
        monitor("HDMI-A-6", *TWIN, (1920, 1080, 60.0), -1826, 900, 1.0, twin_keys[0]),
        monitor("HDMI-A-7", *TWIN, (1920, 1080, 60.0), 94, 900, 1.0, twin_keys[1]),
    ]


def fmt_mode(width, height, refresh):
    return "%dx%d@%.2fHz" % (width, height, refresh)


def documents(monitors):
    """Status and editor_state results shaped like hyprmoncfg 1.30's."""
    def match_key(item):
        return "|".join(part.lower() for part in (item["make"], item["model"], item["serial"]) if part)

    outputs, summaries, displays, plan = [], [], [], []
    for index, item in enumerate(monitors):
        mode = fmt_mode(item["width"], item["height"], item["refresh"])
        common = {
            "key": item["key"], "match_key": match_key(item), "name": item["name"],
            "description": item["description"], "make": item["make"], "model": item["model"],
            "serial": item["serial"], "mode": mode, "width": item["width"], "height": item["height"],
            "x": item["x"], "y": item["y"], "scale": item["scale"], "transform": 0,
        }
        outputs.append(dict(common, enabled=True, refresh=item["refresh"], vrr=0, sdr_brightness=1,
                            sdr_saturation=1, sdr_min_luminance=0.2, sdr_max_luminance=80, min_luminance=0))
        summaries.append(dict(common, refresh_rate=item["refresh"],
                              logical_width=round(item["width"] / item["scale"]),
                              logical_height=round(item["height"] / item["scale"]),
                              internal=False, focused=item["focused"], enabled=True, usable=True,
                              health="usable"))
        displays.append({
            "key": item["key"], "focused": item["focused"], "internal": False, "dpms": True,
            "physical_width": 1190 if index == 0 else 340, "physical_height": 340 if index == 0 else 190,
            "workspace": str(index + 1), "available_modes": [mode, fmt_mode(item["width"], item["height"], 60.0)],
            "scale_options": [1, 1.25, 1.5, 1.6, 2], "rotation_auto_supported": False,
        })
        plan.append({"output_key": item["key"], "output_name": item["name"],
                     "workspaces": [str(index * 3 + n) for n in (1, 2, 3)]})

    rules = [{"workspace": workspace, "output_key": row["output_key"], "output_name": row["output_name"]}
             for row in plan for workspace in row["workspaces"]]
    profile = {
        "name": "Desk", "created_at": "2026-11-01T00:00:00Z", "updated_at": "2026-11-01T00:00:00Z",
        "outputs": outputs, "exec": "",
        "workspaces": {"enabled": True, "strategy": "sequential", "max_workspaces": 9, "group_size": 3,
                       "monitor_order": [item["key"] for item in monitors], "rules": rules},
    }
    status = {
        "monitor_set_hash": "fixture", "schema_version": 1, "version": "1.30.0",
        "daemon": {"running": True, "rename_supported": True},
        "active_profile": {"name": "Desk"}, "recommended_profile": {"name": "Desk", "score": 100},
        "profiles": [{"name": "Desk", "output_count": len(outputs), "enabled_outputs": len(outputs),
                      "connected_outputs": len(outputs), "connected_enabled_outputs": len(outputs),
                      "exact_display_match": True, "match_score": 100, "match_reasons": [],
                      "updated_at": profile["updated_at"], "active": True, "recommended": True}],
        "monitors": summaries, "workspace_plan": plan,
        "per_display_workspaces": {"block_size": 10, "slots": 10, "delegate": "omarchy", "blocks": []},
        "rotation": {"calibration_supported": False, "sensor_upright": 0, "available": False,
                     "quarters": 0, "locked": False},
    }
    editor = {
        "monitor_set_hash": "fixture", "workspace_persistence_supported": True,
        "workspace_strategies": ["manual", "sequential", "interleave", "per_display"],
        "workspace_per_display_delegate": "omarchy", "vrr_modes": [0, 1, 2],
        "profile": profile, "profiles": [copy.deepcopy(profile)], "displays": displays,
        "workspace_plan": plan, "profile_workspace_plans": {"Desk": plan},
        "source_profile": "Desk", "suggested_profile": "Desk",
    }
    return status, editor


class FakeDaemon(threading.Thread):
    def __init__(self, path, status, editor):
        super().__init__(daemon=True)
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(str(path))
        self.server.listen(8)
        self.server.settimeout(0.1)
        self.status, self.editor = status, editor
        self.stopping = threading.Event()
        self.methods = []

    def reply(self, request):
        method = request.get("method")
        self.methods.append(method)
        envelope = {"type": "response", "protocol_version": 1, "server_protocol_version": 1,
                    "id": request.get("id")}
        if method in ("status", "subscribe"):
            envelope["result"] = self.status
        elif method == "editor_state":
            envelope["result"] = self.editor
        else:
            envelope["error"] = {"code": "unsupported", "message": "not in this fixture"}
        return (json.dumps(envelope) + "\n").encode()

    def serve(self, connection):
        buffer = b""
        connection.settimeout(0.1)
        with connection:
            while not self.stopping.is_set():
                try:
                    chunk = connection.recv(65536)
                except socket.timeout:
                    continue
                except OSError:
                    return
                if not chunk:
                    return
                buffer += chunk
                while b"\n" in buffer:
                    line, buffer = buffer.split(b"\n", 1)
                    try:
                        connection.sendall(self.reply(json.loads(line)))
                    except (ValueError, OSError):
                        return

    def run(self):
        while not self.stopping.is_set():
            try:
                connection, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            threading.Thread(target=self.serve, args=(connection,), daemon=True).start()

    def stop(self):
        self.stopping.set()
        self.server.close()


SHELL_QML = r'''import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

ShellRoot {
  id: root
  property int beats: 0
  readonly property var target: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === "SCREEN") return screens[i]
    return screens.length ? screens[0] : null
  }

  QtObject {
    id: testBar
    property string position: "top"
    property int barSize: Style.bar.sizeHorizontal
    property string fontFamily: Style.font.family
    property color barForeground: Color.foreground
    property color urgent: Color.urgent
    property bool foregroundAnimationEnabled: false
    function registerClickTarget(item) {}
    function unregisterClickTarget(item) {}
    function hideTooltip(item) {}
    function showTooltip(item, text) {}
  }

  FloatingWindow {
    id: anchorWindow
    screen: root.target
    visible: true
    implicitWidth: LAUNCH ? 1200 : 40
    implicitHeight: 30
    Item { id: anchor; width: 30; height: 30 }
  }

  // Where the open card hangs from, in the bar window's coordinates.
  function cardAnchor() {
    var surface = root.find(panel, "cardOrigin")
    if (!surface || !surface.anchorItem) return "none"
    return Math.round(surface.anchorScreenPos.x) + "," + Math.round(surface.anchorScreenPos.y)
      + "+" + Math.round(surface.anchorW) + "x" + Math.round(surface.anchorH)
  }
  function find(item, name) {
    if (!item) return null
    if (item[name] !== undefined && item.hasOwnProperty && item.hasOwnProperty(name)) return item
    var kids = item.data || item.children || []
    for (var i = 0; i < kids.length; i++) {
      var found = root.find(kids[i], name)
      if (found) return found
    }
    return null
  }

  PanelUnderTest {
    id: panel
    bar: testBar
    anchorItem: anchor
    hostWidget: null
  }

  // The heartbeat the driver watches: a layout loop inside one polish pass
  // never returns to the event loop, so these lines stop.
  Timer {
    interval: 200
    running: true
    repeat: true
    onTriggered: {
      root.beats++
      console.log("BEAT " + root.beats + " connected=" + panel.backendConnected + " editor=" + panel.editorReady
        + " opened=" + panel.opened + " monitors=" + panel.monitorCount + " font=" + Style.fontBaseSize
        + " screen=" + (root.target ? root.target.name + ":" + root.target.width + "x" + root.target.height : "none")
        + " expanded=" + panel.expanded + " compact=" + JSON.stringify(panel.compactLayout)
        + " anchor=" + root.cardAnchor())
      if (root.beats === 3) {
        Style.fontBaseSize = FONT
        // Something beside the icon changed width after the panel loaded.
        if (LAUNCH) anchor.x = anchorWindow.width - anchor.width
      }
      if (root.beats === 5) {
        console.log("OPENING")
        // A right-click on the workspace picker, 200 px wide at x 20.
        if (LAUNCH) panel.openWorkspacePage({ screen: root.target.name, x: 20, y: 2, width: 200, height: 26 })
        else panel.open()
      }
    }
  }
}
'''

def offscreen_ui(source, target):
    """Copy the shell's Ui with KeyboardPanel on plain windows.

    The offscreen platform has no layer shell, so PanelWindow cannot load. The
    panel's own content, the part under test, is unchanged; only the surface
    holding it becomes a screen-sized FloatingWindow without layer-shell
    properties or the click-catching twins on other outputs.
    """
    shutil.copytree(source, target)
    path = target / "KeyboardPanel.qml"
    text = path.read_text()
    edits = [
        (r"\bPanelWindow \{", "FloatingWindow {"),
        (r"\n\s*exclusionMode: ExclusionMode\.Ignore", ""),
        (r"\n\s*WlrLayershell\.(namespace|layer): [^\n]*", ""),
        (r"\n\s*WlrLayershell\.keyboardFocus:[^\n]*(\n\s+[?:][^\n]*)*", ""),
        (r"anchors \{\s*top: true\s*bottom: true\s*left: true\s*right: true\s*\}",
         "implicitWidth: screen ? screen.width : 0\n  implicitHeight: screen ? screen.height : 0"),
        (r"model: root\.open && !root\.yielding \? Quickshell\.screens : \[\]", "model: []"),
    ]
    for pattern, replacement in edits:
        text, count = re.subn(pattern, replacement, text)
        if count == 0:
            raise AssertionError("KeyboardPanel.qml changed; update the offscreen shim for " + pattern)
    code = "\n".join(line.split("//")[0] for line in text.splitlines())
    if re.search(r"Wlr\w*\.|\bPanelWindow\b", code):
        raise AssertionError("KeyboardPanel.qml still needs a layer shell")
    path.write_text(text)


FAKE_TOOLS = {
    "hyprmoncfg": 'case "$1" in version) echo "hyprmoncfg 1.30.0 (fixture)";; *) exit 1;; esac',
    "systemctl": "exit 0",
    "pacman": 'echo hyprmoncfg',
    "hyprctl": 'echo \'{"option":"animations:enabled","int":0,"set":true}\'',
    "omarchy": "exit 1",
    "omarchy-brightness-display": "exit 1",
    "omarchy-display-text-size": "exit 1",
    "gtk-launch": "exit 1",
}


class PanelOpenTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not (SHELL / "Ui" / "KeyboardPanel.qml").exists():
            raise unittest.SkipTest("Omarchy shell not found: %s" % SHELL)
        if shutil.which("quickshell") is None:
            raise unittest.SkipTest("quickshell is not installed")

    def open_panel(self, monitors, screen, font=12, screen_height=None, launch=False):
        status, editor = documents(monitors)
        with tempfile.TemporaryDirectory(prefix="qs-panel-open-") as directory:
            work = Path(directory)
            config, runtime, tools = work / "config", work / "runtime", work / "bin"
            for path in (config, tools):
                path.mkdir()
            runtime.mkdir(mode=0o700)
            for name in ROOT.iterdir():
                if name.suffix in (".qml", ".js") or name.name in ("i18n", "scripts", "manifest.json"):
                    (config / name.name).symlink_to(name)
            # qs.Ui's Panel shadows a same-named local file, so load ours by another name.
            (config / "PanelUnderTest.qml").symlink_to(ROOT / "Panel.qml")
            offscreen_ui(SHELL.resolve() / "Ui", config / "Ui")
            (config / "Commons").symlink_to(SHELL.resolve() / "Commons")
            (config / "shell.qml").write_text(SHELL_QML.replace("SCREEN", screen).replace("FONT", str(int(font)))
                                              .replace("LAUNCH", "true" if launch else "false"))
            for name, body in FAKE_TOOLS.items():
                tool = tools / name
                tool.write_text("#!/bin/sh\n" + body + "\n")
                tool.chmod(0o755)
            screens, left, top = [], min(item["x"] for item in monitors), min(item["y"] for item in monitors)
            for item in monitors:
                screens.append({"name": item["name"], "x": item["x"] - left, "y": item["y"] - top,
                                "width": round(item["width"] / item["scale"]),
                                "height": screen_height if screen_height and item["name"] == screen
                                else round(item["height"] / item["scale"]),
                                "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1})
            (work / "screens.json").write_text(json.dumps({"synchronousWindowSystemEvents": False,
                                                           "windowFrameMargins": False, "screens": screens}))

            daemon = FakeDaemon(runtime / "hyprmoncfgd.sock", status, editor)
            daemon.start()
            env = {key: value for key, value in os.environ.items()
                   if key not in ("WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")}
            env.update({
                "PATH": str(tools) + ":" + os.environ.get("PATH", "/usr/bin"),
                "XDG_RUNTIME_DIR": str(runtime), "HOME": str(work),
                "QT_QPA_PLATFORM": "offscreen:configfile=" + str(work / "screens.json"),
                "QT_QPA_PLATFORMTHEME": "basic", "QT_STYLE_OVERRIDE": "Fusion",
                "QT_QUICK_BACKEND": "software", "DCONF_BACKEND": "memory",
            })
            process = subprocess.Popen(["quickshell", "-p", str(config), "--no-color"], env=env,
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            log, opened_at, last_beat, editor_at = [], None, time.monotonic(), None
            selector = selectors.DefaultSelector()
            selector.register(process.stdout, selectors.EVENT_READ)
            verdict = None
            try:
                deadline = time.monotonic() + 60
                while verdict is None:
                    now = time.monotonic()
                    if now - last_beat > STALL_SECONDS:
                        verdict = "stalled %.0fs after the last heartbeat" % (now - last_beat)
                        break
                    if now > deadline:
                        verdict = "editor never became ready"
                        break
                    if not selector.select(timeout=0.25):
                        if process.poll() is not None:
                            verdict = "quickshell exited with %s" % process.returncode
                        continue
                    line = process.stdout.readline().decode(errors="replace")
                    if not line:
                        if process.poll() is not None:
                            verdict = "quickshell exited with %s" % process.returncode
                        continue
                    log.append(line.rstrip())
                    if "BEAT" in line:
                        last_beat = time.monotonic()
                        ready = "editor=true" in line and "opened=true" in line
                        if opened_at and editor_at is None and ready and " monitors=%d " % len(monitors) in line:
                            editor_at = last_beat
                        if editor_at and last_beat - editor_at > SETTLE_SECONDS:
                            verdict = "pass"
                    elif "OPENING" in line:
                        opened_at = time.monotonic()
            finally:
                process.kill()
                process.wait()
                daemon.stop()
            self.assertEqual(verdict, "pass", "\n".join(log[-40:]) + "\nmethods: " + ", ".join(daemon.methods))
            return log

    # On the reporter's 900 px tall DP-3 with 14 px text, the clamped compact
    # body sits within a scrollbar's width of fitting. Panel 2.14.1 spun
    # forever there: the stage sized from its own width, which the scrollbar
    # narrows (#50, fixed by #51 in 2.15.0). This harness's bar is not the
    # shell's, so the window falls at 892-899 px here; 896 is inside it.
    CASES = [("DP-3", 14, 896), ("DP-3", 14, None), ("HDMI-A-6", 12, None)]

    def test_identical_twins_keyed_by_connector(self):
        # What hyprmoncfgd reports: the twins' keys carry their connector.
        keys = [TWIN_KEY + "@hdmi-a-6", TWIN_KEY + "@hdmi-a-7"]
        for screen, font, height in self.CASES:
            with self.subTest(screen=screen, font=font, height=height):
                self.open_panel(twins(keys), screen, font, height)

    def test_identical_twins_sharing_one_key(self):
        # The panel must stay responsive even if both twins arrive under one key.
        for screen, font, height in self.CASES:
            with self.subTest(screen=screen, font=font, height=height):
                self.open_panel(twins([TWIN_KEY, TWIN_KEY]), screen, font, height)

    def test_short_laptop_screen(self):
        # crmne/omarchy-hyprmoncfg#50: a 1920x1080 panel at 1.33 with 14 px text.
        laptop = [monitor("eDP-1", "BOE", "NE135", "", (1920, 1080, 60.0), 0, 0, 1.33, "boe|ne135",
                          focused=True)]
        self.open_panel(laptop, "eDP-1", 14, 912)


    def test_workspace_page_hangs_from_the_picker_after_the_icon_moves(self):
        # The picker sends where it was clicked, in the bar window's
        # coordinates. The panel's icon moved after the panel loaded, as it
        # does when a widget beside it changes width; the card must still
        # hang from the picker, not from where the icon used to be.
        laptop = [monitor("eDP-1", "BOE", "NE135", "", (1920, 1080, 60.0), 0, 0, 1.0, "boe|ne135",
                          focused=True)]
        log = self.open_panel(laptop, "eDP-1", launch=True)
        beats = [line for line in log if "BEAT" in line and "opened=true" in line]
        self.assertTrue(beats, "\n".join(log[-20:]))
        self.assertIn(" anchor=20,2+200x26", beats[-1])


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
