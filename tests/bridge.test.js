// Replacement bars give widgets no serviceFor, so the panel reads the preview
// guard from Bridge.js. tests/qml-bar/tst_ServiceLookup.qml covers the lookup.
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const Bridge = require("./script")("Bridge.js")

const root = path.join(__dirname, "..")
const read = name => fs.readFileSync(path.join(root, name), "utf8")

test("a retired service does not clear its hot-reloaded replacement", () => {
  const old = {}
  const next = {}
  assert.equal(Bridge.current(), null)
  Bridge.publish(old)
  Bridge.publish(next)
  Bridge.clear(old)
  assert.equal(Bridge.current(), next)
  Bridge.clear(next)
  assert.equal(Bridge.current(), null)
})

test("the preview guard publishes itself and the panel looks it up", () => {
  const guard = read("PreviewGuard.qml")
  assert.match(guard, /Bridge\.publish\(root\)/)
  assert.match(guard, /Component\.onDestruction:.*Bridge\.clear\(root\)/)
  assert.match(read("Panel.qml"), /readonly property var previewCoordinator: serviceLookup\.service/)
})
