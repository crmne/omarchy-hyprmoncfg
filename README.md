# hyprmoncfg: Multi-Monitor Manager for Omarchy

An Omarchy bar panel for [hyprmoncfg](https://hyprmoncfg.dev/). Create multi-monitor layouts for Hyprland in a visual editor and switch them automatically on hotplug and lid events.

https://github.com/user-attachments/assets/d3da78df-2280-481b-b38d-a48bb28dc2e6

The film animates a rebuild of the panel that is checked against real captures, with sample displays. [Download it in full quality](https://github.com/crmne/omarchy-hyprmoncfg/releases/download/v2.7.0/hyprmoncfg-panel-film.mp4).

![The hyprmoncfg panel open on Layout under the Omarchy bar, with three fictional displays](preview.png)

Version 2.8 lets you hide the bar icon and open the editor from your own menu, and keeps the panel expanded while you preview a layout. The panel draws your displays as screens on a stage, sizes itself to what it shows, and gives every setting a control that fits it. The companion TUI shares the same design, placement rules and display terminology, with native keyboard-first controls. See the [release notes](design/releases/2.8.0.md) for highlights.

Screenshots show the actual panel with synthetic display/profile data in an isolated capture host, not a live hardware test. The preview above and the pages below are rendered by `tools/render-preview.py`: the real bar widget and panel in Omarchy's ethereal theme, fed by a fake hyprmoncfg daemon serving fictional displays and profiles.

![The Workspaces and Profiles pages, with fictional displays and saved profiles](preview-pages.png)

<details>
<summary>See the expanded editor</summary>

### Layout and display controls

![Expanded monitor layout and display editor](screenshots/layout.png)

### Saved profiles

![Expanded saved profile browser](screenshots/profiles.png)

### Workspace planning

![Sequential workspace planning](screenshots/workspaces.png)

</details>

## Open from the Display menu

The bar icon is optional. Set `"showBarIcon": false` on the
`crmne.hyprmoncfg` bar entry in `~/.config/omarchy/shell.json` to collapse its
icon while keeping the editor, IPC routing and persistent preview guard loaded.
The default is `true`. Keep the entry in the bar configuration; removing it
also removes the route to the editor.

To open and close the panel with a key, add a binding to
`~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + M", "Display layouts", { panel = "crmne.hyprmoncfg" })
```

From a script, `omarchy-shell shell toggle crmne.hyprmoncfg` does the same.

A customized Omarchy Display menu can open the editor using:

```bash
omarchy-shell shell summon crmne.hyprmoncfg '{}'
```

Omarchy currently has no Display-menu extension slot. Use
`omarchy plugin clone omarchy.monitor` for a user-owned menu customization,
and add a `Layouts & profiles` action that invokes the command above through a
QML `Process` argument array. Expose the action to both pointer and keyboard
navigation. Existing brightness, text-size, scale and display controls remain
available. The editor opens on the focused display and retains its normal
close, repeated-open and preview behavior.

## Add a workspace picker

The Workspaces canvas previews [hyprmoncfg Workspaces](https://github.com/crmne/omarchy-hyprmoncfg-workspaces),
a workspace picker that follows your monitor layout. It shows your actual numbers
in monitor order. Choose **Install picker** for Omarchy's interactive installer,
or **Use in bar** if it is installed but disabled. The promotion disappears once
the picker is enabled. Finish any preview and save or discard edits first.

Right-clicking the picker opens just the **Workspaces** tab beside it: the same
planner controls, draft, Apply/Save and confirmation flow, without Layout or
Profiles tabs. Workspace-plan numbers also switch directly to that workspace
when there are no unapplied edits or previews. The main panel keeps its normal
navigation. The **hyprmoncfg** button beside Identify all opens the full display
editor on Layout from its own bar icon, keeping any workspace edits or active preview. Changing the
picker preserves assignments and keyboard shortcuts.

If hyprmoncfg is missing or needs an update, opening the picker shows this panel's
same **Install hyprmoncfg** or **Update hyprmoncfg** control. The existing
interactive installer handles the package and background service. A stopped
service gets the usual start/recovery controls. The planner appears once the
daemon is ready, without losing drafts or active previews during reconnects.

The offer requires a daemon that supplies `workspace_plan` in its status and an
applied workspace plan. This capability requires hyprmoncfg 1.26.0 or newer. Existing installations of the picker can still switch live workspaces with
older daemons. The integration helper uses Ruby, included in
Omarchy's base packages, and native Omarchy plugin commands.

## Automatically match the right layout to the connected monitors

Set your profiles up once. The desk, with the ultrawide on and the laptop panel off. The dock with three screens. The conference room projector at its own resolution and scale. After that you do nothing. Plug the monitors in and the matching profile is applied. Close the lid and the clamshell layout takes over. Undock and your laptop screen comes back at the scale you picked, with your workspaces where you put them.

It knows your monitors apart by make, model and serial, not by which port they are in. Move a cable from HDMI to DisplayPort and your layout still knows which screen is which. Two identical monitors are told apart by reading the DRM connector directly. The lid switch is read from the kernel, including the Apple SMC lid on a MacBook.

A small background service is what watches for this. It catches hotplug, lid and wake events as they happen, including before the bar has started and coming out of a suspend.

## What it does

**Live controls**

- Per-display brightness for the monitor selected on the layout, using Omarchy's own internal-backlight, DDC/CI, and Apple Display support
- Brightness stays live hardware state rather than being stored in layout profiles, and changes made by Omarchy's panel or brightness keys remain compatible
- Text size, the same desktop-wide control as Omarchy's Display panel (shell, GTK apps and terminals together), directly under Brightness. It runs Omarchy's `omarchy-display-text-size`, is live desktop state rather than part of a profile, and is hidden when that command is not installed
- Terminal, directly under Text size, sets the terminal font alone (Alacritty, Ghostty, Kitty and Foot) and leaves the rest of the desktop alone. It runs Omarchy's `omarchy-terminal-font-size`, or the panel's copy of it until an Omarchy release includes the command. Text size still sets terminals in proportion, so a Terminal size lasts until the next Text size change

**Keyboard controls**

- Main pages are now `1 Layout`, `2 Workspaces`, `3 Profiles`; the 2/3 shortcuts have swapped
- Off and mirrored displays have selectable cards; select an off display to edit its Enabled setting
- Right-click a canvas card, or an Off strip chip, to turn that display off or on at once: a clean draft applies and saves the profile in use through Keep/Revert
- Profile actions are available with right-click, the visible menu button, or `Shift+F10`; deletion asks for confirmation
- Use a saved profile directly with a 30-second preview; automatic selection need not be disabled first
- Setup status and Create profile are available in compact and expanded views; the expanded header groups Identify all, Keys, TUI, and Compact without duplicating setup text
- Canvas and Identify use connector, model with whole-inch size, resolution/refresh, scale/position, and workspaces without display numbering or logical desktop dimensions; the inspector separates Model and Panel size
- The inspector shows all hardware details directly; live hardware brightness remains in compact mode only
- The compact view leads with the layout canvas, drawn as lit screens with workspace chips; the expanded panel sizes itself to the displays and rows it shows, with the hardware details under the canvas
- The companion TUI shares the display-summary conventions; standalone TUI Identify remains pending

- The expanded panel mirrors the TUI shortcuts: `1`/`2`/`3` switch pages, `a` applies, `s` saves, `r` resets, and `?` shows the contextual key guide.
- On the layout, arrows or `h`/`j`/`k`/`l` move the selected display; `Shift`, `Ctrl`, and `Alt` on the arrows preserve the TUI's fine movement and nearest-display snapping, `Ctrl` and `Alt` work with the letters too, and `Shift`+`h`/`j`/`k`/`l` is the TUI's 500px jump
- `h`/`j`/`k`/`l` work wherever arrows navigate, except `l` on Profiles, which loads the selected profile
- Profile browsing and workspace settings use the same arrow, Enter, load, edit, and delete keys as the TUI
- Text fields (profile name, positions, colour values, ICC path, post-apply command, workspace counts) take typing, arrows, Home/End, Backspace/Delete, `Ctrl+A` and Enter. They read the clipboard only when you paste with `Ctrl+V` or `Shift+Insert`: `wl-paste` runs for at most two seconds and the panel keeps the first 4096 bytes, as one line without control characters

**Layout**

- Snap-to-edge arrangement, and the displays beside an output move with it when scale, mode or rotation changes its size
- Per-output scale, checked for whole-pixel sharpness
- Mirroring, rotation and flips
- **Extend | Mirror** above the canvas on a laptop with an external display: one click starts the usual preview with Keep and Revert, and Extend puts the externals back where they were (`m` in the expanded Layout view)
- Right-click a display on the canvas to rotate it
- With one display connected, the controls for arranging displays step aside; rotation stays
- On 2-in-1s and tablets, **Auto** rotation that turns the built-in panel with the device, with a rotation lock beside it (needs hyprmoncfg with rotation support and iio-sensor-proxy)
- Positions by hand or by snapping

**Colour and signal**

- Nine colour management presets, from sRGB through wide gamut to HDR
- Forced HDR, forced wide colour, and ICC profile paths
- 8 and 10-bit depth
- SDR brightness, saturation and transfer curve, with luminance floors and ceilings for SDR and HDR
- Variable refresh rate: off, on, or fullscreen only

The colour inspector follows [Hyprland's colour terminology](https://wiki.hypr.land/configuring/core/monitors/colors/) while preserving the underlying fields:

| Panel term | Meaning |
| --- | --- |
| Colour depth (bpc) | Bits per colour component in the output signal |
| Colour space / EOTF | Output primaries plus the electro-optical transfer function; HDR presets use PQ |
| SDR luminance / saturation scale | Unitless adjustment applied to SDR content in HDR mode |
| SDR black / white level | Luminance endpoints, in cd/m², used for SDR-to-HDR mapping |
| Display black / peak / maximum frame-average luminance | Overrides for display luminance metadata normally obtained from EDID |
| WCG / HDR capability | Auto-detect, force off, or force on when hardware detection is wrong |
| ICC device profile | Absolute path to a display characterization profile |

Every editable per-display field gains an individual reset action after it diverges from the loaded profile. Resetting restores that one saved value without discarding unrelated edits. All-zero display luminance overrides leave EDID detection in control.

Neutral SDR multipliers are shown as 1, including profiles that omit them. Resets preserve saved zero/omitted luminance overrides instead of replacing them with generic display defaults. Mode, scale, and rotation resets use the same layout reflow as ordinary edits, so neighboring displays remain aligned.

**Profiles and switching**

- One profile per place you work, applied automatically on hotplug, lid and resume
- Two identical monitors are told apart, and a layout survives moving a cable to another port
- Previewed changes revert unless you confirm within 30 seconds by default
- Failed automatic applies retry with bounded backoff; all-displays-off startup and failed-wake rescue are not yet complete

**Workspaces**

- A workspace planner that lays your workspaces out across the displays in a profile: manual, sequential, interleaved, or per display, which gives every display its own workspaces, up to ten, numbered 1-N on each display as Omarchy's bar shows them, and leaves them to Omarchy where Omarchy already does that
- When a plan change moves a workspace to another display, its numbered chip glides there on the canvas, so you can see what moved. It follows Hyprland's animations setting and never delays input
- Choose Off when another tool, such as hyprsplit, manages your workspaces: hyprmoncfg then writes no workspace rules for that profile and keeps the plan for when you choose a strategy again
- Set how many workspaces there are, how they group, and the monitor order they follow
- Workspace and group counts have no fixed product cap; type an exact large value directly
- Group size appears only for Sequential plans; type an exact workspace count and press `Enter`
- In manual mode, move each numbered workspace directly between displays with the row arrows or keyboard
- Per-monitor workspace rules, saved with the profile and applied with it
- Persistence: First per display or All assigned with hyprmoncfg 1.19.0. Manual rules retain their individual persistence flags.

## Safer display refresh and identification

Choose **Identify** in the hardware inspector or **Identify all** in the header. One persistent service uses a fresh live snapshot, rejects replaced or ambiguous hardware, and cancels obsolete cues on topology changes, backend loss, or preview activity. Identification stays input-transparent and does not apply a layout.

Hotplug refreshes preserve in-progress edits and input. Stale status/editor replies cannot replace a newer topology or preview state; compositor-busy responses retain the last visible snapshot while bounded retries recover.

Editor refreshes wait for an active preview to finish; choosing Discard still resets the draft from a fresh layout.

## Languages

The panel follows the language picked under Setup > Language, live and without a restart, in all 50 languages Omarchy ships, with their plural forms. Arabic, Hebrew, Persian and Urdu mirror the panel, except the layout canvas, which stays a picture of your desk. On an Omarchy without language support the panel stays in English.

The catalogs are `i18n/<code>.json`, with `i18n/en.json` as the source. Text that comes from the hyprmoncfg daemon, such as an error it reports, stays in English, and so do the bar widget's name and setting in Omarchy's own lists, which come from `manifest.json`.

## Install

```sh
omarchy plugin add https://github.com/crmne/omarchy-hyprmoncfg.git --enable
```

If hyprmoncfg is missing, open the panel and choose **Install hyprmoncfg**. The panel closes before Omarchy opens its presented terminal, so the terminal can receive keyboard input at the password prompt. Installation monitoring continues while the panel is closed. The terminal adds the signed plenty repository at [pkgs.plenty.is](https://pkgs.plenty.is) to pacman, trusting only its key's pinned fingerprint, refreshes just that repository, and installs `hyprmoncfg` from it:

```sh
grep -qxF '[plenty]' /etc/pacman.conf || printf '\n[plenty]\nSigLevel = Required\nServer = https://pkgs.plenty.is/arch/$arch\n' | sudo tee -a /etc/pacman.conf >/dev/null
curl -fsSL https://pkgs.plenty.is/arch/plenty.asc | sudo pacman-key --add -
sudo pacman-key --lsign-key B0B95BF2B3E883399AD408210F7B5D50F63E25E8
sudo pacman -Sy --config <a copy of pacman.conf with only the plenty repository>
sudo pacman -S plenty/hyprmoncfg
systemctl --user enable hyprmoncfgd.service
systemctl --user restart hyprmoncfgd.service
setsid -f gtk-launch hyprmoncfg-omarchy >/dev/null 2>&1
```

That is the official, prebuilt package, which then updates with `omarchy update`. It replaces an AUR build (`hyprmoncfg-bin`, `hyprmoncfg-git`, or `hyprmoncfg` built from source) if there is one; pacman asks before it installs and before it removes the AUR package. No downloaded script runs. The command runs in Omarchy's presented terminal, never invisibly inside `omarchy-shell`. Only once the plenty package is the one installed does it restart the daemon, so an already-running service immediately uses the new binary, and open hyprmoncfg through its hidden Omarchy desktop launcher. That launcher ships with the main package and carries Omarchy's standard `TUI.float` window identity, so the editor opens centered at the normal floating size without putting Omarchy-specific window logic in the panel. Saving a profile updates the panel immediately over IPC.

Anyone on another hyprmoncfg package can choose **Switch to the official package** in the
compact panel. It opens the same terminal and runs the same commands. Profiles stay
in place. Only a verified switch restarts the daemon and opens the TUI;
canceling or failing leaves the action available. The row disappears after the
switch and is hidden during unsaved edits, previews, or other service work.
Development-package (`hyprmoncfg-git`) and unmanaged installations are not offered
this migration. Ordinary updates preserve the selected package.

## Requirements

- Omarchy Quattro with third-party shell plugins
- hyprmoncfg 1.24.0 or newer

## Staying up to date

Use Omarchy's standard plugin update command to review and install updates:

```sh
omarchy plugin update crmne.hyprmoncfg
```

The panel does not fetch upstream Git commits, change its checkout, or show a permanent update action when no update has been detected. The [marketplace listing](https://plugins.omarchy.org/plugin.html?id=crmne.hyprmoncfg) records the version and exact commit most recently verified for publication; that verification status is informational and is not an update notification.

Upgrading the hyprmoncfg package is a separate matter: installing runs as root and cannot restart a user service, so the previous daemon keeps serving profiles until someone restarts it. When the running daemon is older than the installed binary, the panel offers **Restart daemon**. The hyprmoncfg TUI says the same in its status line, where the message is also the button.

## Remove

### Hand display management back to Omarchy

```sh
hyprmoncfg unmanage
omarchy plugin remove crmne.hyprmoncfg
```

`unmanage` stops automatic switching, removes the hyprmoncfg include from your Hyprland configuration, hands Omarchy's monitor watcher back, and reloads Hyprland. Omarchy or any other display tool can then control your monitor configuration normally.

The daemon remains enabled and running, but this is intentional and harmless: its persisted unmanaged state prevents it from applying profiles or changing your monitor configuration, and it sits idle without using CPU. Run `hyprmoncfg manage` if you want it to take control again.

### Fully uninstall hyprmoncfg

Stopping and removing the daemon is not required after `unmanage`. If you nevertheless want to remove hyprmoncfg completely, run the commands above and then:

```sh
systemctl --user disable --now hyprmoncfgd.service
omarchy pkg drop hyprmoncfg
```

Your saved profiles remain in `~/.config/hyprmoncfg/profiles`.

## Development

The proposed shared workflow and panel direction are documented in [DESIGN.md](DESIGN.md),
with an [interactive design study](design/monitor-manager.html). These describe
planned improvements, not additional capabilities in the current release.

The confirmation service controls previews it starts itself, and can recover a
preview when the daemon reports that its original client disconnected. A live
TUI keeps its own confirmation. This recovery requires the daemon's
`preview.reclaimable` status field. The required hyprmoncfg 1.19.0 backend also keeps
Omarchy's lock/wake handling aligned with the active laptop scale and position.

After changes to preview handling, test position and scale changes, disabling
the panel's own display, keyboard and mouse confirmation, timeout rollback, and
opening the TUI while the plugin is enabled. The automated tests exercise socket
message ordering; monitor remapping and keyboard focus also need a live session.
Also verify that the installer terminal accepts keyboard input, field resets
return to their loaded values without discarding other edits, and identical
saved layouts show the confirmed current profile consistently.

```sh
node --test tests/*.test.js
qmllint *.qml
QT_QUICK_BACKEND=software /usr/lib/qt6/bin/qmltestrunner -platform offscreen -input tests/qml
omarchy plugin validate .
git diff --check
```

Run `ruby tests/workspace-picker.rb` for workspace-widget replacement and
recovery, and `python3 tests/socket-reconnect.py` for daemon-disconnect recovery.

On an Omarchy installation, `python3 tests/panel-open.py` opens the real panel
in an isolated offscreen shell against a fake daemon and fails if the shell
stops answering, as a layout loop makes it do. It covers two identical monitors,
keyed by connector or sharing one key, and short screens where the compact body
is within a scrollbar's width of fitting. It also opens the Workspaces page as
the picker does after the panel's icon has moved along the bar, and checks the
card still hangs from the picker. It replaces hyprmoncfg, systemctl and
the other probed commands with stand-ins, and never contacts the daemon,
Hyprland or the running shell.

On an Omarchy installation, also run `bash tests/baricon-geometry.sh` to compare
the actual bar glyph and badge against the shell's stock icon rendering. It uses
an isolated offscreen shell and a fake panel, without contacting the monitor
daemon or changing the desktop. Pass a shell source directory as its first
argument to check another Omarchy version. The test covers 12, 14 and 20 px text,
horizontal and vertical bars, one and two monitors, backend connection changes,
and device scale factors 1, 1.25, 1.5 and 2.

### Rotation and daemon compatibility

Auto rotation pauses during the confirmation preview and resumes after Keep.
Fixed built-in-panel rotations also keep touch aligned with a backend that
includes the rotation fixes. For sensor mounting offsets, use
`hyprmoncfg rotation calibrate` while holding the device upright, then set the
correct fixed panel rotation before selecting Auto. Calibration is a backend CLI
operation; the panel keeps its Auto and Lock controls. Older daemons reject the
CLI calibration request through capability detection.

An installed release paired with an unknown daemon build offers Restart daemon.
If it still reports an unknown build, check `systemctl --user cat hyprmoncfgd`:
a custom ExecStart may point at an old development binary. Development builds
without a release version no longer satisfy the panel's minimum-version check;
use a versioned build. Individual controls still require advertised capabilities.
