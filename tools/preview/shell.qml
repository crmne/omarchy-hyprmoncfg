// Renders the panel on a made-up desktop for the README and marketplace
// images. The panel is the plugin's own, loaded through its bar widget as
// Omarchy's shell loads it, and it talks to a fake hyprmoncfg daemon that
// tools/render-preview.py serves on a private socket with fictional
// displays and profiles: nothing about this computer's monitors reaches
// the images. The desktop is a full-screen layer holding the theme's
// wallpaper and a stand-in for the Omarchy bar, with the widget in it; the
// panel opens beneath it as it does on a real bar.
//
// HYPRMONCFG_PREVIEW_SHOTS lists the shots, each "<kind>:<page>":
//   desktop:layout  the desktop, and separately the panel's card, expanded
//                   on that page
//   compact:layout  the compact panel alone
//   card:profiles   the panel's card alone, expanded on that page
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "plugin" as Plugin

ShellRoot {
  id: shell

  readonly property string outDir: Quickshell.env("HYPRMONCFG_PREVIEW_OUT")
  readonly property string wallpaper: Quickshell.env("HYPRMONCFG_PREVIEW_WALLPAPER") || ""
  readonly property string screenName: Quickshell.env("HYPRMONCFG_PREVIEW_SCREEN") || ""
  readonly property var shots: String(Quickshell.env("HYPRMONCFG_PREVIEW_SHOTS") || "desktop:layout").split(",")
  readonly property var targetScreen: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === shell.screenName) return screens[i]
    return screens.length ? screens[0] : null
  }

  // ---- Stand-in for the bar the widget sits in.
  QtObject {
    id: fakeBar
    property string position: "top"
    property bool vertical: false
    property int barSize: Style.bar.sizeHorizontal
    property var activePopout: null
    property var clickTargets: []
    property color barForeground: Commons.Color.foreground
    property color foreground: Commons.Color.foreground
    property color background: Commons.Color.background
    property color urgent: Commons.Color.urgent
    property bool foregroundAnimationEnabled: false
    property bool transparent: false
    property string fontFamily: Style.font.family
    property var shell: QtObject {
      property var barConfig: null
      property var pluginRegistry: null
      function serviceFor(id) { return null }
      function updateEntryInline(id, entry) { return true }
    }
    function run(command) {}
    function requestPopout(key) { activePopout = key }
    function releasePopout(key) { if (activePopout === key) activePopout = null }
    function targetBelongsToWindow(target, window) { return false }
    function switchPanelFrom(item, direction) { return false }
    function setCenterHoverRevealSuppressed(value) {}
    function registerClickTarget(item) {}
    function unregisterClickTarget(item) {}
    function showTooltip(item, text) {}
    function hideTooltip(item) {}
  }

  // A glyph in the bar, drawn the way Omarchy's status icons are.
  component BarGlyph: Text {
    property bool dim: false
    width: Style.bar.iconSlot
    height: fakeBar.barSize
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    color: Commons.Color.foreground
    opacity: dim ? 0.5 : 1
    font.family: Style.font.family
    font.pixelSize: Style.bar.iconFont
  }

  // The desktop: the theme's wallpaper under a bar laid out like Omarchy's
  // default one, with hyprmoncfg where it installs, before the status icons.
  // It never takes the keyboard: the panel is opened from here, not by keys.
  PanelWindow {
    id: desktop
    screen: shell.targetScreen
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    color: Commons.Color.background
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "hyprmoncfg-preview"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Item {
      id: desktopContent
      anchors.fill: parent

      Image {
        anchors.fill: parent
        source: shell.wallpaper ? "file://" + shell.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        smooth: true
        mipmap: true
      }

      Rectangle {
        id: barStrip
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: fakeBar.barSize
        color: Commons.Color.background

        Row {
          anchors { left: parent.left; leftMargin: Style.space(4); verticalCenter: parent.verticalCenter }
          BarGlyph { text: "\ue900"; font.family: "omarchy" }
          Repeater {
            model: 5
            BarGlyph {
              required property int index
              width: Style.space(20)
              text: index === 0 ? "󱓻" : String(index + 1)
              dim: index > 2
            }
          }
        }

        Text {
          anchors.centerIn: parent
          text: "Tuesday 14:32"
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Row {
          anchors { right: parent.right; rightMargin: Style.space(4); top: parent.top; bottom: parent.bottom }
          spacing: 0

          Plugin.BarWidget {
            id: widget
            height: parent.height
            bar: fakeBar
            moduleName: "crmne.hyprmoncfg"
            settings: ({ showBarIcon: true })
          }

          BarGlyph { text: "󰂯" }
          BarGlyph { text: "󰕾" }
          BarGlyph { text: "󰈀" }
        }
      }
    }
  }

  function findByProperty(item, name) {
    if (!item) return null
    if (item[name] !== undefined && item.hasOwnProperty && item.hasOwnProperty(name)) return item
    var kids = item.data || item.children || []
    for (var i = 0; i < kids.length; i++) {
      var found = findByProperty(kids[i], name)
      if (found) return found
    }
    return null
  }

  // Panel.qml, which the widget loads.
  function panelItem() { return shell.findByProperty(widget, "activePage") }

  // The visible card inside the panel's full-screen layer.
  function cardItem() {
    var surface = shell.findByProperty(widget, "cardOrigin")
    var card = surface ? surface.contentItem[0] : null
    while (card && card.borderSpec === undefined) card = card.parent
    return card
  }

  // Grabs come out at the window's device scale, so as sharp as the screen.
  function grab(item, name, next) {
    item.grabToImage(function(result) {
      result.saveToFile(shell.outDir + "/" + name + ".png")
      next()
    })
  }

  property int shot: -1
  property int waits: 0
  property var lastSize: null
  function nextShot() {
    shot++
    waits = 0
    lastSize = null
    var panel = shell.panelItem()
    if (shot >= shots.length) { if (panel) panel.close(); Qt.quit(); return }
    var page = String(shots[shot]).split(":")[1]
    if (!panel.opened) widget.togglePanel()
    panel.expanded = !String(shots[shot]).startsWith("compact:")
    panel.activePage = page
    settle.start()
  }
  // Waits for the daemon's state, then for the content-sized card to stop
  // changing size, before grabbing.
  function capture() {
    var parts = String(shots[shot]).split(":")
    var kind = parts[0], page = parts[1]
    var panel = shell.panelItem()
    var card = shell.cardItem()
    var size = card ? Math.round(card.width) + "x" + Math.round(card.height) : ""
    var ready = panel && panel.editorReady && panel.backendConnected && card && card.height > 200
    if (++waits > 40) { console.log("HYPRMONCFG-PREVIEW-TIMEOUT " + shots[shot] + " " + size); Qt.quit(); return }
    if (!ready || size !== lastSize) { lastSize = size; settle.start(); return }
    if (panel.lastError) console.log("HYPRMONCFG-PREVIEW-ERROR " + panel.lastError)
    if (kind === "card" || kind === "compact") {
      shell.grab(card, kind + "-" + page, shell.nextShot)
      return
    }
    // The desktop and the card are separate windows: grab both and log
    // where the card sits on the desktop, for render-preview.py to stack.
    var origin = desktopContent.mapToGlobal(0, 0)
    var g = card.mapToGlobal(0, 0)
    var w = widget.mapToGlobal(0, 0)
    console.log("HYPRMONCFG-GEOMETRY " + JSON.stringify({
      name: kind + "-" + page,
      card: { x: g.x - origin.x, y: g.y - origin.y, width: card.width, height: card.height },
      widget: { x: w.x - origin.x, y: w.y - origin.y, width: widget.width, height: widget.height },
      desktop: { width: desktop.width, height: desktop.height }, bar: { height: barStrip.height }
    }))
    shell.grab(desktopContent, kind + "-" + page, function() {
      shell.grab(card, kind + "-" + page + "-card", shell.nextShot)
    })
  }

  Timer { id: settle; interval: 700; onTriggered: shell.capture() }
  Timer { interval: 1500; running: true; onTriggered: shell.nextShot() }
}
