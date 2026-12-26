import QtQuick
import "Bridge.js" as Bridge

// Finds this plugin's shell-level service. Omarchy's own bar hands it out
// through serviceFor. A replacement or cloned bar gives widgets a shell that
// answers null, so there the service is the one it published in Bridge.js.
QtObject {
  id: root

  property var shell: null
  property string moduleName: ""
  // Keep the current answer while set: a service that turns up in the middle of
  // a preview must not come between the preview and the connection that owns it.
  property bool held: false

  readonly property var direct: {
    if (!root.shell) return null
    if (typeof root.shell.serviceFor === "function") {
      var own = null
      try { own = root.shell.serviceFor(root.moduleName) } catch (e) { own = null }
      if (own) return own
    }
    var services = root.shell._services || null
    return services && services[root.moduleName] ? services[root.moduleName] : null
  }
  property var published: null
  readonly property var service: root.direct || root.published

  // Assigned only when it changes, so nothing re-evaluates every second.
  readonly property Timer search: Timer {
    interval: 1000
    running: !root.direct && !root.held
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      var current = Bridge.current()
      if (current !== root.published) root.published = current
    }
  }
}
