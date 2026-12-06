const test = require("node:test")
const assert = require("node:assert/strict")
const { fs } = require("./english")
const path = require("node:path")
const Model = require("./script")("Model.js")
const vm = require("node:vm")

function panelFunction(name, root, globals = {}) {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const source = qml.match(new RegExp("^  function " + name + "\\([\\s\\S]*?^  }", "m"))[0]
  return vm.runInNewContext("(" + source + ")", { root, Model, ...globals })
}

test("generated to manual conversion retains all-workspace persistence", () => {
  const profile = { outputs: [{ key: "a", name: "DP-1", enabled: true }],
    workspaces: { strategy: "sequential", max_workspaces: 4, group_size: 2, monitor_order: ["a"], persist_all: true } }
  for (const plan of [[], [{ output_key: "a", workspaces: ["1", "2", "3", "4"] }]]) {
    const rules = Model.manualWorkspaceRulesFromPlan(plan, profile)
    assert.equal(rules.length, 4)
    assert.ok(rules.every(rule => rule.persistent))
    assert.equal(rules.filter(rule => rule.default).length, 1)
  }
})

test("persistence keyboard action respects old daemon capability and manual rules", () => {
  const edits = []
  const root = { managedChecked: true, editPending: false, previewTransaction: "",
    draftProfile: { workspaces: { enabled: true, strategy: "sequential", persist_all: false } },
    workspaceKeyboardIndex: 3, workspaceGroupSizeApplicable: true, workspacePersistenceKeyboardIndex: 3,
    workspaceStrategy: "sequential", workspacePlanKeyboardCount: () => 4, editorDocument: {}, editWorkspaces: value => edits.push(value) }
  const adjust = panelFunction("adjustWorkspaceKeyboard", root)
  adjust(1)
  assert.equal(edits.length, 0)
  root.editorDocument.workspace_persistence_supported = true
  adjust(1)
  assert.equal(edits[0].persist_all, true)
  root.workspaceStrategy = "manual"
  adjust(1)
  assert.equal(edits.length, 1)
})

test("profile details end with the command and deletion uses native panel controls", () => {
  const qml = fs.readFileSync(path.join(__dirname,"..","Panel.qml"),"utf8")
  const details = qml.slice(qml.indexOf("id: profileDetailsPane"),qml.indexOf("id: workspacePlanPane"))
  assert.ok(details.indexOf('text: "Post-apply command"') > details.indexOf('value: "(not managed)"'))
  assert.doesNotMatch(qml, /savedEntry.current \? "›/)
  assert.match(qml, /id: profileMatchText\s+width: Style.space\(84\)\s+horizontalAlignment: Text.AlignRight/)
  assert.doesNotMatch(qml, /Controls.Dialog/)
  assert.match(qml, /function open\(\) \{ visible = true; cancelDeleteButton.forceActiveFocus\(\) \}/)
  assert.match(qml, /KeyNavigation.tab: cancelDeleteButton/)
  assert.match(qml, /text: "Delete profile"/)
})

test("footer controls share their tallest natural height and keep naming beside save", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const footer = qml.slice(qml.indexOf("id: editorFooter"), qml.indexOf("\n      KeyboardHelp {"))
  const controls = ["profileNameInput", "currentProfileBadge", "activateFooterButton", "discardDraftButton", "saveDraftButton", "createFooterButton", "automaticFooterButton"]
  const height = footer.match(/readonly property real controlHeight: ([\s\S]*?)\n          height:/)[1]
  for (const tallest of controls) {
    const sizes = Object.fromEntries(controls.map(id => [id, { implicitHeight: id === tallest ? 43.2 : 30 }]))
    assert.equal(vm.runInNewContext(height, sizes), 44, tallest)
  }
  for (const id of controls)
    assert.match(footer, new RegExp("id: " + id + "[\\s\\S]*?height: editorFooter.controlHeight"))
  assert.match(footer, /id: profileFooter\s+anchors.fill: parent/)
  assert.doesNotMatch(footer, /id: openTuiButton/)
  // One-row footer: draft actions sit beside the status, which yields their width.
  assert.match(footer, /Row \{\s+id: footerActions/)
  assert.match(footer, /- \(footerActions\.visible \? footerActions\.width \+ parent\.spacing : 0\)/)
  assert.ok(footer.indexOf("id: expandedProfileStatus") < footer.indexOf("id: footerActions"))
  assert.ok(footer.indexOf("Column {") < footer.indexOf("id: profileNameInput"))
  assert.ok(footer.indexOf("id: profileNameInput") < footer.indexOf("id: discardDraftButton"))
  assert.ok(footer.indexOf("id: discardDraftButton") < footer.indexOf("id: saveDraftButton"))
  assert.doesNotMatch(footer, /Math.max\(Style.space\(180\)/)
})

test("new setup actions share preview guards and creation retains the draft", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const available = qml.match(/readonly property bool newSetupAvailable: ([\s\S]*?)\n  readonly property/)[1]
  const root = { profileAutomatic: true, documentReady: true, connectedDisplayCount: 2,
    exactDisplayProfile: null, daemonPreview: null, previewTransaction: "", previewPending: false,
    managedChecked: true, editorReady: true, editPending: false,
    draftProfile: { outputs: [{ key: "a", x: 120 }], workspaces: { strategy: "sequential" } },
    sourceProfile: "", saveName: "" }
  assert.equal(vm.runInNewContext(available, { root }), true)
  for (const [field, value] of [["profileAutomatic", false], ["documentReady", false],
    ["connectedDisplayCount", 0], ["exactDisplayProfile", { name: "Desk" }],
    ["daemonPreview", { profile_name: "TUI preview" }], ["previewTransaction", "preview"],
    ["previewPending", true]]) {
    const previous = root[field]
    root[field] = value
    assert.equal(vm.runInNewContext(available, { root }), false, field)
    root[field] = previous
  }
  let focused = false
  const create = panelFunction("beginCreateProfile", root, {
    Qt: { callLater: fn => fn() }, profileNameInput: { forceActiveFocus: () => { focused = true } }
  })
  const original = JSON.stringify(root.draftProfile)
  root.daemonPreview = { profile_name: "TUI preview" }
  create()
  assert.equal(focused, false)
  root.daemonPreview = null
  create()
  assert.equal(root.creatingProfile, true)
  assert.equal(root.expanded, true)
  assert.equal(root.activePage, "layout")
  assert.equal(root.saveName, "")
  assert.equal(focused, true)
  assert.equal(JSON.stringify(root.draftProfile), original)
  assert.notEqual(root.profileDefaults, root.draftProfile)
})

test("Preview & save asks for a missing name and stays disabled while busy", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const save = qml.slice(qml.indexOf("id: saveDraftButton"))
  assert.match(save, /text: "Preview & save"/)
  assert.doesNotMatch(save, /Name & save/)
  const enabled = save.match(/enabled: ([\s\S]*?)\n\s+foreground:/)[1]
  const root = { managedChecked: true, editPending: false, previewPending: false, sourceProfile: "", saveName: "" }
  const evaluate = () => vm.runInNewContext(enabled, { root })
  // Clickable without a name, so a click can say what is missing (#30).
  assert.equal(evaluate(), true)
  root.saveName = "Laptop"
  assert.equal(evaluate(), true)
  for (const [key, value] of [["editPending", true], ["previewPending", true], ["managedChecked", false]]) {
    const previous = root[key]
    root[key] = value
    assert.equal(evaluate(), false, key)
    root[key] = previous
  }
  root.saveName = ""
  root.sourceProfile = "Desk"
  assert.equal(evaluate(), true)
  root.sourceProfile = ""
  root.draftName = panelFunction("draftName", root)
  root.send = () => assert.fail("unnamed layout must not reach the backend")
  for (const name of ["", "   "]) {
    root.saveName = name
    root.lastError = ""
    let focused = false
    panelFunction("previewDraft", root, {
      Qt: { callLater(callback) { callback() } },
      profileNameInput: { forceActiveFocus() { focused = true } } })()
    assert.match(root.lastError, /profile name/)
    assert.equal(focused, true, "the name field takes focus")
  }
})

test("the installed backend requirement matches the manifest and upgrade message", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const required = require("../manifest.json").hyprmoncfg.minimumVersion
  assert.equal(qml.match(/Model.versionAtLeast\(versionOutput.text, "([^"]+)"\)/)[1], required)
  assert.ok(qml.includes('"The update finished, but hyprmoncfg %1 or newer is still required.", "' + required + '"'))
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.23.0", required), false)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.24.0-rc.0", required), false)
  assert.equal(Model.versionAtLeast("hyprmoncfg " + required, required), true)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.24.1", required), true)
})

test("installer and TUI launches release panel focus before starting the terminal", () => {
  const trace = []
  const deferred = []
  const root = { installing: true, close() { trace.push("close") } }
  const process = { startDetached() { trace.push("launch") } }
  const globals = { Qt: { callLater(fn) { deferred.push(fn) } }, tuiProcess: process }
  panelFunction("launchTui", root, globals)()
  assert.deepEqual(trace, ["close"])
  deferred.shift()()
  assert.deepEqual(trace, ["close", "launch"])

  trace.length = 0
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const source = qml.match(/id: installPreparationProcess\s+onExited: (function\(exitCode\) \{[\s\S]*?\n    })/)[1]
  const prepared = vm.runInNewContext("(" + source + ")", { root, Model, ...globals,
    installerProcess: process,
    installPoll: { restart() { trace.push("poll") } },
    installTimeout: { restart() { trace.push("timeout") } }
  })
  prepared(0)
  assert.deepEqual(trace, ["close", "poll", "timeout"])
  deferred.shift()()
  assert.equal(trace.at(-1), "launch")
  trace.length = 0
  prepared(1)
  assert.deepEqual(trace, [])
  assert.equal(deferred.length, 0)
  assert.equal(root.installing, false)
  assert.match(root.lastError, /Could not prepare/)
})

test("field resets preserve wire defaults and derive modes from saved geometry", () => {
  const baseline = { outputs: [{ key: "desk", width: 1920, height: 1080, refresh: 60 }] }
  for (const field of ["sdr_min_luminance", "sdr_max_luminance", "sdr_brightness", "sdr_saturation"])
    assert.deepEqual(Model.outputFieldResetEdit(baseline, "desk", field), { [field]: 0 })
  assert.deepEqual(Model.outputFieldResetEdit(baseline, "desk", "mode"), { mode: "1920x1080@60.00Hz" })
  const explicit = Model.clone(baseline)
  Object.assign(explicit.outputs[0], { bitdepth: 8, cm: "srgb", sdr_eotf: "default", sdr_brightness: 1, sdr_saturation: 1 })
  for (const field of ["bitdepth", "cm", "sdr_eotf", "sdr_brightness", "sdr_saturation"])
    assert.equal(Model.outputFieldChanged(explicit, baseline, "desk", field), false, field)
  for (const field of ["__proto__", "toString", "constructor"])
    assert.equal(Model.outputFieldResetEdit(baseline, "desk", field), null)
})

test("resets cannot disable the last display or change unrelated draft fields", () => {
  const edits = []
  const root = {
    selectedOutputKey: "desk",
    draftProfile: { outputs: [{ key: "desk", enabled: true, scale: 1.5, cm: "hdr" }] },
    profileDefaults: { outputs: [{ key: "desk", enabled: false, scale: 1, cm: "srgb" }] },
    editDraft(edit) { edits.push(JSON.parse(JSON.stringify(edit))) }
  }
  root.editOutput = panelFunction("editOutput", root)
  const reset = panelFunction("resetOutputField", root)
  reset("enabled")
  assert.equal(edits.length, 0)
  assert.match(root.lastError, /one display must stay enabled/)
  reset("scale")
  assert.deepEqual(edits, [{ output_key: "desk", scale: 1 }])
  assert.equal(root.draftProfile.outputs[0].cm, "hdr")
  assert.equal(root.profileDefaults.outputs[0].scale, 1)
})

test("current profile identity never hides a proven live match behind a stale override", () => {
  const document = { daemon: { running: true, profile_override: "Desk" },
    active_profile: { name: "TV" }, profiles: [{ name: "Desk" }, { name: "TV", active: true }] }
  assert.equal(Model.currentProfileName(document), "TV")
  document.active_profile = null
  assert.equal(Model.currentProfileName(document), "Desk")
  document.daemon.preview = { profile_name: "TV" }
  assert.equal(Model.currentProfileName(document), "")
  delete document.daemon.preview
  document.daemon.unmanaged = true
  assert.equal(Model.currentProfileName(document), "")
  delete document.daemon.unmanaged
  document.daemon.running = false
  assert.equal(Model.currentProfileName(document), "")
  document.daemon.running = true
  document.daemon.profile_override = "Deleted"
  assert.equal(Model.currentProfileName(document), "")
  assert.equal(Model.profileMatchLabel({ active: true }, false), "No match")
})

test("leaving an unchanged decimal field does not block its reset or lose precision", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const component = qml.slice(qml.indexOf("component DecimalField:"))
  const body = component.match(/onEditingFinished: \{([\s\S]*?)\n        }/)[1]
  const edits = []
  const context = vm.createContext({ text: "0.006", activeFocus: false,
    decimalField: { value: 0.0063, formatted() { return "0.006" }, modified(value) { edits.push(value) } },
    Qt: { callLater() {} } })
  const finish = vm.runInContext("(function() {" + body + "})", context)
  finish()
  assert.deepEqual(edits, [])
  context.text = "0.007"
  finish()
  assert.deepEqual(edits, [0.007])
  context.text = "invalid"
  finish()
  assert.equal(context.text, "0.006")
})

// Execute the actual QML handlers with a fake socket. This exercises message
// ordering without changing the running desktop's monitor configuration.
function previewGuard() {
  const qml = fs.readFileSync(path.join(__dirname, "..", "PreviewGuard.qml"), "utf8")
  const functions = qml.match(/^  function [\s\S]*?^  }/gm)
  const names = functions.map(source => source.match(/function (\w+)/)[1])
  const requests = []
  const state = { statusRevision: 0, pendingContexts: {}, requestSequence: 0, pendingMethods: {}, transactionId: "", profileName: "",
    deadline: "", seconds: 0, stage: "idle", actionPending: false, requestPending: false,
    saveOnCommit: false, draftApply: false, actionError: "", errorMessage: "",
    requestFinished() {}, previewFinished() {} }
  const root = new Proxy(state, {
    set(target, key, value) {
      const changed = target[key] !== value
      target[key] = value
      if (changed && qml.includes("on" + key[0].toUpperCase() + key.slice(1) + "Changed: root.statusRevision++"))
        root.statusRevision++
      return true
    }
  })
  Object.defineProperty(root, "opened", { get: () => root.stage !== "idle" })
  const socket = { connected: true, write(line) { requests.push(JSON.parse(line)) }, flush() {} }
  const context = vm.createContext({ root, Model, Picker: require("./script")("WorkspacePicker.js"), IdentifyModel: require("./script")("IdentifyModel.js"), backendSocket: socket,
    identifyOverlay: { clear() {}, show() {} }, Quickshell: { screens: [] },
    identifyTimeout: { restart() {}, stop() {} },
    Hyprland: { focusedMonitor: { name: "eDP-1" } },
    previewClock: { start() {}, stop() {} } })
  vm.runInContext(functions.join("\n") + "\nObject.assign(root, {" + names.join(",") + "})", context)
  return { root, socket, requests, receive(value) { root.handleMessage(JSON.stringify({ protocol_version: 1, ...value })) } }
}

test("successful coordinated save refreshes the editor baseline, failed saves do not", () => {
  for (const statusFirst of [false, true]) {
    const guard = previewGuard()
    let refreshed = 0
    const panel = {previewTransaction:"ours",previewPending:true,
      draftDirty:true,creatingProfile:true, activeProfile:"Desk",
      requestEditorState() { refreshed++ },normalizeWorkspaceCursor() {}}
    panel.clearPreview = panelFunction("clearPreview",panel,{previewTimer:{stop(){}}})
    const qml = fs.readFileSync(path.join(__dirname,"..","Panel.qml"),"utf8")
    const handler = qml.match(/function onPreviewFinished\(\) \{([^}]+)\}/)[1]
    guard.root.previewFinished = () => vm.runInNewContext(handler,{root:panel})
    guard.root.transactionId="ours"
    guard.root.saveOnCommit=true
    guard.root.stage="confirm"
    guard.root.keep()
    const id=guard.requests.at(-1).id
    guard.receive({type:"response",id,error:{message:"disk full"}})
    assert.equal(refreshed,0)
    assert.equal(panel.draftDirty,true)
    assert.equal(guard.root.transactionId,"ours")
    guard.root.keep()
    const retryId=guard.requests.at(-1).id
    if(statusFirst) guard.receive({type:"event",event:"status",data:{daemon:{}}})
    guard.receive({type:"response",id:retryId,result:{}})
    assert.equal(refreshed,1)
    assert.equal(panel.previewTransaction,"")
    panelFunction("updateEditor",panel,{Qt:{callLater(){}}})({
      profile:{name:"Desk",outputs:[]},profiles:[{name:"Desk",outputs:[]}],
      displays:[],source_profile:"Desk",workspace_plan:[]})
    assert.equal(panel.draftDirty,false)
    assert.equal(panel.creatingProfile,false)
    assert.equal(panel.sourceProfile,"Desk")
  }
})

test("the guard defaults to 30 seconds and preserves explicit legacy timeouts", () => {
  for (const [timeout, expected] of [[undefined, 30], [10, 10], [60, 60]]) {
    const guard = previewGuard()
    assert.equal(guard.root.startDraftPreview({ name: "Desk" }, timeout), true)
    assert.equal(guard.requests[0].params.timeout_seconds, expected)
  }
})

test("off and mirrored displays remain individually selectable with honest connection labels", () => {
  const profile = { outputs: [
    { key: "a", name: "Laptop", enabled: true },
    { key: "b", name: "Projector", enabled: false },
    { key: "c", name: "TV", enabled: true, mirror_of: "a" }
  ] }
  assert.deepEqual(Model.nonSpatialDisplays(profile, [{ key: "b" }], true), [
    { key: "b", name: "Projector", state: "Off" },
    { key: "c", name: "TV", state: "Not connected" }
  ])
  assert.equal(Model.nonSpatialDisplays(profile, [], false)[1].state, "Mirrors Laptop")
  assert.deepEqual(Model.nonSpatialDisplays(null, [], true), [])
})

test("profile deletion waits for confirmation and keeps the original target", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const functions = qml.match(/^  function (?:deleteSelectedSavedProfile|confirmProfileDelete)\([\s\S]*?^  }/gm)
  const requests = []
  let opened = false
  const root = { selectedSavedProfileName: "Laptop", previewTransaction: "", previewPending: false,
    send(method, params) { requests.push({ method, params: JSON.parse(JSON.stringify(params)) }) } }
  const context = vm.createContext({ root, deleteConfirmation: { open() { opened = true } } })
  vm.runInContext(functions.join("\n") + "\nObject.assign(root, { deleteSelectedSavedProfile, confirmProfileDelete })", context)
  root.deleteSelectedSavedProfile()
  assert.equal(opened, true)
  assert.equal(requests.length, 0)
  root.selectedSavedProfileName = "Other"
  root.confirmProfileDelete()
  assert.deepEqual(requests, [{ method: "delete", params: { name: "Laptop" } }])
  root.confirmProfileDelete()
  assert.equal(requests.length, 1)
})

test("the guard leaves TUI previews alone and adopts abandoned previews", () => {
  const guard = previewGuard()
  const preview = { transaction_id: "tui", deadline: new Date(Date.now() + 10000).toISOString(), profile_name: "Desk", reclaimable: false }
  guard.receive({ type: "event", event: "status", data: { daemon: { preview } } })
  assert.equal(guard.root.opened, false)
  guard.receive({ type: "event", event: "status", data: { daemon: { preview: { ...preview, reclaimable: true } } } })
  assert.equal(guard.root.stage, "confirm")
  assert.equal(guard.root.keep(), true)
  assert.equal(guard.requests[0].method, "commit")
  assert.equal(guard.requests[0].params.transaction_id, "tui")
})

test("old status and subscribe replies cannot remove a preview recovered from a newer event", () => {
  for (const method of ["status", "subscribe"]) {
    for (const action of ["keep", "revert"]) {
      const guard = previewGuard()
      const id = guard.root.send(method, {})
      const preview = { transaction_id: "recovered", reclaimable: true,
        deadline: new Date(Date.now() + 30000).toISOString() }
      // Events can overtake a slow read; responses on this socket stay ordered.
      guard.receive({ type: "event", event: "status", data: { daemon: { preview } } })
      guard.receive({ type: "response", id, result: { daemon: {} } })
      assert.equal(guard.root.transactionId, "recovered", method)
      assert.equal(guard.root.stage, "confirm", method)
      assert.equal(guard.root[action](), true)
      assert.equal(guard.requests.at(-1).params.transaction_id, "recovered")
    }
  }
})

test("an old status reply cannot resurrect a preview ended by a newer event", () => {
  const guard = previewGuard()
  const preview = { transaction_id: "finished", reclaimable: true }
  guard.receive({ type: "event", event: "status", data: { daemon: { preview } } })
  const id = guard.root.send("status", {})
  guard.receive({ type: "event", event: "status", data: { daemon: {} } })
  guard.receive({ type: "response", id, result: { daemon: { preview } } })
  assert.equal(guard.root.transactionId, "")
  assert.equal(guard.root.opened, false)
})

test("status reads remain usable when no event or preview transition supersedes them", () => {
  const guard = previewGuard()
  const id = guard.root.send("subscribe", {})
  guard.receive({ type: "response", id, result: { daemon: {
    preview: { transaction_id: "current", reclaimable: true }
  } } })
  assert.equal(guard.root.transactionId, "current")
  const settled = guard.root.send("status", {})
  guard.receive({ type: "response", id: settled, result: { daemon: {} } })
  assert.equal(guard.root.opened, false)
})

test("a local preview remains pending when its earlier status read returns in socket order", () => {
  const guard = previewGuard()
  const read = guard.root.send("status", {})
  guard.root.startDraftPreview({ name: "Desk" }, 30)
  const preview = guard.requests.at(-1).id
  guard.receive({ type: "response", id: read, result: { daemon: {} } })
  assert.equal(guard.root.requestPending, true)
  assert.equal(guard.root.stage, "applying")
  guard.receive({ type: "response", id: preview, result: { id: "ours" } })
  assert.equal(guard.root.transactionId, "ours")
  assert.equal(guard.root.stage, "confirm")
})

test("status arriving before the preview response cannot steal ownership or unlock a pending commit", () => {
  const guard = previewGuard()
  const deadline = new Date(Date.now() + 10000).toISOString()
  assert.equal(guard.root.startDraftPreview({ name: "Desk" }, 10), true)
  const preview = { transaction_id: "ours", deadline, profile_name: "Desk", save_on_commit: true, reclaimable: false }
  const status = { type: "event", event: "status", data: { daemon: { preview } } }
  guard.receive(status)
  assert.equal(guard.root.transactionId, "")
  guard.receive({ type: "response", id: guard.requests[0].id, result: { id: "ours", deadline } })
  assert.equal(guard.root.transactionId, "ours")
  assert.equal(guard.root.keep(), true)
  guard.receive(status)
  assert.equal(guard.root.keep(), false)
  assert.equal(guard.requests.filter(request => request.method === "commit").length, 1)
  guard.receive({ type: "response", id: guard.requests[1].id, result: {} })
  assert.equal(guard.root.opened, false)
})

test("a failed confirmation remains actionable and shows the backend error", () => {
  const guard = previewGuard()
  guard.root.syncPreview({ transaction_id: "orphan", reclaimable: true })
  guard.root.keep()
  guard.receive({ type: "response", id: guard.requests[0].id, error: { message: "could not save profile" } })
  assert.equal(guard.root.actionPending, false)
  assert.equal(guard.root.actionError, "could not save profile")
  assert.equal(guard.root.revert(), true)
  assert.equal(guard.requests[1].method, "revert")
})

test("installation and upgrades use a presented AUR flow, restart the daemon, and open a centered TUI", () => {
  assert.deepEqual(Model.installProcessArgs(), [
    "omarchy",
    "launch",
    "floating",
    "terminal",
    "with",
    "presentation",
    "rm -f \"$XDG_RUNTIME_DIR/hyprmoncfg-panel-install.failed\" \"$XDG_RUNTIME_DIR/hyprmoncfg-panel-install.complete\"; status=0; if pacman -Q hyprmoncfg-bin >/dev/null 2>&1; then yay -S --needed --cleanafter hyprmoncfg-bin; elif pacman -Q hyprmoncfg >/dev/null 2>&1; then yay -S --needed --cleanafter hyprmoncfg; elif pacman -Q hyprmoncfg-git >/dev/null 2>&1; then yay -S --needed --cleanafter hyprmoncfg-git; else omarchy pkg aur add hyprmoncfg-bin; fi && systemctl --user enable hyprmoncfgd.service && systemctl --user restart hyprmoncfgd.service && setsid -f gtk-launch hyprmoncfg-omarchy >/dev/null 2>&1 || status=$?; if (( status == 0 )); then : > \"$XDG_RUNTIME_DIR/hyprmoncfg-panel-install.complete\"; else printf '%s\\n' \"$status\" > \"$XDG_RUNTIME_DIR/hyprmoncfg-panel-install.failed\"; fi; (exit \"$status\")"
  ])
  assert.doesNotMatch(Model.installCommand(), /--noconfirm/)
})

test("installation completion and failure are observable and cannot leave the panel spinning forever", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /hyprmoncfg-panel-install\.failed/)
  assert.match(qml, /hyprmoncfg-panel-install\.complete/)
  assert.match(qml, /id: installPreparationProcess/)
  assert.match(qml, /root\.installing && exitCode === 2/)
  assert.match(qml, /exitCode === 3 && root\.installing/)
  assert.match(qml, /id: installTimeout/)
  assert.match(qml, /interval: 300000/)
  assert.doesNotMatch(Model.installCommand(), /&\s*$/)
})

test("background installation probes keep the resolved update screen stable", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /property bool installationStateKnown: false/)
  assert.match(qml, /if \(!root\.installationStateKnown\) root\.checkingInstallation = true/)
  assert.match(qml, /if \(exitCode === 3 && root\.installing\) return/)
  assert.match(qml, /root\.installed = probedInstalled/)
  assert.ok(qml.indexOf("root.installed = probedInstalled") > qml.indexOf("if (root.installing && !probedCompatible)"))
})

test("missing hyprmoncfg gets a focused onboarding screen", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /Install hyprmoncfg to manage monitor layouts\./)
  assert.match(qml, /Update hyprmoncfg to use the visual editor\./)
  assert.match(qml, /visible: !root\.compatible && !root\.checkingInstallation/)
  assert.match(qml, /selected: !root\.installed/)
})

test("the layout editor delegates window behavior to the packaged desktop launcher", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /\["gtk-launch", "hyprmoncfg-omarchy"\]/)
  assert.doesNotMatch(qml, /TUI\.float/)
  assert.doesNotMatch(qml, /--app-id=hyprmoncfg/)
})

test("IPC envelopes require protocol version one", () => {
  assert.deepEqual(Model.parseEnvelope('{"type":"event","protocol_version":1,"event":"status"}'), {
    type: "event",
    protocol_version: 1,
    event: "status"
  })
  assert.equal(Model.parseEnvelope('{"type":"event","protocol_version":2}'), null)
  assert.equal(Model.parseEnvelope("nope"), null)
})

test("a confirmed manual override is current when duplicate profile states are ambiguous", () => {
  const document = {
    daemon: { running: true, profile_override: "Test" },
    active_profile: null,
    profiles: [
      { name: "Test", active: false, recommended: false, match_score: 300 },
      { name: "adamc-system-default", active: false, recommended: true, match_score: 300 }
    ]
  }

  assert.equal(Model.currentProfileName(document), "Test")
  assert.equal(Model.profileIsCurrent(document.profiles[0], document), true)
  assert.equal(Model.profileIsCurrent(document.profiles[1], document), false)
  assert.equal(Model.profileMatchLabel(document.profiles[0], true), "Active · score 300")
})

test("version compatibility requires a known release", () => {
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.12.0 (abc)", "1.12.0"), true)
  assert.equal(Model.versionAtLeast("hyprmoncfg v1.12.3", "1.12.0"), true)
  assert.equal(Model.versionAtLeast("hyprmoncfg dev", "1.12.0"), false)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.11.1", "1.12.0"), false)
  assert.equal(Model.versionAtLeast("not installed", "1.12.0"), false)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.19.0-rc.0", "1.19.0-rc.1"), false)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.19.0-rc.1", "1.19.0-rc.1"), true)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.19.0", "1.19.0-rc.1"), true)
  assert.equal(Model.versionAtLeast("hyprmoncfg 1.19.0-beta.9", "1.19.0-rc.1"), false)
})

test("layout display data comes from daemon status and matches TUI labels", () => {
  const displays = Model.layoutDisplays([{
    name: "eDP-1",
    description: "Samsung Display Corp. ATNA60CL10-0",
    make: "Samsung Display Corp.",
    model: "ATNA60CL10-0",
    mode: "2880x1800@120.00Hz",
    scale: 1.5,
    internal: true,
    focused: true,
    enabled: true,
    x: 3840,
    y: 0,
    logical_width: 1920,
    logical_height: 1200
  }], [{ name: "fallback" }])

  assert.equal(displays.length, 1)
  assert.equal(Model.displayModelLabel(displays[0]), "Internal · Samsung Display Corp. ATNA60CL10-0")
  assert.equal(Model.displayModelLabel(displays[0], true), "Internal · ATNA60CL10-0")
  assert.equal(Model.displayDetailLabel(displays[0]), "2880x1800@120Hz  1.5x")
})

test("layout preview preserves relative placement", () => {
  const bounds = Model.layoutBounds([
    { x: 0, y: 0, width: 200, height: 100 },
    { x: 200, y: 50, width: 100, height: 100 }
  ])
  const left = Model.layoutRect({ x: 0, y: 0, width: 200, height: 100 }, bounds, 330, 140, 10)
  const right = Model.layoutRect({ x: 200, y: 50, width: 100, height: 100 }, bounds, 330, 140, 10)

  assert.equal(left.x, 45)
  assert.equal(left.width, 160)
  assert.equal(right.x, 205)
  assert.equal(right.y, 50)
})

test("keyboard navigation wraps outputs and profiles like the TUI", () => {
  const profile = { outputs: [
    { key: "left" },
    { key: "right" },
    { key: "projector" }
  ] }
  const profiles = [{ name: "Desk" }, { name: "Laptop" }]

  assert.equal(Model.adjacentOutputKey(profile, "left", -1), "projector")
  assert.equal(Model.adjacentOutputKey(profile, "projector", 1), "left")
  assert.equal(Model.adjacentProfileName(profiles, "Desk", -1), "Laptop")
  assert.equal(Model.adjacentProfileName(profiles, "Laptop", 1), "Desk")
  assert.equal(Model.cycleOptionValue([
    { value: "manual" },
    { value: "sequential" },
    { value: "interleave" }
  ], "manual", -1), "interleave")
})

test("Alt-arrow snapping matches the TUI's nearest-monitor placement", () => {
  const profile = { outputs: [
    {
      key: "selected", enabled: true, width: 2560, height: 1440,
      scale: 2, transform: 0, x: 2000, y: 300
    },
    {
      key: "near", enabled: true, width: 1920, height: 1080,
      scale: 1, transform: 0, x: 0, y: 0
    },
    {
      key: "far", enabled: true, width: 3840, height: 2160,
      scale: 1, transform: 0, x: 7000, y: 0
    },
    {
      key: "mirror", enabled: true, mirror_of: "near", width: 1920,
      height: 1080, scale: 1, x: 1900, y: 0
    }
  ] }

  assert.deepEqual(Model.snapOutputPosition(profile, "selected", "right"), {
    x: 1920,
    y: 180
  })
  assert.deepEqual(Model.snapOutputPosition(profile, "selected", "up"), {
    x: 320,
    y: -720
  })
  assert.equal(Model.snapOutputPosition({ outputs: [profile.outputs[0]] }, "selected", "left"), null)
})

test("editor layout derives logical geometry without losing profile fields", () => {
  const profile = {
    name: "Desk",
    outputs: [{
      key: "desk-panel",
      name: "DP-1",
      make: "Example",
      model: "Panel",
      enabled: true,
      mode: "3840x2160@120.00Hz",
      width: 3840,
      height: 2160,
      scale: 1.5,
      transform: 0,
      x: 100,
      y: 40,
      icc: "/profiles/desk.icc"
    }]
  }
  const displays = Model.profileLayoutDisplays(profile, [{ key: "desk-panel", focused: true }])

  assert.equal(displays.length, 1)
  assert.equal(displays[0].width, 2560)
  assert.equal(displays[0].height, 1440)
  assert.equal(displays[0].focused, true)
  assert.equal(Model.displayScaleLayoutLabel(displays[0]), "1.5x = 2560x1440")
  assert.equal(profile.outputs[0].icc, "/profiles/desk.icc")
})

test("brightness follows the selected connected display without becoming profile state", () => {
  const profile = { outputs: [
    { key: "desk", name: "DP-1", make: "Microstep", model: "MPG321UR-QD", enabled: true },
    { key: "laptop", name: "eDP-1", make: "Samsung", model: "Panel", enabled: false }
  ] }
  const displays = [{ key: "desk" }, { key: "laptop" }]

  assert.deepEqual(Model.brightnessTarget(profile, "desk", displays), {
    connector: "DP-1",
    label: "Microstep MPG321UR-QD"
  })
  assert.deepEqual(Model.brightnessTarget(profile, "laptop", displays), { connector: "", label: "" })
  assert.deepEqual(Model.brightnessTarget(profile, "missing", displays), { connector: "", label: "" })
  assert.equal(Model.clampBrightness(0), 1)
  assert.equal(Model.clampBrightness(42.6), 43)
  assert.equal(Model.clampBrightness(120), 100)
  assert.equal(Object.hasOwn(profile.outputs[0], "brightness"), false)
})

test("expanded header keeps secondary actions together and setup status in the footer", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const nav = qml.slice(qml.indexOf("id: editorNav"), qml.indexOf("id: previewBanner"))
  assert.doesNotMatch(nav, /Current setup|profileStatusTitle|profileAutomatic/)
  assert.match(nav, /id: openTuiButton[\s\S]*?implicitHeight: identifyAllButton.implicitHeight/)
  assert.match(nav, /id: openTuiButton[\s\S]*?onClicked: root.launchTui\(\)/)
  assert.match(qml, /id: expandedProfileStatus/)
  assert.doesNotMatch(qml, /Best match for this setup/)
})

test("hardware inspector shows every field directly and only Identify is an action", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "MonitorInfo.qml"), "utf8")
  assert.match(qml, /model: root\.info\.basic\.concat\(root\.info\.details\)/)
  assert.doesNotMatch(qml, /detailsExpanded|More details|Less details/)
  assert.equal((qml.match(/Button\s*\{/g) || []).length, 1)
  assert.match(qml, /text: "Identify"/)
})

test("expanded profile and workspace panes use daemon-owned documents", () => {
  const editor = { profiles: [
    { name: "Desk", outputs: [{ key: "desk" }], workspaces: { enabled: true, strategy: "sequential", max_workspaces: 8 } },
    { name: "Laptop", outputs: [{ key: "laptop" }] }
  ] }
  const status = { profiles: [
    { name: "Desk", active: true, match_score: 200 },
    { name: "Laptop", match_score: 80 }
  ] }

  assert.equal(Model.savedProfileByName(editor, "Desk").outputs[0].key, "desk")
  assert.equal(Model.profileSummaryByName(status, "Desk").active, true)
  editor.profile_workspace_plans = {
    Desk: [{ output_key: "desk", output_name: "Desk display", workspaces: ["1", "2"] }]
  }
  assert.deepEqual(Model.profileWorkspacePlan(editor, "Desk"), editor.profile_workspace_plans.Desk)
  assert.deepEqual(Model.profileWorkspacePlan(editor, "Missing"), [])
  assert.equal(Model.profileWorkspaceSummary(editor.profiles[0]), "Sequential · 8 workspaces")
  assert.deepEqual(Model.workspacePlanRows([
    { output_key: "desk", output_name: "Desk display", workspaces: ["1", "2"] }
  ]), [{ key: "desk", name: "Desk display", workspaces: "1, 2", ids: "1, 2", slots: false }])

  const detailed = {
    name: "Desk",
    outputs: [
      { key: "desk", name: "DP-1", make: "Microstep", model: "MPG321UR-QD", enabled: true },
      { key: "laptop", name: "eDP-1", make: "Samsung", model: "ATNA", enabled: false }
    ]
  }
  assert.deepEqual(Model.workspacePlanRows([
    { output_key: "desk", output_name: "DP-1", workspaces: ["1", "2"] }
  ], detailed), [{ key: "desk", name: "Microstep MPG321UR-QD", workspaces: "1, 2", ids: "1, 2", slots: false }])
  assert.equal(Model.outputDisplayLabel(detailed, "laptop"), "Samsung ATNA")
  assert.equal(Model.profileMatchLabel({ active: true, match_score: 150 }), "Active · score 150")
  assert.deepEqual(Model.profileMatchReasonRows({
    match_score: 150,
    match_reasons: [
      { kind: "connected", count: 1, points: 100 },
      { kind: "connected_kept_off", count: 1, points: 50 }
    ]
  }), [
    { value: "+100   1 display connected", positive: true },
    { value: "+50   1 display connected, kept off", positive: true }
  ])
  assert.deepEqual(Model.profileHiddenDisplayRows(detailed), [
    { label: "Kept off", value: "Samsung ATNA" }
  ])
})

test("manual workspace assignments materialize the visible plan", () => {
  const profile = {
    outputs: [
      { key: "desk", name: "DP-1", make: "Dell", model: "Desk", enabled: true },
      { key: "side", name: "HDMI-A-1", make: "LG", model: "Side", enabled: true }
    ],
    workspaces: {
      strategy: "sequential",
      max_workspaces: 6,
      group_size: 3,
      monitor_order: ["desk", "side"]
    }
  }
  const rules = Model.manualWorkspaceRulesFromPlan([
    { output_key: "desk", workspaces: ["1", "2", "3"] },
    { output_key: "side", workspaces: ["4", "5", "6"] }
  ], profile)

  assert.equal(rules.length, 6)
  assert.deepEqual(rules.map(rule => rule.output_key), ["desk", "desk", "desk", "side", "side", "side"])
  assert.equal(rules[0].default, true)
  assert.equal(rules[0].persistent, true)
  assert.equal(rules[1].default, false)
  assert.equal(rules[3].default, true)

  const disabledPlanRules = Model.manualWorkspaceRulesFromPlan([], profile)
  assert.deepEqual(disabledPlanRules.map(rule => rule.output_key),
    ["desk", "desk", "desk", "side", "side", "side"])

  profile.workspaces.rules = rules
  assert.deepEqual(Model.manualWorkspaceRows(profile).slice(0, 2), [
    { workspace: "1", output_key: "desk", display_name: "Dell Desk" },
    { workspace: "2", output_key: "desk", display_name: "Dell Desk" }
  ])
})

test("manual workspace assignments cycle displays and resize numbered rules", () => {
  const profile = {
    outputs: [
      { key: "off", name: "eDP-1", enabled: false },
      { key: "desk", name: "DP-1", enabled: true },
      { key: "mirror", name: "DP-2", enabled: true, mirror_of: "desk" },
      { key: "side", name: "HDMI-A-1", enabled: true }
    ],
    workspaces: { monitor_order: ["off", "desk", "mirror", "side"] }
  }
  const initial = [
    { workspace: "2", output_key: "desk", output_name: "DP-1" },
    { workspace: "1", output_key: "desk", output_name: "DP-1" },
    { workspace: "special:music", output_key: "side", output_name: "HDMI-A-1" }
  ]

  assert.deepEqual(Model.manualWorkspaceTargetKeys(profile), ["desk", "side"])
  const moved = Model.cycleManualWorkspaceRule(initial, profile, 1, 1)
  assert.equal(moved[1].workspace, "2")
  assert.equal(moved[1].output_key, "side")
  assert.equal(moved[0].default, true)
  assert.equal(moved[1].default, true)

  const grown = Model.resizeManualWorkspaceRules(moved, profile, 3)
  assert.deepEqual(grown.map(rule => rule.workspace), ["1", "2", "3", "special:music"])
  assert.equal(grown[2].output_key, "desk")
  assert.equal(Model.manualWorkspaceCount({ max_workspaces: 9, rules: grown }), 3)

  const shrunk = Model.resizeManualWorkspaceRules(grown, profile, 2)
  assert.deepEqual(shrunk.map(rule => rule.workspace), ["1", "2", "special:music"])
})

test("workspace planning has no legacy 10 or 30 workspace ceiling", () => {
  const profile = {
    outputs: [
      { key: "desk", name: "DP-1", enabled: true },
      { key: "side", name: "HDMI-A-1", enabled: true }
    ],
    workspaces: {
      strategy: "sequential",
      max_workspaces: 64,
      group_size: 40,
      monitor_order: ["desk", "side"]
    }
  }

  const generated = Model.manualWorkspaceRulesFromPlan([], profile)
  assert.equal(generated.length, 64)
  assert.deepEqual(generated.slice(0, 40).map(rule => rule.output_key),
    Array(40).fill("desk"))
  assert.deepEqual(generated.slice(40).map(rule => rule.output_key),
    Array(24).fill("side"))

  const resized = Model.resizeManualWorkspaceRules([], profile, 64)
  assert.equal(resized.length, 64)

  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /readonly property int workspaceValueMaximum: 2147483647/)
  assert.equal((qml.match(/to: root\.workspaceValueMaximum/g) || []).length, 2)
  assert.doesNotMatch(qml, /to: (10|30)\b/)
})

test("the daemon's exact display match drives contextual profile onboarding", () => {
  const exact = { name: "Desk", exact_display_match: true, recommended: true }
  const activeExact = { name: "Desk fallback", exact_display_match: true, active: true }
  const partial = { name: "Laptop", exact_display_match: false, recommended: false }

  assert.equal(Model.exactDisplayProfile({ profiles: [partial, activeExact, exact] }), exact)
  assert.equal(Model.exactDisplayProfile({ profiles: [partial, activeExact] }), activeExact)
  assert.equal(Model.exactDisplayProfile({ profiles: [partial] }), null)
})

test("editor options stay compact and only offer applicable profiles", () => {
  const scales = Model.scaleOptions([{ key: "panel", scale_options: [1, 1.33333, 2] }], "panel", 1.5)
  assert.deepEqual(scales, [
    { value: "1", label: "1x", sharp: true },
    { value: "1.33333", label: "1.33x", sharp: true },
    { value: "1.5", label: "1.5x", sharp: true },
    { value: "2", label: "2x", sharp: true }
  ], "without a scale_info verdict nothing is marked")

  const profiles = Model.profileOptions({ profiles: [
    { name: "Desk", connected_enabled_outputs: 2, active: true },
    { name: "Projector", connected_enabled_outputs: 0 },
    { name: "Gaming", connected_enabled_outputs: 1, recommended: true }
  ] })
  assert.deepEqual(profiles, [
    { value: "Desk", label: "Desk · active" },
    { value: "Gaming", label: "Gaming · best match" }
  ])
})

test("individual output fields reset to the loaded profile values", () => {
  const defaults = {
    outputs: [{
      key: "desk",
      mode: "3440x1440@165.00Hz",
      scale: 1,
      bitdepth: 10,
      cm: "hdredid",
      sdr_brightness: 1,
      sdr_saturation: 1,
      min_luminance: 0.055,
      max_luminance: 456,
      supports_hdr: 0
    }]
  }
  const draft = Model.clone(defaults)
  draft.outputs[0].scale = 1.25
  draft.outputs[0].sdr_brightness = 1.35
  draft.outputs[0].supports_hdr = 1

  assert.equal(Model.outputFieldChanged(draft, defaults, "desk", "scale"), true)
  assert.equal(Model.outputFieldChanged(draft, defaults, "desk", "sdr_brightness"), true)
  assert.equal(Model.outputFieldChanged(draft, defaults, "desk", "supports_hdr"), true)
  assert.equal(Model.outputFieldChanged(draft, defaults, "desk", "cm"), false)
  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "scale"), { scale: 1 })
  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "sdr_brightness"), {
    sdr_brightness: 1
  })
  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "supports_hdr"), {
    supports_hdr: 0
  })
})

test("field reset restores neutral or auto-detected values omitted from a profile", () => {
  const defaults = { outputs: [{ key: "desk" }] }
  const draft = {
    outputs: [{
      key: "desk",
      max_luminance: 1000,
      max_avg_luminance: 600,
      icc: "/profiles/desk.icc"
    }]
  }

  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "max_luminance"), {
    max_luminance: 0
  })
  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "max_avg_luminance"), {
    max_avg_luminance: 0
  })
  assert.deepEqual(Model.outputFieldResetEdit(defaults, "desk", "icc"), { icc: "" })
  assert.equal(Model.outputFieldChanged(draft, defaults, "missing", "icc"), false)
  assert.equal(Model.outputFieldResetEdit(defaults, "desk", "not_a_field"), null)
})

test("workspace preview is rendered from the daemon plan", () => {
  const plan = [
    { output_key: "left", workspaces: ["1", "2", "3", "4"] },
    { output_key: "right", workspaces: ["5", "6", "7", "8"] }
  ]
  assert.equal(Model.workspaceText(plan, "right"), "5, 6, 7, 8")
  assert.equal(Model.workspaceText(plan, "missing"), "")
})

test("bar icon stays legible through transient daemon restarts", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "BarWidget.qml"), "utf8")
  assert.doesNotMatch(qml, /text: "H"/)
  assert.doesNotMatch(qml, /slotSize: Style\.bar\.statusSlot/)
  assert.match(qml, /text: root\.monitorCount > 1 \? "󰍺" : "󰍹"/)
  assert.match(qml, /dimmed: root\.barIconDimmed/)
  assert.doesNotMatch(qml, /dimmed: !root\.backendConnected/)
  assert.match(qml, /connected: root\.backendConnected/)
  const icon = fs.readFileSync(path.join(__dirname, "..", "DisplayIcon.qml"), "utf8")
  assert.match(icon, /visible: root\.connected/)
  assert.match(icon, /text: "󰄬"/)
  assert.match(icon, /color: Commons\.Color\.accent/)
})

test("the update call to action uses a plain refresh icon", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /iconText: root\.installed \? "󰚰" : "󰏔"/)
  assert.match(qml, /selected: !root\.installed/)
})

test("the panel header uses the clear managed check at hero scale", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /DisplayIcon \{\s+id: compactHeroIcon/)
  assert.match(qml, /connected: root\.backendConnected/)
  const icon = fs.readFileSync(path.join(__dirname, "..", "DisplayIcon.qml"), "utf8")
  assert.match(icon, /visible: root\.connected/)
  assert.match(icon, /text: "󰄬"/)
  assert.match(icon, /color: Commons\.Color\.accent/)
  assert.match(qml, /text: "hyprmoncfg"/)
})

test("the panel hands monitor management over, not the user service", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /text: "MONITOR MANAGEMENT"/)
  assert.match(qml, /label: "Managed by hyprmoncfg"/)
  assert.match(qml, /Switch layouts on monitor, lid, and resume events/)
  assert.match(qml, /if \(root\.managedChecked && root\.profileAutomatic\)/)
  assert.match(qml, /Owns and applies monitor configuration/)
  assert.match(qml, /Read-only: display configuration is controlled elsewhere/)
  // Turning management on starts the unit and claims the displays.
  assert.match(qml, /systemctl --user enable --now hyprmoncfgd\.service && hyprmoncfg manage/)
  // Turning it off hands the config back and leaves the unit alone. Stopping
  // the daemon never removed hyprmoncfg's include, so the generated rules kept
  // loading last and kept winning.
  assert.match(qml, /\["hyprmoncfg", "unmanage"\]/)
  assert.doesNotMatch(qml, /"disable", "--now"/)
  assert.match(qml, /\["systemctl", "--user", "is-enabled", "--quiet", "hyprmoncfgd\.service"\]/)
  assert.match(qml, /\["systemctl", "--user", "is-active", "--quiet", "hyprmoncfgd\.service"\]/)
  assert.doesNotMatch(qml, /set_automation/)
  assert.doesNotMatch(qml, /automaticSwitching/)
  assert.doesNotMatch(qml, /settings\.json/)
  assert.match(qml, /serviceActionPending && !serviceProcess\.running/)
  // Only the managed direction can be confirmed from systemctl now. Handing the
  // displays back leaves the unit enabled and active, so that direction is
  // confirmed by the daemon reporting itself unmanaged.
  assert.match(qml, /root\.serviceTargetManaged\s*&& root\.serviceEnabled\s*&& root\.serviceActive/)
  assert.match(qml, /root\.serviceTargetManaged === !unmanaged/)
  assert.match(qml, /daemon\.unmanaged/)
})

test("each monitor discovers management started from another panel", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /id: serviceDiscoveryTimer/)
  assert.match(qml, /interval: 2000/)
  assert.match(qml, /running: root\.compatible && !root\.backendConnected && !root\.serviceActionPending/)
  assert.match(qml, /onTriggered: root\.checkServiceState\(\)/)
})

test("the panel has management-first compact mode and a TUI-shaped expanded mode", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /property bool expanded: false/)
  // Compact keeps its 430 width; expanded is content-sized by Model.expandedPanelLayout.
  assert.match(qml, /panel\.fittedContentWidth\(root\.appliedPanelWidth \+ root\.panelHorizontalInset\)\s+: panel\.fittedContentWidth\(Style\.space\(430\)\)/)
  assert.match(qml, /\? panel\.fittedContentHeight\(root\.appliedPanelHeight\)\s+: panel\.fittedContentHeight\(root\.compactLayout\.height\)/)
  assert.match(qml, /readonly property var panelLayout: Model\.expandedPanelLayout\(\{/)
  assert.doesNotMatch(qml, /Style\.space\(780\)/)
  assert.doesNotMatch(qml, /Style\.space\(root\.expanded \? 1120 : 430\)/)
  assert.doesNotMatch(qml, /ScrollView \{/)
  assert.match(qml, /id: compactColumn/)
  assert.match(qml, /id: expandedEditor/)
  assert.match(qml, /label: "1  " \+ "Layout"/)
  assert.match(qml, /label: "2  " \+ "Workspaces"/)
  assert.match(qml, /label: "3  " \+ "Profiles"/)
  // Stages carry no pane title: the drawn screens are the heading.
  assert.match(qml, /id: layoutPane[\s\S]*?title: ""/)
  assert.match(qml, /MonitorInfo \{/)
  assert.doesNotMatch(qml, /title: "Display  -  Color"/)
  assert.match(qml, /title: "Saved Profiles"/)
  assert.match(qml, /title: "Workspace Planner"/)
  assert.match(qml, /DisplayCanvas \{/)
  assert.match(qml, /root\.editOutput\(\{ mode: value \}\)/)
  assert.match(qml, /root\.changeWorkspaceStrategy\(value\)/)
  assert.match(qml, /"WORKSPACE → DISPLAY"/)
  assert.match(qml, /root\.moveManualWorkspace\(index, -1\)/)
  assert.match(qml, /root\.moveManualWorkspace\(index, 1\)/)
  assert.match(qml, /function ensureManualWorkspaceRules\(\)/)
  assert.match(qml, /selectedKey: root\.selectedWorkspaceDisplayKey/)
  assert.doesNotMatch(qml, /full TUI remains available for editing individual rules/)
  assert.doesNotMatch(qml, /text: "Preview profile"/)
  assert.match(qml, /centerOnBar: false/)
  assert.match(qml, /fontSize: Style\.font\.caption/)
  assert.doesNotMatch(qml, /ProfileRow/)
  assert.match(qml, /match_score/)
})

test("the inspectors use standards-based colour terms and per-field profile resets", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const dropdown = fs.readFileSync(path.join(__dirname, "..", "PanelDropdown.qml"), "utf8")

  for (const label of [
    "COLOR DEPTH (BPC)",
    "COLOR SPACE / EOTF",
    "SDR LUMINANCE SCALE",
    "SDR SATURATION SCALE",
    "SDR BLACK LEVEL (cd/m²)",
    "SDR WHITE LEVEL (cd/m²)",
    "SDR EOTF",
    "DISPLAY BLACK (cd/m²)",
    "DISPLAY PEAK (cd/m²)",
    "MAX FRAME-AVERAGE (cd/m²)",
    "WCG CAPABILITY",
    "HDR CAPABILITY",
    "ICC DEVICE PROFILE"
  ]) assert.match(qml, new RegExp(label.replace(/[()²/]/g, "\\$&")))

  assert.doesNotMatch(qml, /bpc =|EOTF =|PQ =|WCG =|A reset button appears/)
  assert.match(qml, /tooltipText: "Bits per color component\."/)
  assert.match(qml, /tooltipText: "Color space and electro-optical transfer function\."/)
  assert.match(qml, /tooltipText: "Override wide color gamut support\."/)
  assert.match(qml, /tooltipText: "All display luminance values at 0: use EDID\."/)
  assert.match(qml, /BT\.2020 \+ PQ \(HDR\)/)
  assert.match(qml, /EDID primaries \+ PQ/)
  assert.match(qml, /function resetOutputField\(field\)/)
  // Every one of the 21 per-display fields keeps its individual reset: 19 through
  // the control's own reset action (dropdowns, segmented, decimal and coordinate
  // fields), 2 as standalone buttons (Enabled toggle, ICC path).
  assert.equal((qml.match(/resetVisible: root\.outputFieldChanged/g) || []).length, 19)
  assert.equal((qml.match(/onResetRequested: root\.resetOutputField/g) || []).length, 18)
  // Rotation resets its transform and Auto together.
  assert.match(qml, /onResetRequested: root\.resetRotation\(\)/)
  assert.match(qml, /resetVisible: root\.outputFieldChanged\("transform"\) \|\| root\.outputFieldChanged\("rotation_auto"\)/)
  assert.equal((qml.match(/visible: root\.outputFieldChanged/g) || []).length, 2)
  assert.equal((qml.match(/onClicked: root\.resetOutputField/g) || []).length, 2)
  for (const field of ["enabled", "mode", "scale", "vrr", "x", "y", "mirror_of", "bitdepth", "cm",
    "sdr_brightness", "sdr_saturation", "sdr_min_luminance", "sdr_max_luminance", "sdr_eotf", "min_luminance",
    "max_luminance", "max_avg_luminance", "supports_wide_color", "supports_hdr", "icc"])
    assert.match(qml, new RegExp("root\\.resetOutputField\\(\"" + field + "\"\\)"), field)
  assert.match(qml, /visible: root\.outputFieldChanged\("icc"\)/)
  assert.match(qml, /onClicked: root\.resetOutputField\("icc"\)/)
  assert.match(dropdown, /signal resetRequested\(\)/)
  assert.match(dropdown, /tooltipText: root\.resetTooltip/)
})

test("both inspector forms stay inside a scrollable viewport below the tabs", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const viewport = fs.readFileSync(path.join(__dirname, "..", "InspectorViewport.qml"), "utf8")
  const start = qml.indexOf("                InspectorViewport {")
  const end = qml.indexOf("\n                }", start)
  const inspector = qml.slice(start, end)
  assert.match(inspector, /anchors.top: inspectorTabs.bottom/)
  assert.match(inspector, /anchors.bottom: parent.bottom/)
  assert.match(inspector, /id: displayControls/)
  assert.match(inspector, /id: colorControls/)
  assert.match(inspector, /id: iccProfileInput/)
  assert.match(inspector, /formHeight: root.inspectorPage === "display"/)
  assert.match(inspector, /currentField: root.keyboardLayoutPane === root.inspectorPage/)
  assert.match(inspector, /onPageChanged: contentY = 0/)
  assert.match(inspector, /!inspectorViewport.moving/)
  assert.match(viewport, /clip: true/)
  assert.match(viewport, /ScrollBar.vertical: ScrollBar/)
  assert.match(viewport, /onCurrentFieldChanged:/)
  assert.match(viewport, /onFocusedFieldChanged:/)
})

test("monitor information is hardware-only and does not infer maxima from the active mode", () => {
  const info = Model.monitorHardwareInfo({name:"DP-1",model:"Panel",width:1920,height:1080}, {
    available_modes:["1920x1080@240Hz","3840x2160@60Hz","bad"],physical_width:708,physical_height:399
  })
  assert.deepEqual(info.basic.map(row => row.label), ["Connector","Model","Max resolution"])
  assert.equal(info.basic[2].value, "3840x2160")
  assert.equal(info.basic[1].value, "Panel")
  assert.equal(info.details[0].value, '32" (708x399mm)')
  assert.equal(Model.monitorHardwareInfo({}, {physical_width:344,physical_height:215}).details[0].value, '16" (344x215mm)')
  assert.deepEqual(info.details.map(row => row.label), ["Panel size","Type","Serial"])
  const missing = Model.monitorHardwareInfo({width:1920,height:1080}, {})
  assert.equal(missing.basic[2].value, "Not reported")
  assert.doesNotMatch(missing.basic[1].value, /″/)
})

test("Identify uses shared summaries without numbering and rejects sleeping/off/mirrored screens", () => {
  const screen = {name:"DP-2", serialNumber:"two"}
  const doc = {profile:{outputs:[
    {key:"b",name:"DP-2",serial:"two",width:1920,height:1080},
    {key:"a",name:"DP-1",width:1920,height:1080,enabled:false}
  ]},displays:[{key:"a",dpms:true},{key:"b",dpms:true}]}
  const target = Model.identifyTargets(doc,[screen],"")[0]
  assert.equal(target.number, undefined)
  assert.deepEqual(target.summary, Model.displaySummary(doc.profile.outputs[0],doc.displays[1],doc.workspace_plan))
  assert.equal(target.summary.connector,"DP-2")
  assert.equal(Model.identifyTargets(doc,[screen],"a").length,0)
  assert.equal(Model.identifyTargets(doc,[{name:"DP-2",serialNumber:"replacement"}],"b").length,0)
  doc.displays[1].dpms=false
  assert.equal(Model.identifyTargets(doc,[screen],"").length,0)
  doc.displays[1].dpms=true
  doc.profile.outputs[0].mirror_of="a"
  assert.equal(Model.identifyTargets(doc,[screen],"").length,0)
})

test("display summaries keep physical mode separate from canvas geometry", () => {
  const output = {key:"desk", name:"DP-2", model:"Panel", mode:"3840x2160@143.99Hz",
    width:3840,height:2160,scale:1.3333334,x:-2880,y:20}
  const metadata = {key:"desk",physical_width:708,physical_height:399}
  const plan = [{output_key:"desk",workspaces:[1,2,3,4]}]
  const summary = Model.displaySummary(output,metadata,plan)
  assert.equal(summary.model,'Panel 32"')
  assert.equal(summary.mode,"3840x2160@144Hz")
  assert.equal(summary.placement,"Scale 1.33x  Position -2880,20")
  assert.equal(summary.workspaces,"1, 2, 3, 4")
  const card = Model.profileLayoutDisplays({outputs:[output]},[metadata])[0]
  assert.deepEqual(Model.displaySummary(card,metadata,plan),summary)
  assert.equal(Model.displaySummary({}, {}, []).workspaces,"")
  assert.equal(Model.displaySummary({mode:"preferred"}, {}, []).mode,"preferred")
})

test("Identify cannot start while another client owns a preview", () => {
  const guard = previewGuard()
  guard.root.connected = true
  guard.receive({type:"event",event:"status",data:{daemon:{preview:{transaction_id:"tui",reclaimable:false}}}})
  assert.equal(guard.root.identifyDisplays(""),false)
  assert.equal(guard.requests.length,0)
})

test("the workspace form hides irrelevant group size and adapts keyboard navigation", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")

  assert.match(qml, /readonly property bool workspaceGroupSizeApplicable: !root\.workspacesOff && root\.workspaceStrategy === "sequential"/)
  assert.match(qml, /id: workspaceGroupSizeField\s+visible: root\.workspaceGroupSizeApplicable/)
  assert.match(qml, /width: root\.workspaceGroupSizeApplicable\s+\? \(parent\.width - parent\.spacing\) \/ 2 : parent\.width/)
  // Hiding Group Size also removes its keyboard stop; assignment rows move up.
  assert.match(qml, /readonly property int workspacePersistenceKeyboardIndex: root\.workspacesOff \|\| root\.workspacePerDisplayDelegated \? -1\s+: root\.workspaceGroupSizeApplicable \? 3 : 2/)
  assert.match(qml, /readonly property int workspaceListKeyboardStart: root\.workspacesOff \? 1\s+: root\.workspacePerDisplayDelegated \? 2 : root\.workspacePersistenceKeyboardIndex \+ 1/)
  assert.match(qml, /root\.workspaceKeyboardIndex === root\.workspaceListKeyboardStart \+ index/)
  assert.doesNotMatch(qml, /root\.workspaceKeyboardIndex === 4 \+ index/)
})

test("the compact profile is stable status with contextual actions, not a selector", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /text: "PROFILE"/)
  assert.match(qml, /id: compactProfileStatus/)
  assert.match(qml, /title: root\.profileStatusTitle/)
  assert.match(qml, /subtitle: root\.profileStatusSubtitle/)
  assert.match(qml, /text: root\.profileModePending \? "Resuming automatic matching…" : "Resume automatic matching"/)
  assert.match(qml, /text: "Create profile"/)
  assert.match(qml, /root\.beginCreateProfile\(\)/)
  assert.doesNotMatch(qml, /compactProfilesOpen/)
  assert.doesNotMatch(qml, /id: compactProfileSelector/)
  assert.doesNotMatch(qml, /model: Model\.profileOptions\(root\.document\)/)
  assert.doesNotMatch(qml, /Open full display editor/)
})

test("the compact change row becomes the one preview confirmation row", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /visible: root\.draftDirty \|\| root\.previewTransaction !== ""/)
  assert.match(qml, /root\.previewKind === "profile" \? "Keep this profile\?" : "Keep this layout\?"/)
  assert.match(qml, /root\.previewTransaction !== "" \? "Revert" : "Discard"/)
  assert.match(qml, /if \(root\.previewTransaction !== ""\) root\.keepPreview\(\)/)
  assert.doesNotMatch(qml, /id: compactPreviewRow/)
  assert.match(qml, /id: previewRecoveryTimer/)
  assert.match(qml, /root\.syncDaemonPreview\(value\.daemon \? value\.daemon\.preview : null\)/)
  assert.match(qml, /host\.summon\(root\.moduleName, ""\)/)
  assert.match(qml, /save_on_commit: true/)
  assert.match(qml, /pending\.profile && pending\.profile\.outputs instanceof Array/)
  assert.match(qml, /root\.draftProfile = Model\.clone\(pending\.profile\)/)
  assert.match(qml, /root\.pendingProfileName !== ""/)
})

test("display previews keep a shell-level confirmation across monitor rebuilds", () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(__dirname, "..", "manifest.json"), "utf8"))
  const panel = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const guard = fs.readFileSync(path.join(__dirname, "..", "PreviewGuard.qml"), "utf8")

  assert.deepEqual(manifest.kinds, ["bar-widget", "service"])
  assert.equal(manifest.entryPoints.service, "PreviewGuard.qml")
  assert.match(panel, /previewCoordinator\.startDraftPreview/)
  assert.match(panel, /previewCoordinator\.startDraftApply/)
  assert.match(panel, /previewCoordinator\.startSavedProfilePreview/)
  assert.match(panel, /root\.previewCoordinator\.connected === true/)
  assert.match(panel, /!root\.previewCoordinator \|\| !root\.previewCoordinator\.connected/)
  assert.match(guard, /root\.stage = "applying"/)
  assert.match(guard, /Model\.canConfirmPreview\(pending, root\.ownedTransactionId\)/)
  // The guard owns keys and lifecycle; its dialog is drawn by PreviewConfirmCard.
  const card = fs.readFileSync(path.join(__dirname, "..", "PreviewConfirmCard.qml"), "utf8")
  assert.match(guard, /PreviewConfirmCard \{\s+id: dialog/)
  assert.match(guard, /onKeepRequested: root\.keep\(\)/)
  assert.match(guard, /onRevertRequested: root\.revert\(\)/)
  assert.match(card, /This confirmation stays open while your displays reconfigure\./)
  assert.match(card, /width: parent\.width \* root\.remaining/)
  assert.match(guard, /WlrKeyboardFocus\.Exclusive/)
  assert.doesNotMatch(guard, /WlrKeyboardFocus\.OnDemand/)
  assert.match(guard, /model: root\.opened \? Quickshell\.screens : \[\]/)
  assert.match(guard, /mask: Region/)
  assert.match(guard, /onBackingWindowVisibleChanged/)
  assert.match(guard, /keyCatcher\.forceActiveFocus\(\)/)
  assert.match(guard, /onClicked: function\(mouse\) \{ mouse\.accepted = true \}/)
  assert.match(guard, /function startDraftApply\(profile, timeoutSeconds\)/)
  assert.match(guard, /save_on_commit: false/)
  assert.match(guard, /actionError: root\.actionError/)
  assert.match(card, /root\.actionError !== ""/)
  assert.match(guard, /event\.text === "y"/)
  assert.match(guard, /event\.text === "n"/)
})

test("preview confirmation belongs to its client until that client disconnects", () => {
  const preview = { transaction_id: "tui-preview", reclaimable: false }
  assert.equal(Model.canConfirmPreview(preview, ""), false)
  assert.equal(Model.canConfirmPreview(preview, "panel-preview"), false)
  assert.equal(Model.canConfirmPreview(preview, "tui-preview"), true)
  assert.equal(Model.canConfirmPreview({ ...preview, reclaimable: true }, ""), true)
  // Older daemons cannot advertise an orphan: do not guess and steal focus.
  assert.equal(Model.canConfirmPreview({ transaction_id: "old-preview" }, ""), false)
  assert.equal(Model.canConfirmPreview(null, "tui-preview"), false)
  assert.equal(Model.canConfirmPreview({ transaction_id: "", reclaimable: true }, ""), false)
})

test("the expanded panel mirrors the TUI's contextual keyboard map", () => {
  const panel = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const help = fs.readFileSync(path.join(__dirname, "..", "KeyboardHelp.qml"), "utf8")

  assert.match(panel, /onTextKey: function\(text\) \{ if \(root\.expanded\) root\.handleExpandedText\(text\) \}/)
  assert.match(panel, /root\.activePage = key === "1" \? "layout"/)
  assert.match(panel, /root\.nudgeSelectedOutput\(\(Strings\.rightToLeft\(\) \? -dx : dx\) \* 100, dy \* 100\)/)
  assert.match(panel, /sequence: "Shift\+Left"/)
  assert.match(panel, /sequences: \["Ctrl\+Left", "Ctrl\+H"\]/)
  assert.match(panel, /sequences: \["Alt\+Left", "Alt\+H"\]/)
  assert.match(panel, /root\.snapSelectedOutput\("left"\)/)
  assert.match(panel, /sequence: "L"[\s\S]*root\.loadSelectedSavedProfile\(\)/)
  assert.match(panel, /if \(key === "e"\) root\.beginExecEdit\(\)/)
  assert.match(panel, /else if \(key === "d"\) root\.deleteSelectedSavedProfile\(\)/)
  assert.match(panel, /root\.adjustWorkspaceKeyboard\(dx\)/)
  assert.match(panel, /root\.keyboardHelpOpen = true/)
  assert.match(help, /Any key closes this\./)
  assert.match(help, /Tab, Shift\+Tab/)
  assert.match(help, /Apply the current draft or selected profile/)
})

test("manual profile choice is explicit and can return to automatic matching", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /label: "Automatically use the best profile"/)
  assert.match(qml, /Model\.automaticSelectionNote\(/)
  const model = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8")
  assert.equal((model.match(/Matches your connected displays to your saved profiles/g) || []).length, 1)
  assert.match(qml, /document\.daemon\.profile_override/)
  assert.match(qml, /root\.send\("set_profile_auto", \{ enabled: enabled \}\)/)
  assert.match(qml, /Automatic matching is paused/)
  assert.doesNotMatch(qml, /Turn off automatic profile selection before activating/)
  assert.match(qml, /root\.profileChoice = selected\s+root\.previewProfile\(selected\)/)
  assert.match(qml, /Model\.currentProfileName\(root\.document\)/)
  assert.match(qml, /Model\.profileIsCurrent\(modelData, root\.document\)/)
  assert.equal((qml.match(/label: "Automatically use the best profile"/g) || []).length, 1)
  assert.doesNotMatch(qml, /id: profilePreviewButton/)
})

test("expanded profiles separate browsing from activation and show saved workspaces", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const canvasQml = fs.readFileSync(path.join(__dirname, "..", "DisplayCanvas.qml"), "utf8")

  assert.match(panelQml, /root\.selectedSavedProfileName = selected/)
  assert.match(panelQml, /id: activateFooterButton/)
  assert.match(panelQml, /text: "Use this profile"/)
  assert.match(panelQml, /root\.activateSelectedSavedProfile\(\)/)
  assert.match(panelQml, /workspacePlan: root\.selectedSavedWorkspacePlan/)
  assert.match(panelQml, /workspacePlan: root\.selectedSavedWorkspacePlan\s+emphasis: "profile"/)
  assert.match(canvasQml, /property string emphasis: "layout"/)
})

test("active saved profiles render as status instead of a disabled action", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")

  assert.match(panelQml, /id: currentProfileBadge/)
  assert.match(panelQml, /text: "Current profile"/)
  assert.match(panelQml, /visible: root\.activePage === "profiles"\s+&& root\.selectedSavedProfileCurrent/)
  assert.match(panelQml, /id: activateFooterButton[\s\S]*?visible: root\.activePage === "profiles"\s+&& !root\.selectedSavedProfileCurrent[\s\S]*?text: "Use this profile"/)
  assert.doesNotMatch(panelQml, /\? "Active" : "Activate"/)
})

test("profile details and workspace labels mirror the TUI semantics", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")

  assert.match(panelQml, /Model\.profileMatchLabel\(root\.selectedSavedSummary, root\.selectedSavedProfileCurrent\)/)
  assert.match(panelQml, /model: root\.selectedSavedMatchReasons/)
  assert.match(panelQml, /"profile\.savedCount", Number\(root\.selectedSavedSummary\.output_count \|\| 0\), "%1 saved"/)
  assert.match(panelQml, /"profile\.connectedCount", Number\(root\.selectedSavedSummary\.connected_outputs \|\| 0\), "%1 connected"/)
  assert.match(panelQml, /model: root\.selectedSavedWorkspaceRows/)
  assert.match(panelQml, /Model\.outputDisplayLabel\(root\.draftProfile, String\(modelData\)\)/)
  assert.match(panelQml, /label: "ROTATION"\s+triggerText: Model\.transformKnown\(transformValue\) \? "" : "transform " \+ transformValue/)
  assert.match(panelQml, /description: Model\.rotationDetail\(root\.selectedOutput, root\.rotation\)/)
  assert.doesNotMatch(panelQml, /label: "TRANSFORM"/)
})

test("every panel canvas uses the same adaptive card with contextual emphasis", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const canvasQml = fs.readFileSync(path.join(__dirname, "..", "DisplayCanvas.qml"), "utf8")

  assert.equal((panelQml.match(/emphasis: "layout"/g) || []).length, 2)
  assert.equal((panelQml.match(/emphasis: "profile"/g) || []).length, 1)
  assert.equal((panelQml.match(/emphasis: "workspaces"/g) || []).length, 1)
  assert.match(canvasQml, /readonly property string workspaceText:/)
  // Workspaces are bare-ID chips, or one pill with the shared text when they do not fit.
  assert.match(canvasQml, /readonly property var workspaceIds: workspaceText === "" \? \[\] : workspaceText\.split\(", "\)/)
  assert.match(canvasQml, /visible: root\.detailed && card\.workspaceIds\.length > 0/)
  assert.match(canvasQml, /model: card\.chipsFit \? card\.workspaceIds : \[card\.workspaceLabelText\]/)
  assert.match(canvasQml, /visible: !card\.compact && root\.detailed/)
  assert.doesNotMatch(canvasQml, /showWorkspaces/)
})

test("layout dragging uses stationary canvas coordinates in both panel sizes", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const canvasQml = fs.readFileSync(path.join(__dirname, "..", "DisplayCanvas.qml"), "utf8")
  assert.equal((panelQml.match(/selectable: root\.editorReady/g) || []).length, 2)
  assert.equal((panelQml.match(/movable: root\.rotatable && root\.arrangeable/g) || []).length, 2)
  assert.match(canvasQml, /dragArea\.mapToItem\(canvas, mouse\.x, mouse\.y\)/)
  assert.match(canvasQml, /property bool selectable: interactive/)
  assert.match(canvasQml, /property bool movable: interactive/)
  assert.match(canvasQml, /if \(!\(pressedButtons & Qt\.LeftButton\) \|\| !root\.movable\) return/)
  assert.match(canvasQml, /property bool dragStarted: false/)
  assert.match(canvasQml, /var threshold = Style\.space\(6\)/)
  assert.match(canvasQml, /if \(!dragStarted\)/)
  assert.doesNotMatch(canvasQml, /card\.dragOffsetX = mouse\.x - originX/)
})

test("hardware brightness stays in compact mode, outside the profile editor", () => {
  const panelQml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const brightnessQml = fs.readFileSync(path.join(__dirname, "..", "BrightnessControl.qml"), "utf8")

  assert.match(panelQml, /Model\.brightnessTarget\(root\.draftProfile,/)
  assert.match(panelQml, /\["omarchy-brightness-display", "--monitor", connector\]/)
  assert.match(panelQml, /"--no-osd", "--monitor", connector, percent \+ "%"/)
  assert.equal((panelQml.match(/BrightnessControl \{/g) || []).length, 1)
  assert.ok(panelQml.indexOf("BrightnessControl {") < panelQml.indexOf('text: "MONITOR MANAGEMENT"'))
  assert.doesNotMatch(panelQml, /omarchy-brightness-keyboard/)
  assert.match(brightnessQml, /text: "Brightness"/)
  assert.match(brightnessQml, /text: root\.displayLabel/)
  assert.match(brightnessQml, /height: Math\.max\(brightnessSlider\.implicitHeight/)
  assert.match(brightnessQml, /visible: !root\.available/)
})

test("editor dropdowns stay anchored and preserve their source bindings", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "PanelDropdown.qml"), "utf8")
  assert.match(qml, /trigger\.mapToItem\(popupParent/)
  assert.match(qml, /popupType: Popup\.Item/)
  assert.match(qml, /onOwnerOpenChanged: if \(!ownerOpen\) menu\.close\(\)/)
  assert.match(qml, /root\.changed\(selectedValue\)/)
  assert.doesNotMatch(qml, /root\.value\s*=\s*selectedValue/)
})

test("unmanaged mode stays inspectable but makes configuration read-only", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /root\.backendConnected \? monitorSummaries : \[\]/)
  assert.match(qml, /Quickshell\.screens \|\| \[\]/)
  assert.match(qml, /root\.launchTui\(\)/)
  assert.match(qml, /profile: root\.draftProfile/)
  assert.match(qml, /readonly property real unmanagedOpacity: 0\.45/)
  assert.ok((qml.match(/opacity: root\.managedChecked \? 1\.0 : root\.unmanagedOpacity/g) || []).length >= 8)
  assert.match(qml, /if \(!root\.managedChecked \|\| !root\.editorReady/)
  assert.match(qml, /if \(!root\.managedChecked\) return\s+var name = root\.draftName\(\)/)
  assert.match(qml, /enabled: root\.managedChecked && !!root\.selectedOutput/)
  assert.match(qml, /enabled: root\.managedChecked\s+opacity: root\.managedChecked \? 1\.0 : root\.unmanagedOpacity/)
  assert.match(qml, /if \(!root.managedChecked\) return "Not managed by hyprmoncfg"/)
})

test("the profile explains the unmanaged state", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /if \(!root\.managedChecked\) return "Not managed by hyprmoncfg"/)
  assert.match(qml, /if \(!root\.managedChecked\) return "Turn on management for automatic profiles"/)
})

test("profile status distinguishes preview, manual, exact, and new display setups", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /pendingProfileName !== ""/)
  assert.match(qml, /if \(!root\.profileAutomatic && root\.displayedProfile !== ""\) return root\.displayedProfile/)
  assert.match(qml, /if \(root\.profileAutomatic && root\.exactDisplayProfileName !== ""\) return root\.exactDisplayProfileName/)
  assert.match(qml, /return "New display setup"/)
  assert.match(qml, /return "Automatic matching is paused"/)
  assert.match(qml, /if \(root.exactDisplayProfileName !== ""\) return displays/)
  assert.match(qml, /return "No saved profile matches these displays"/)
})

test("hotplug and enable changes invalidate the editor snapshot without focus churn", () => {
  const laptop = { name: "eDP-1", enabled: true, focused: true, x: 0, y: 0 }
  const external = { name: "DP-2", enabled: false, focused: false, x: 1600, y: 0 }
  const connected = Model.monitorStateSignature([laptop, external])
  assert.notEqual(Model.monitorStateSignature([laptop]), connected)
  assert.notEqual(Model.monitorStateSignature([laptop, { ...external, enabled: true }]), connected)
  assert.notEqual(Model.monitorStateSignature([laptop, { ...external, x: 2000 }]), connected)
  assert.equal(Model.monitorStateSignature([{ ...external, focused: true }, { ...laptop, focused: false }]), connected)
  assert.equal(laptop.focused, true)
  assert.equal(Model.monitorStateSignature(undefined), "[]")
})

function editorRefreshPanel() {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const timer = qml.slice(qml.indexOf("id: editorRefreshTimer"))
  const running = timer.match(/running: ([\s\S]*?)\n    onTriggered:/)[1]
  const trigger = timer.match(/onTriggered: ([^\n]+)/)[1]
  const blocked = qml.match(/readonly property bool editorRefreshBlocked: ([\s\S]*?)\n  (?:readonly )?property/)[1]
  const requests = []
  const packets = []
  const profile = { name: "Current", outputs: [
    { key: "laptop", enabled: true, scale: 1.5 }, { key: "desk", enabled: true, scale: 1 }
  ] }
  const result = { profile, source_profile: "Current", suggested_profile: "Current",
    displays: [{ key: "laptop", focused: true }, { key: "desk" }],
    profiles: [profile, { name: "Other", outputs: [{ key: "desk", enabled: true, scale: 2 }] }],
    workspace_plan: [] }
  const state = {
    document: { monitors: [{ name: "eDP-1", enabled: true }] },
    documentReady: true, backendConnected: true, opened: true,
    editorRefreshQueued: false, editorResetQueued: false, editorLoading: false, draftDirty: false,
    statusRevision: 0, monitorTopologyRevision: 0, editorRetry: false, statusRetry: false, displaysConnecting: false,
    creatingProfile: false, editPending: false, previewTransaction: "",
    previewPending: false, serviceActionPending: false, profileModePending: false,
    execEditing: false, inputBlocked: false, editorInteractionRevision: 0, editorPreviewRevision: 0,
    managedChecked: true, editorReady: true, activePage: "layout", activeProfile: "Current",
    selectedOutputKey: "laptop", selectedSavedProfileName: "Current", profileChoice: "Current",
    sourceProfile: "Current", saveName: "Current", selectedSavedWorkspacePlan: [],
    editorDocument: Model.clone(result), draftProfile: Model.clone(profile),
    requestSequence: 0, pendingMethods: {}, pendingContexts: {},
    syncDaemonPreview() {},
    normalizeWorkspaceCursor() {}, ensureManualWorkspaceRules() {}
  }
  // Execute the real QML property-change handlers when our fake root changes.
  // This preserves transient input changes that begin and end before a reply.
  const changedHandlers = {}
  let readBlocked = () => false
  const root = new Proxy(state, {
    set(target, key, value) {
      const before = readBlocked()
      const changed = target[key] !== value
      target[key] = value
      if (changed && changedHandlers[key]) changedHandlers[key]()
      if (readBlocked() !== before && changedHandlers.editorRefreshBlocked)
        changedHandlers.editorRefreshBlocked()
      return true
    }
  })
  const keyCatcher = { get blocked() { return root.inputBlocked || root.execEditing } }
  readBlocked = vm.runInNewContext("(function() { return " + blocked + " })", { root, keyCatcher })
  for (const match of qml.matchAll(/^  on(\w+)Changed: (.+)$/gm)) {
    if (!/root\.(?:editorInteractionRevision|statusRevision|editorPreviewRevision)\+\+/.test(match[2])) continue
    const name = match[1][0].toLowerCase() + match[1].slice(1)
    changedHandlers[name] = vm.runInNewContext("(function() { " + match[2] + " })", { root })
  }
  Object.defineProperty(root, "editorRefreshBlocked", { get: () => readBlocked() })
  for (const property of ["readPending", "editorPreviewBlocked", "editorSnapshotStale"]) {
    const expression = qml.match(new RegExp("readonly property bool " + property
      + ": ([\\s\\S]*?)\\n  (?:readonly )?property"))[1]
    const get = vm.runInNewContext("(function() { return " + expression + " })", { root, Model })
    Object.defineProperty(root, property, { get })
  }
  Object.defineProperty(root, "monitorSummaries", { get: () => root.document.monitors })
  Object.defineProperty(root, "selectedSavedProfile", {
    get: () => Model.savedProfileByName(root.editorDocument, root.selectedSavedProfileName)
  })
  Object.defineProperty(root, "savedProfiles", { get: () => root.editorDocument.profiles })
  const globals = { Array, Qt: { callLater() {} },
    backendSocket: { connected: true, flush() {}, write(line) {
      const packet = JSON.parse(line)
      packets.push(packet)
      requests.push(packet.method)
    } }, previewTimer: { start() {}, stop() {} } }
  for (const name of ["send", "updateDocument", "queueEditorRefresh", "requestEditorState", "updateEditor", "handleMessage",
    "retryConnectingDisplays", "open",
    "changeWorkspaceStrategy", "editWorkspaces", "editDraft", "editOutputs", "finishOutputEdit", "beginCreateProfile", "loadSelectedSavedProfile", "selectSavedProfile", "beginExecEdit"])
    root[name] = panelFunction(name, root, globals)
  root.outputEditQueue = []
  return {
    root, requests, packets, result,
    receive(id, value = result) {
      root.handleMessage(JSON.stringify({ protocol_version: 1, type: "response", id, result: value }))
    },
    fail(id) {
      root.handleMessage(JSON.stringify({ protocol_version: 1, type: "response", id,
        error: { code: "compositor_busy", message: "Displays are still connecting; try again shortly." } }))
    },
    tick() {
      if (vm.runInNewContext(running, { root }))
        vm.runInNewContext(trigger, { root })
    },
    hotplug() {
      root.updateDocument({ monitors: [...root.monitorSummaries, { name: "DP-2", enabled: true }] })
    }
  }
}

test("status and subscribe replies cannot overwrite a newer topology event or restart failed recovery", () => {
  for (const method of ["status", "subscribe"]) {
    for (const error of [false, true]) {
      const panel = editorRefreshPanel()
      panel.root.statusRetry = true
      panel.root.editorRetry = true
      const old = Model.clone(panel.root.document)
      const id = panel.root.send(method, {})
      const current = { monitors: [...old.monitors, { name: "DP-3", enabled: true }], monitor_set_hash: "replacement" }
      panel.root.handleMessage(JSON.stringify({ protocol_version: 1, type: "event", event: "status", data: current }))
      if (error) panel.fail(id)
      else panel.receive(id, old)
      assert.deepEqual(panel.root.document, current, method)
      assert.equal(panel.root.statusRetry, false, "an obsolete error cannot undo successful recovery")
      assert.equal(panel.root.displaysConnecting, false)
      assert.equal(panel.root.pendingMethods[id], undefined)
      assert.equal(panel.root.pendingContexts[id], undefined)
      panel.tick()
      assert.equal(panel.packets.at(-1).method, "editor_state")
      panel.receive(panel.packets.at(-1).id, { ...panel.result, monitor_set_hash: "replacement" })
      assert.equal(panel.root.editorSnapshotStale, false)
    }
  }
})

test("stale subscribe acknowledgements still initialize the editor after a same-topology event", () => {
  for (const retained of ["none", "draftDirty", "creatingProfile"]) {
    for (const error of [false, true]) {
      const panel = editorRefreshPanel()
      panel.root.editorReady = false // Disconnect retains the last status document.
      if (retained !== "none") panel.root[retained] = true
      const id = panel.root.send("subscribe", {})
      const current = { monitors: panel.root.monitorSummaries, daemon: { profile_override: "Current" } }
      panel.root.handleMessage(JSON.stringify({ protocol_version: 1, type: "event", event: "status", data: current }))
      assert.equal(panel.root.editorRefreshQueued, false, "unchanged topology needs no normal refresh")
      if (error) panel.fail(id)
      else panel.receive(id, { monitors: [] })
      assert.deepEqual(panel.root.document, current)
      panel.tick()
      assert.deepEqual(panel.requests, ["subscribe", "editor_state"])
      assert.equal(panel.root.pendingContexts[panel.packets[1].id].automaticEditorRefresh, false)
      panel.receive(panel.packets[1].id)
      assert.equal(panel.root.editorReady, true)
      assert.equal(panel.root.draftDirty, false)
      assert.equal(panel.root.creatingProfile, false)
      assert.equal(panel.root.statusRetry, false)
      panel.tick()
      assert.equal(panel.packets.length, 2)
    }
  }
})

test("stale subscribe acknowledgements leave an already loading or ready editor alone", () => {
  for (const ready of [false, true]) {
    const panel = editorRefreshPanel()
    panel.root.editorReady = ready
    panel.root.editorLoading = !ready
    panel.root.draftDirty = true
    const draft = panel.root.draftProfile
    const subscribeId = panel.root.send("subscribe", {})
    panel.root.updateDocument({ monitors: panel.root.monitorSummaries })
    panel.receive(subscribeId, { monitors: [] })
    assert.equal(panel.root.editorRefreshQueued, false)
    assert.equal(panel.root.editorResetQueued, false)
    panel.tick()
    assert.deepEqual(panel.requests, ["subscribe"])
    assert.equal(panel.root.draftProfile, draft)
    assert.equal(panel.root.draftDirty, true)
    assert.equal(panel.root.editorLoading, !ready)
  }
})

test("subscribe recovery defers initial reads through previews and leaves closed panels alone", () => {
  for (const blocker of ["previewPending", "closed"]) {
    const panel = editorRefreshPanel()
    panel.root.editorReady = false
    if (blocker === "closed") panel.root.opened = false
    else panel.root[blocker] = true
    const draft = panel.root.draftProfile
    const id = panel.root.send("subscribe", {})
    panel.root.updateDocument({ monitors: panel.root.monitorSummaries })
    panel.receive(id, { monitors: [] })
    panel.tick()
    assert.deepEqual(panel.requests, ["subscribe"], blocker)
    assert.equal(panel.root.draftProfile, draft, blocker)
    assert.equal(panel.root.editorResetQueued, blocker !== "closed", blocker)
    assert.equal(panel.root.editorRefreshQueued, blocker !== "closed", blocker)
    if (blocker === "previewPending") {
      panel.root.previewPending = false
      panel.tick()
      panel.receive(panel.packets[1].id)
      assert.equal(panel.root.editorReady, true)
    }
  }
})

test("coordinator preview transitions invalidate panel status reads on its separate socket", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  for (const signal of ["TransactionId", "RequestPending", "ActionPending"]) {
    const panel = editorRefreshPanel()
    const current = panel.root.document
    const id = panel.root.send("status", {})
    const handler = (qml.match(new RegExp("function on" + signal + "Changed\\(\\) \\{([^}]+)\\}")) || [])[1] || ""
    vm.runInNewContext(handler, { root: panel.root })
    panel.receive(id, { monitors: [], daemon: {} })
    assert.equal(panel.root.document, current, signal)
  }
})

test("hotplug refresh stays queued through draft editing and previews without replacing the draft", () => {
  const blockers = {
    draftDirty: true, creatingProfile: true, editPending: true,
    previewTransaction: "pending-preview", previewPending: true, opened: false,
    execEditing: true, inputBlocked: true, profileModePending: true
  }
  for (const [property, blocked] of Object.entries(blockers)) {
    const panel = editorRefreshPanel()
    const previous = panel.root[property]
    const draft = Model.clone(panel.root.draftProfile)
    panel.root[property] = blocked
    panel.hotplug()
    panel.tick()
    assert.equal(panel.root.editorRefreshQueued, true, property)
    assert.deepEqual(panel.requests, [], property)
    assert.deepEqual(panel.root.draftProfile, draft, property)
    panel.root[property] = previous
    panel.tick()
    assert.deepEqual(panel.requests, ["editor_state"], property)
    assert.equal(panel.root.editorRefreshQueued, false, property)
    assert.equal(panel.root.editorLoading, true, property)
    assert.deepEqual(panel.root.draftProfile, draft, property)
  }
})

test("hotplug during an in-flight editor read gets one follow-up while focus changes get none", () => {
  const panel = editorRefreshPanel()
  panel.root.requestEditorState()
  panel.hotplug()
  panel.tick()
  panel.tick()
  assert.equal(panel.root.editorRefreshQueued, true)
  assert.deepEqual(panel.requests, ["editor_state"])
  panel.receive(panel.packets[0].id)
  panel.tick()
  panel.tick()
  assert.deepEqual(panel.requests, ["editor_state", "editor_state"])
  assert.equal(panel.root.editorRefreshQueued, false)
  panel.receive(panel.packets[1].id)
  panel.root.updateDocument({ monitors: panel.root.monitorSummaries.toReversed().map(
    monitor => ({ ...monitor, focused: monitor.name === "DP-2" })
  ) })
  panel.tick()
  assert.equal(panel.root.editorRefreshQueued, false)
  assert.deepEqual(panel.requests, ["editor_state", "editor_state"])
})

test("late automatic replies preserve a newer edited draft, new profile, or loaded saved profile", () => {
  for (const interaction of ["edit", "create", "load"]) {
    const panel = editorRefreshPanel()
    panel.hotplug()
    panel.tick()
    const automaticId = panel.packets[0].id
    if (interaction === "edit") {
      panel.root.editDraft({ output_key: "laptop", scale: 1.75 })
      const edited = Model.clone(panel.root.draftProfile)
      edited.outputs[0].scale = 1.75
      panel.receive(panel.packets[1].id, { profile: edited, workspace_plan: [] })
    } else if (interaction === "create") {
      panel.root.beginCreateProfile()
      panel.root.saveName = "New desk"
    } else {
      panel.root.selectedSavedProfileName = "Other"
      panel.root.loadSelectedSavedProfile()
    }
    const newer = Model.clone({ draftProfile: panel.root.draftProfile,
      sourceProfile: panel.root.sourceProfile, saveName: panel.root.saveName,
      draftDirty: panel.root.draftDirty, creatingProfile: panel.root.creatingProfile })
    panel.receive(automaticId)
    assert.deepEqual(Model.clone({ draftProfile: panel.root.draftProfile,
      sourceProfile: panel.root.sourceProfile, saveName: panel.root.saveName,
      draftDirty: panel.root.draftDirty, creatingProfile: panel.root.creatingProfile }), newer, interaction)
    assert.equal(panel.root.editorLoading, false, interaction)
    assert.equal(panel.root.editorRefreshQueued, true, interaction)
    const count = panel.packets.length
    panel.tick()
    assert.equal(panel.packets.length, count, interaction)
  }
})

test("automatic replies wait for input and remember a preview that ended before its reply", () => {
  for (const interaction of ["editPending", "inputBlocked", "execEditing", "profileModePending", "previewPending"]) {
    const panel = editorRefreshPanel()
    panel.hotplug()
    panel.tick()
    const draft = panel.root.draftProfile
    panel.root[interaction] = true
    if (interaction === "previewPending") panel.root.previewPending = false
    panel.receive(panel.packets[0].id)
    assert.equal(panel.root.draftProfile, draft, interaction)
    assert.equal(panel.root.editorLoading, false, interaction)
    assert.equal(panel.root.editorRefreshQueued, true, interaction)
    panel.root[interaction] = false
    panel.tick()
    panel.receive(panel.packets.at(-1).id)
    assert.equal(panel.root.editorRefreshQueued, false, interaction)
    assert.equal(panel.root.editorLoading, false, interaction)
  }
})

test("requeued automatic reads keep clean profile and output selections when they still exist", () => {
  const panel = editorRefreshPanel()
  panel.hotplug()
  panel.tick()
  panel.root.selectSavedProfile(1)
  panel.root.selectedOutputKey = "desk"
  panel.root.profileChoice = "Other"
  panel.receive(panel.packets[0].id)
  assert.equal(panel.root.editorRefreshQueued, true)
  assert.equal(panel.root.selectedSavedProfileName, "Other")
  panel.tick()
  panel.receive(panel.packets[1].id)
  assert.equal(panel.root.editorRefreshQueued, false)
  assert.equal(panel.root.selectedSavedProfileName, "Other")
  assert.equal(panel.root.selectedOutputKey, "desk")
  assert.equal(panel.root.profileChoice, "Other")

  panel.root.editorRefreshQueued = true
  panel.tick()
  const reduced = Model.clone(panel.result)
  reduced.profiles = reduced.profiles.filter(profile => profile.name !== "Other")
  reduced.profile.outputs = reduced.profile.outputs.filter(output => output.key !== "desk")
  panel.receive(panel.packets.at(-1).id, reduced)
  assert.equal(panel.root.selectedSavedProfileName, "Current")
  assert.equal(panel.root.selectedOutputKey, "laptop")
})

test("intentional editor refreshes retain upstream's discard and default-selection behavior", () => {
  const panel = editorRefreshPanel()
  panel.root.selectedSavedProfileName = "Other"
  panel.root.loadSelectedSavedProfile()
  panel.root.selectedOutputKey = "desk"
  panel.root.requestEditorState()
  assert.equal(panel.root.pendingContexts[panel.packets[0].id].automaticEditorRefresh, false)
  panel.receive(panel.packets[0].id)
  assert.equal(panel.root.draftDirty, false)
  assert.equal(panel.root.selectedSavedProfileName, "Current")
  assert.equal(panel.root.selectedOutputKey, "laptop")
  assert.equal(panel.root.draftProfile.name, "Current")
})

test("explicit editor replies wait across starting, active, and completed previews before resetting", () => {
  for (const stage of ["starting", "active", "completed"]) {
    const panel = editorRefreshPanel()
    const previewDraft = Model.clone(panel.root.draftProfile)
    previewDraft.outputs[0].scale = 2
    panel.root.draftProfile = previewDraft
    panel.root.draftDirty = true
    panel.root.requestEditorState()
    const originalRead = panel.packets[0].id
    panel.root.previewPending = true
    if (stage !== "starting") {
      panel.root.previewTransaction = "new-preview"
      panel.root.previewPending = false
    }
    if (stage === "completed") panel.root.previewTransaction = ""
    panel.receive(originalRead)
    assert.equal(panel.root.draftProfile, previewDraft, stage)
    assert.equal(panel.root.draftDirty, true, stage)
    assert.equal(panel.root.editorLoading, false, stage)
    assert.equal(panel.root.editorResetQueued, true, stage)
    if (stage !== "completed") {
      panel.tick()
      assert.equal(panel.packets.length, 1, stage)
    }
    panel.root.previewPending = false
    panel.root.previewTransaction = ""
    panel.tick()
    assert.equal(panel.packets.length, 2, stage)
    assert.equal(panel.root.pendingContexts[panel.packets[1].id].automaticEditorRefresh, false, stage)
    panel.receive(panel.packets[1].id)
    assert.equal(panel.root.draftDirty, false, stage)
    assert.equal(panel.root.editorResetQueued, false, stage)
  }
})

test("coordinator transitions supersede explicit editor reads on the panel's separate socket", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  for (const property of ["transactionId", "requestPending", "actionPending"]) {
    for (const completed of [false, true]) {
      const panel = editorRefreshPanel()
      panel.root.previewCoordinator = { transactionId: "", requestPending: false, actionPending: false }
      panel.root.draftDirty = true
      panel.root.requestEditorState()
      const draft = panel.root.draftProfile
      const signal = property[0].toUpperCase() + property.slice(1)
      const handler = qml.match(new RegExp("function on" + signal + "Changed\\(\\) \\{([^}]+)\\}"))[1]
      panel.root.previewCoordinator[property] = property === "transactionId" ? "coordinated" : true
      vm.runInNewContext(handler, { root: panel.root })
      if (completed) {
        panel.root.previewCoordinator[property] = property === "transactionId" ? "" : false
        vm.runInNewContext(handler, { root: panel.root })
      }
      panel.receive(panel.packets[0].id)
      assert.equal(panel.root.draftProfile, draft, property)
      assert.equal(panel.root.draftDirty, true, property)
      assert.equal(panel.root.editorResetQueued, true, property)
      if (!completed) {
        panel.tick()
        assert.equal(panel.packets.length, 1, property)
      }
      panel.root.previewCoordinator[property] = property === "transactionId" ? "" : false
      vm.runInNewContext(handler, { root: panel.root })
      panel.tick()
      assert.equal(panel.packets.length, 2, property)
      panel.receive(panel.packets[1].id)
      assert.equal(panel.root.draftDirty, false, property)
    }
  }
})

test("explicit resets requested during preview retain intent without starting an editor read", () => {
  for (const blocker of ["previewPending", "previewTransaction", "coordinator"]) {
    const panel = editorRefreshPanel()
    panel.root.draftDirty = true
    if (blocker === "coordinator") panel.root.previewCoordinator = { requestPending: true }
    else panel.root[blocker] = blocker === "previewTransaction" ? "active" : true
    panel.root.requestEditorState()
    assert.equal(panel.packets.length, 0, blocker)
    assert.equal(panel.root.editorResetQueued, true, blocker)
    panel.root.previewPending = false
    panel.root.previewTransaction = ""
    panel.root.previewCoordinator = null
    panel.tick()
    assert.equal(panel.packets.length, 1, blocker)
    panel.receive(panel.packets[0].id)
    assert.equal(panel.root.draftDirty, false, blocker)
  }
})

test("ordinary status updates do not invalidate a pending editor snapshot", () => {
  for (const automatic of [false, true]) {
    const panel = editorRefreshPanel()
    panel.root.requestEditorState(automatic)
    panel.root.updateDocument({ monitors: panel.root.monitorSummaries })
    panel.receive(panel.packets[0].id)
    assert.equal(panel.root.editorLoading, false)
    assert.equal(panel.root.editorRefreshQueued, false)
    panel.tick()
    assert.equal(panel.packets.length, 1)
  }
})

test("summoning an open panel preserves drafts and input, while reopening issues one reset", () => {
  for (const interaction of ["draftDirty", "creatingProfile", "inputBlocked"]) {
    const panel = editorRefreshPanel()
    panel.root[interaction] = true
    panel.root.checkInstallation = () => {}
    panel.root.controller = { show() {} }
    panel.root.open()
    assert.deepEqual(panel.requests, [], interaction)
    assert.equal(panel.root.editorResetQueued, false, interaction)
  }
  const panel = editorRefreshPanel()
  panel.root.opened = false
  panel.root.draftDirty = true
  panel.root.checkInstallation = () => {}
  panel.root.controller = { show() {
    panel.root.opened = true
    // The actual onOpenedChanged lifecycle handler requests the reset.
    panel.root.requestEditorState()
  } }
  panel.root.open()
  assert.deepEqual(panel.requests, ["editor_state"])
  assert.equal(panel.root.editorResetQueued, false)
  panel.receive(panel.packets[0].id)
  assert.equal(panel.root.draftDirty, false)
  panel.tick()
  assert.equal(panel.packets.length, 1)
})

test("Discard keeps its reset intent behind a pending status or automatic editor read", () => {
  for (const pending of ["status", "editor_state"]) {
    const panel = editorRefreshPanel()
    if (pending === "status") panel.root.send("status", {})
    else panel.root.requestEditorState(true)
    panel.root.draftDirty = true
    const draft = panel.root.draftProfile
    panel.root.requestEditorState()
    assert.equal(panel.root.readPending, true, pending)
    assert.equal(panel.root.editorResetQueued, true, pending)
    panel.tick()
    assert.equal(panel.packets.length, 1, pending)
    panel.receive(panel.packets[0].id, pending === "status"
      ? { monitors: panel.root.monitorSummaries } : panel.result)
    assert.equal(panel.root.draftProfile, draft, pending)
    panel.tick()
    assert.equal(panel.packets.length, 2, pending)
    assert.equal(panel.root.pendingContexts[panel.packets[1].id].automaticEditorRefresh, false, pending)
    panel.receive(panel.packets[1].id)
    assert.equal(panel.root.draftDirty, false, pending)
    assert.equal(panel.root.editorResetQueued, false, pending)
  }
})

test("a timed-out explicit reset retries status first and then discards the dirty draft", () => {
  const panel = editorRefreshPanel()
  panel.root.draftDirty = true
  panel.root.requestEditorState()
  panel.fail(panel.packets[0].id)
  assert.equal(panel.root.editorResetQueued, true)
  panel.tick()
  assert.deepEqual(panel.requests, ["editor_state"])
  panel.root.retryConnectingDisplays()
  assert.deepEqual(panel.requests, ["editor_state", "status"])
  panel.receive(panel.packets[1].id, { monitors: panel.root.monitorSummaries })
  panel.tick()
  assert.deepEqual(panel.requests, ["editor_state", "status", "editor_state"])
  panel.receive(panel.packets[2].id)
  assert.equal(panel.root.draftDirty, false)
  assert.equal(panel.root.editorRetry, false)
  assert.equal(panel.root.editorSnapshotStale, false)
})

test("busy errors retain recovery even when interaction invalidates an automatic response", () => {
  const panel = editorRefreshPanel()
  panel.root.requestEditorState(true)
  panel.root.draftDirty = true
  panel.fail(panel.packets[0].id)
  assert.equal(panel.root.statusRetry, true)
  assert.equal(panel.root.editorRetry, true)
  assert.equal(panel.root.editorResetQueued, false)
  panel.root.retryConnectingDisplays()
  panel.receive(panel.packets[1].id, { monitors: panel.root.monitorSummaries })
  panel.tick()
  panel.root.retryConnectingDisplays()
  assert.deepEqual(panel.requests, ["editor_state", "status"])
  assert.equal(panel.root.draftDirty, true)
})

test("automatic replies from before a topology change cannot replace the layout", () => {
  for (const page of ["layout"]) {
    const panel = editorRefreshPanel()
    panel.hotplug()
    panel.tick()
    const draft = panel.root.draftProfile
    const monitors = Model.clone(panel.root.monitorSummaries)
    const revision = panel.root.monitorTopologyRevision
    // Include A -> B -> A: matching final signatures must not revive the read.
    panel.root.updateDocument({ monitors: [...monitors, { name: "DP-3", enabled: true }] })
    panel.root.updateDocument({ monitors })
    assert.equal(panel.root.monitorTopologyRevision, revision + 2)
    panel.receive(panel.packets[0].id)
    assert.equal(panel.root.draftProfile, draft, page)
    assert.equal(panel.root.editorRefreshQueued, true, page)
    panel.tick()
    assert.equal(panel.packets.length, 2, page)
    panel.receive(panel.packets[1].id)
    assert.equal(panel.root.editorSnapshotStale, false, page)
  }
})

test("newer editor hardware identity refreshes missing status before retrying", () => {
  const panel = editorRefreshPanel()
  panel.root.document.monitor_set_hash = "old-unit"
  panel.root.editorDocument.monitor_set_hash = "old-unit"
  panel.root.requestEditorState(true)
  const draft = panel.root.draftProfile
  const replacement = { ...panel.result, monitor_set_hash: "replacement-unit" }
  panel.receive(panel.packets[0].id, replacement)
  assert.equal(panel.root.draftProfile, draft)
  assert.equal(panel.root.statusRetry, true)
  panel.tick()
  assert.equal(panel.packets.length, 1)
  panel.root.retryConnectingDisplays()
  panel.receive(panel.packets[1].id, { monitors: panel.root.monitorSummaries,
    monitor_set_hash: "replacement-unit" })
  panel.tick()
  panel.receive(panel.packets[2].id, replacement)
  assert.equal(panel.root.editorDocument.monitor_set_hash, "replacement-unit")
  assert.equal(panel.root.editorSnapshotStale, false)
})

test("hardware snapshot checks remain compatible with daemons that omit the additive hash", () => {
  assert.equal(Model.monitorSnapshotsMatch({}, { monitor_set_hash: "known" }), true)
  assert.equal(Model.monitorSnapshotsMatch({ monitor_set_hash: "known" }, {}), true)
  assert.equal(Model.monitorSnapshotsMatch({ monitor_set_hash: "a" }, { monitor_set_hash: "a" }), true)
  assert.equal(Model.monitorSnapshotsMatch({ monitor_set_hash: "a" }, { monitor_set_hash: "b" }), false)
})

test("the display count includes connected disabled and mirrored outputs with a layout fallback", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const body = qml.match(/readonly property int monitorCount: \{([\s\S]*?)\n  }/)[1]
  const root = { backendConnected: true, documentReady: true, monitorSummaries: [
    { name: "eDP-1", enabled: true }, { name: "DP-1", enabled: false },
    { name: "DP-2", enabled: true, mirror_of: "eDP-1" }
  ] }
  const count = vm.runInNewContext("(function() {" + body + "})", {
    root, layoutDisplays: [{ name: "eDP-1" }]
  })
  assert.equal(count(), 3)
  root.documentReady = false
  assert.equal(count(), 1)
  root.documentReady = true
  root.backendConnected = false
  assert.equal(count(), 1)
})

test("preview recovery summons through the third-party shell facade and stops after reopening", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const timer = qml.slice(qml.indexOf("id: previewRecoveryTimer"))
  const body = timer.match(/onTriggered: \{([\s\S]*?)\n    }/)[1]
  const calls = []
  let stopped = 0
  const root = { moduleName: "crmne.hyprmoncfg", previewTransaction: "orphan", opened: false,
    bar: { shell: { summon(...args) { calls.push(args) } } } }
  const trigger = vm.runInNewContext("(function() {" + body + "})", {
    root, attempts: 0, stop() { stopped++ }
  })
  trigger()
  assert.deepEqual(calls, [["crmne.hyprmoncfg", ""]])
  root.opened = true
  trigger()
  assert.equal(calls.length, 1)
  assert.equal(stopped, 1)
  root.opened = false
  root.previewTransaction = ""
  trigger()
  assert.equal(calls.length, 1)
  assert.equal(stopped, 2)
})

test("the layout draws only displays that own their image and names the rest", () => {
  const monitors = [
    { name: "DP-1", enabled: true, x: 0, y: 0, logical_width: 2880, logical_height: 1620 },
    { name: "HDMI-A-1", enabled: true, mirror_of: "DP-1", x: 0, y: 0, logical_width: 2560, logical_height: 1440 },
    { name: "eDP-1", enabled: false, x: 0, y: 1620, logical_width: 1920, logical_height: 1200 }
  ]

  const displays = Model.layoutDisplays(monitors, [{ name: "fallback" }])
  assert.deepEqual(displays.map(function(display) { return display.name }), ["DP-1"])
  assert.equal(Model.hiddenDisplays(monitors), "Off: eDP-1   Mirrored: HDMI-A-1 → DP-1")
  assert.equal(Model.hiddenDisplays([monitors[0]]), "")

  const canvasQml = fs.readFileSync(path.join(__dirname, "..", "DisplayCanvas.qml"), "utf8")
  assert.match(canvasQml, /id: hiddenStrip/)
  // Detailed canvases name Off/mirrored displays; tiny thumbnails leave that to the row text.
  assert.match(canvasQml, /visible: root\.detailed && root\.nonSpatialDisplays\.length > 0/)
})

test("plugin text never interprets daemon or profile values as rich text", () => {
  const pluginRoot = path.join(__dirname, "..")
  const qmlFiles = fs.readdirSync(pluginRoot).filter(function(file) {
    return file.endsWith(".qml")
  })

  for (const file of qmlFiles) {
    const source = fs.readFileSync(path.join(pluginRoot, file), "utf8")
    const textItems = source.match(/^\s*(?:\w+:\s*)?Text\s*\{/gm) || []
    const plainTextItems = source.match(/^\s*textFormat:\s*Text\.PlainText\s*$/gm) || []
    assert.equal(plainTextItems.length, textItems.length,
      `${file} must render every Text item as plain text`)
  }
})

test("the panel waits for daemon status before calling a layout custom", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /property bool documentReady: false/)
  assert.match(qml, /if \(!root\.documentReady\) return root\.serviceActionPending \? "Starting hyprmoncfg…" : "Loading profile…"/)
  assert.match(qml, /root\.documentReady = true/)
})

test("an enabled service without IPC is a recoverable failure", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /readonly property bool serviceBroken:/)
  assert.match(qml, /title: "Restart hyprmoncfg"/)
  assert.match(qml, /\["systemctl", "--user", "restart", "hyprmoncfgd\.service"\]/)
})

test("an upgraded package whose daemon is still the old binary offers a restart", () => {
  // Installing runs as root and cannot restart a user service, so the panel has
  // to say so rather than leave the previous daemon quietly serving profiles.
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.14.0 (abc, 2026-08-18)", "1.13.0"), true)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.14.0 (abc, 2026-08-18)", "1.14.0"), false)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.19.0-rc.1", "1.19.0-rc.0"), true)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.19.0-rc.1", "1.19.0-rc.1"), false)

  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.24.1", "dev"), true)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.24.1", "unknown"), true)

  // Wait for the version probe and daemon handshake.
  assert.equal(Model.daemonNeedsRestart("", "1.13.0"), false)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg 1.14.0", ""), false)
  assert.equal(Model.daemonNeedsRestart("hyprmoncfg dev", "1.13.0"), false)

  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /readonly property bool daemonOutdated:/)
  assert.match(qml, /title: "Restart daemon"/)
  // Every subtitle has to fit the row: this panel elides, and a cut sentence
  // reads as a bug.
  const subtitles = qml.match(/subtitle: "[^"]+"/g) || []
  for (const subtitle of subtitles) {
    const text = subtitle.slice("subtitle: \"".length, -1)
    assert.ok(text.length <= 40, `subtitle too long to fit the row: ${text}`)
  }
  assert.match(qml, /else if \(root\.daemonOutdated\)/)
})

test("the panel does not present marketplace verification as an update alert", () => {
  const calls = []
  const activate = panelFunction("activateRow", {
    restartService() { calls.push("restart-service") }
  })

  activate("panel-updates")
  assert.deepEqual(calls, [])
  activate("restart-service")
  assert.deepEqual(calls, ["restart-service"])
  activate("unknown")

  // Marketplace verification is publication metadata, not a condition the
  // panel can turn into a useful update alert.
  const runtime = fs.readdirSync(path.join(__dirname, ".."))
    .filter(name => /\.(qml|js)$/.test(name))
    .map(name => fs.readFileSync(path.join(__dirname, "..", name), "utf8"))
    .join("\n")
  assert.doesNotMatch(runtime, /Panel updates|Review marketplace verification|panel-updates/)
  assert.doesNotMatch(runtime, /omarchy(?:-| )plugin(?:-| )update|git[^\n]*fetch|FETCH_HEAD|omarchy(?:-| )restart(?:-| )shell/)
})

test("action rows keep their cursor positions in step with what is on screen", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  // One list drives the rows, their indices, and the item count, so a new row
  // cannot land on top of another one's position.
  assert.match(qml, /readonly property var actionRows:/)
  assert.match(qml, /readonly property int layoutRowIndex: 1 \+ root\.actionRows\.length/)
  assert.match(qml, /rowIndex: 1 \+ index/)
  assert.match(qml, /return root\.layoutRowIndex \+ 1/)
  assert.doesNotMatch(qml, /serviceBroken \? 2 : 1/)
  assert.doesNotMatch(qml, /serviceBroken \? 3 : 2/)
})

test("Off is the strategy shown for a disabled planner and keeps the stored plan", () => {
  assert.deepEqual(Model.workspaceStrategyOptions().map(option => option.value),
    ["off", "manual", "sequential", "interleave"])
  assert.deepEqual(Model.workspaceStrategyOptions().map(option => option.label),
    ["Off", "Manual", "Sequential", "Interleaved"])
  assert.equal(Model.workspaceStrategyChoice({ enabled: false, strategy: "sequential" }), "off")
  assert.equal(Model.workspaceStrategyChoice({ strategy: "interleave" }), "off")
  assert.equal(Model.workspaceStrategyChoice({ enabled: true, strategy: "interleave" }), "interleave")
  assert.equal(Model.workspaceStrategyChoice({ enabled: true }), "manual")
  assert.equal(Model.workspaceOffMessage(), "Off: hyprmoncfg writes no workspace rules.")

  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: true, strategy: "sequential" }, "off"), { enabled: false })
  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: false, strategy: "sequential" }, "sequential"),
    { strategy: "sequential", enabled: true })
  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: true, strategy: "manual" }, "sequential"),
    { strategy: "sequential", group_size: 3 })
  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: true, strategy: "interleave", group_size: 1 }, "sequential"),
    { strategy: "sequential", group_size: 3 }, "an interleaved group size of 1 does not carry into Sequential")
  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: true, strategy: "manual", group_size: 4 }, "sequential"),
    { strategy: "sequential" }, "a chosen group size survives a strategy round trip")
  assert.deepEqual(Model.workspaceStrategyChanges({ enabled: false, strategy: "sequential", group_size: 1 }, "sequential"),
    { strategy: "sequential", enabled: true }, "re-enabling keeps a deliberate sequential group size")
})

test("choosing Off edits only enabled and choosing a strategy from Off re-enables", () => {
  const edits = []
  const settings = { enabled: true, strategy: "manual", group_size: 4, max_workspaces: 8,
    monitor_order: ["a", "b"], persist_all: true, rules: [{ workspace: "1", output_key: "a" }] }
  const root = { draftProfile: { workspaces: settings }, workspacePlan: [],
    manualWorkspaceRulesInitialized: false, editWorkspaces: value => edits.push(value) }
  const change = panelFunction("changeWorkspaceStrategy", root)

  change("off")
  assert.deepEqual(edits.pop(), { enabled: false })

  root.draftProfile = { workspaces: { ...settings, enabled: false, strategy: "sequential" } }
  change("sequential")
  assert.deepEqual(edits.pop(), { strategy: "sequential", enabled: true })

  // Leaving Off for Manual still seeds assignments from the plan.
  root.draftProfile = { outputs: [{ key: "a", name: "DP-1", enabled: true }],
    workspaces: { enabled: false, strategy: "sequential", max_workspaces: 2, monitor_order: ["a"] } }
  change("manual")
  const manual = edits.pop()
  assert.equal(manual.enabled, true)
  assert.equal(manual.strategy, "manual")
  assert.equal(manual.rules.length, 2)
})

test("workspace keyboard cycles Off first and Off leaves only Strategy", () => {
  const choices = []
  const edits = []
  const root = { managedChecked: true, editPending: false, previewTransaction: "",
    draftProfile: { workspaces: { enabled: false, strategy: "sequential", max_workspaces: 9 } },
    workspaceKeyboardIndex: 0, workspacesOff: true, workspaceGroupSizeApplicable: false,
    workspacePlanKeyboardCount: () => 1, pickerOfferVisible: true,
    workspacePersistenceKeyboardIndex: -1, workspaceListKeyboardStart: 1, workspaceValueMaximum: 100,
    editorDocument: { workspace_persistence_supported: true },
    workspaceStrategyOptions: Model.workspaceStrategyOptions(),
    changeWorkspaceStrategy: value => choices.push(value), editWorkspaces: value => edits.push(value),
    setWorkspaceCount: value => edits.push({ count: value }), bounded: (v, lo, hi) => Math.min(hi, Math.max(lo, v)) }
  const adjust = panelFunction("adjustWorkspaceKeyboard", root)
  adjust(1)
  adjust(-1)
  assert.deepEqual(choices, ["manual", "interleave"])
  root.draftProfile.workspaces.enabled = true
  root.draftProfile.workspaces.strategy = "interleave"
  adjust(1)
  assert.equal(choices.pop(), "off")
  // A daemon that saves Per display puts it after Interleaved.
  root.workspaceStrategyOptions = Model.workspaceStrategyOptions(["per_display"])
  adjust(1)
  assert.equal(choices.pop(), "per_display")

  // While Off, rows after Strategy are inert even if a cursor lands on them.
  root.draftProfile.workspaces.enabled = false
  for (const index of [1, 2, 3]) {
    root.workspaceKeyboardIndex = index
    adjust(1)
  }
  assert.deepEqual(edits, [])
  const count = panelFunction("workspaceKeyboardCount", root)
  assert.equal(count(), 2)
  root.pickerOfferVisible = false
  assert.equal(count(), 1)
})

test("Per display is offered only by a daemon that can save it", () => {
  assert.deepEqual(Model.workspaceStrategyOptions(["manual", "sequential", "interleave"]).map(option => option.value),
    ["off", "manual", "sequential", "interleave"])
  assert.deepEqual(Model.workspaceStrategyOptions(["manual", "sequential", "interleave", "per_display"]).map(option => option.label),
    ["Off", "Manual", "Sequential", "Interleaved", "Per display"])
  // A saved profile still reads by name even before the daemon is known.
  // Per display counts its workspaces per display; max_workspaces is inert.
  assert.equal(Model.profileWorkspaceSummary({ workspaces: { enabled: true, strategy: "per_display", max_workspaces: 6 } }), "Per display · 10 workspaces")
  assert.equal(Model.profileWorkspaceSummary({ workspaces: { enabled: true, strategy: "per_display", slots_per_display: 4 } }), "Per display · 4 workspaces")
  assert.equal(Model.workspacePerDisplayDelegate({ workspace_per_display_delegate: "omarchy" }), "omarchy")
  assert.equal(Model.workspacePerDisplayDelegate({}), "")
})

test("Omarchy's per-display workspaces leave only Strategy and the count editable", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /workspacePersistenceKeyboardIndex: root\.workspacesOff \|\| root\.workspacePerDisplayDelegated \? -1/)
  assert.match(qml, /workspaceListKeyboardStart: root\.workspacesOff \? 1\s+: root\.workspacePerDisplayDelegated \? 2/)
  assert.match(qml, /if \(root\.workspacesOff \|\| root\.workspacePerDisplayDelegated\) return root\.workspaceListKeyboardStart/)
  assert.match(qml, /label: "Persistence"\s+value: "Set by Omarchy"/)
  assert.match(qml, /model: root\.workspacesOff \|\| root\.workspacePerDisplayDelegated/)
})

test("Off replaces the Enabled toggle, hides plan controls, and explains the empty plan", () => {
  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  const planner = qml.slice(qml.indexOf('title: "Workspace Planner"'), qml.indexOf('title: "Monitor Layout"', qml.indexOf('title: "Workspace Plan"')))
  assert.doesNotMatch(qml, /workspaceEnabledToggle/)
  assert.doesNotMatch(planner, /label: "Enabled"/)
  assert.doesNotMatch(qml, /"preview only"/)
  assert.match(planner, /options: root\.workspaceStrategyOptions\s+value: root\.workspaceStrategyChoice/)
  assert.match(planner, /label: "Workspaces"\s+value: "—"/)
  assert.match(planner, /label: "Persistence"\s+value: "—"/)
  assert.match(planner, /Row \{\s+visible: !root\.workspacesOff && !root\.workspacePerDisplay/)
  assert.match(planner, /id: workspacePersistenceDropdown\s+visible: !root\.workspacesOff/)
  assert.match(planner, /id: manualAssignmentList\s+visible: !root\.workspacesOff/)
  assert.match(planner, /model: root\.workspacesOff \? \[\] : root\.workspaceRows/)
  assert.match(planner, /text: root\.workspacesOff \? Model\.workspaceOffMessage\(\) : "No workspace rules configured"/)
  assert.match(qml, /workspacePlan: root\.workspacesOff \? \[\] : root\.workspacePlan\s+emphasis: "workspaces"/)
  assert.match(qml, /if \(!settings\.enabled \|\| String\(settings\.strategy \|\| ""\) !== "manual"/)
})

test("display notes name a display without a mode and one the daemon stepped down", () => {
  const monitors = [
    { key: "desk", name: "DP-1", enabled: true, width: 2560, height: 1440, health: "usable" },
    { key: "msi", name: "DP-2", enabled: true, width: 3840, height: 2160, health: "usable",
      fallback: { reason: "dropping", running: "at 120 Hz without VRR" } },
    { key: "hdmi", name: "HDMI-A-1", enabled: true, width: 0, height: 0, health: "no_signal" },
    { key: "asleep", name: "DP-3", enabled: true, width: 0, height: 0, health: "sleeping" },
    { key: "off", name: "eDP-1", enabled: false, width: 0, height: 0, health: "off" },
  ]
  assert.deepEqual(Model.displayNotes(monitors), {
    msi: "Running at 120 Hz without VRR",
    hdmi: "No usable signal",
  })
  // Older daemons send no health: a zero-size mode stands in for no signal.
  assert.deepEqual(Model.displayNotes([{ key: "old", name: "DP-9", enabled: true, width: 0, height: 0 }]),
    { old: "No usable signal" })
  assert.equal(Model.hiddenDisplays(monitors), "No usable signal: HDMI-A-1   Off: eDP-1")
})

test("a display without a mode gets a named row instead of a card", () => {
  const profile = { outputs: [
    { key: "desk", name: "DP-1", enabled: true, width: 2560, height: 1440, scale: 1 },
    { key: "hdmi", name: "HDMI-A-1", enabled: true, width: 2560, height: 1440, scale: 1, x: 2560 },
  ] }
  const notes = { hdmi: "No usable signal" }
  const editor = [{ key: "desk" }, { key: "hdmi" }]
  assert.deepEqual(Model.profileLayoutDisplays(profile, editor, notes).map(d => d.key), ["desk"])
  assert.deepEqual(Model.nonSpatialDisplays(profile, editor, false, notes),
    [{ key: "hdmi", name: "HDMI-A-1", state: "No usable signal" }])
  // Without notes nothing changes, so older callers keep their canvas.
  assert.deepEqual(Model.profileLayoutDisplays(profile, editor).map(d => d.key), ["desk", "hdmi"])
  assert.deepEqual(Model.nonSpatialDisplays(profile, editor, false), [])
})

test("automatic selection can be paused without an exact match by previewing the recommended profile", () => {
  // Panel #20: the toggle used to stay disabled whenever no saved profile was
  // exactly on screen, with no reason given.
  assert.equal(Model.automaticSelectionCanToggle(true, "", "2 External"), true)
  assert.equal(Model.automaticSelectionCanToggle(true, "", ""), false)
  assert.equal(Model.automaticSelectionCanToggle(true, "Desk", ""), true)
  assert.equal(Model.automaticSelectionCanToggle(false, "", ""), true)
  assert.equal(Model.automaticSelectionNote(true, false, "", "2 External"),
    "Turning this off previews 2 External and keeps it if you confirm")
  assert.equal(Model.automaticSelectionNote(true, false, "", ""),
    "Save a profile for these displays to turn this off")
  assert.equal(Model.automaticSelectionNote(true, false, "Desk", "Desk"),
    "Matches your connected displays to your saved profiles")
  assert.equal(Model.automaticSelectionNote(true, true, "", ""), "Updating profile selection mode…")

  const calls = []
  const root = {
    managedChecked: true, backendConnected: true, profileModePending: false, previewTransaction: "",
    activeProfile: "", recommendedProfile: "2 External", lastError: "old",
    previewProfile: name => calls.push(["preview", name]),
    send: (method, params) => calls.push([method, params]),
  }
  panelFunction("setProfileAutomatic", root)(false)
  assert.deepEqual(calls, [["preview", "2 External"]])
  assert.equal(root.profileModePending, false, "the preview, not set_profile_auto, pauses matching")

  calls.length = 0
  root.activeProfile = "2 External"
  panelFunction("setProfileAutomatic", root)(false)
  assert.equal(JSON.stringify(calls), JSON.stringify([["set_profile_auto", { enabled: false }]]))
})

test("lid-closed match reasons have labels", () => {
  const rows = Model.profileMatchReasonRows({ match_score: 300, match_reasons: [
    { kind: "lid_closed_kept_off", count: 1, points: 100 },
    { kind: "lid_closed_on", count: 1, points: 50 },
  ] })
  assert.equal(rows[0].value, "+100   1 display built-in, kept off with the lid closed")
  assert.equal(rows[1].value, "+50   1 display built-in, turned off by the closed lid")
})

test("another unit of a saved model has a match reason label", () => {
  const rows = Model.profileMatchReasonRows({ match_score: 160, match_reasons: [
    { kind: "connected", count: 1, points: 100 },
    { kind: "connected_same_model", count: 1, points: 60 },
  ] })
  assert.equal(rows[1].value, "+60   1 display connected, same model, different unit")
  assert.equal(rows[1].positive, true)
})

test("expanded mode survives the bar rebuild a preview triggers", () => {
  const guard = previewGuard()
  guard.root.setPanelExpanded(true)
  assert.equal(guard.root.panelExpanded, true)
  guard.root.setPanelExpanded(false)
  assert.equal(guard.root.panelExpanded, false)

  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /root\.previewCoordinator\.setPanelExpanded\(root\.expanded\)/)
  assert.match(qml, /onPreviewCoordinatorChanged: root\.restorePanelExpanded\(\)/)
  assert.match(qml, /Component\.onCompleted: \{[^}]*root\.restorePanelExpanded\(\)/)
  const panel = { expanded: false, previewCoordinator: { panelExpanded: true } }
  panelFunction("restorePanelExpanded", panel)()
  assert.equal(panel.expanded, true, "a rebuilt panel comes back expanded")
})


test("the picker opens only Workspaces on its own monitor without replacing the draft", () => {
  const draft = {name:"Unapplied edit"}
  let opened = 0
  const root = {workspaceOnly:false, expanded:false, activePage:"layout", draftProfile:draft,
    draftDirty:true, previewCoordinator:{}, open:()=>opened++}
  const open = panelFunction("openWorkspacePage",root,{panel:{screen:{name:"DP-1"}}})
  open({screen:"DP-2",x:10,y:0,width:140,height:26})
  assert.equal(opened,0)
  open({screen:"DP-1",x:10,y:0,width:140,height:26})
  assert.equal(opened,1)
  assert.equal(root.workspaceOnly,true)
  assert.equal(root.activePage,"workspaces")
  assert.equal(root.expanded,true)
  assert.equal(root.draftProfile,draft)
  assert.equal(root.draftDirty,true)
  assert.equal(root.previewCoordinator.workspacePageHandled,true)
})
test("workspace-only navigation cannot enter hidden tabs and survives preview recovery", () => {
  const root = {workspaceOnly:true,activePage:"workspaces",keyboardHelpOpen:false,previewTransaction:""}
  const key = panelFunction("handleExpandedText",root)
  for (const number of ["1","2","3"]) key(number)
  assert.equal(root.activePage,"workspaces")
  root.workspaceOnly=false
  key("3")
  assert.equal(root.activePage,"profiles")
  const rebuilt={expanded:false,workspaceOnly:false,activePage:"layout",previewCoordinator:{panelExpanded:true,panelWorkspaceOnly:true}}
  panelFunction("restorePanelExpanded",rebuilt)()
  assert.equal(rebuilt.workspaceOnly,true)
  assert.equal(rebuilt.activePage,"workspaces")
})
test("the picker opens the existing setup UI until the daemon is ready", () => {
  for (const workspaceSetupRequired of [true,false]) {
    const root={workspaceOnly:false,workspaceSetupRequired,expanded:false,activePage:'layout',open:()=>{}}
    panelFunction('openWorkspacePage',root,{panel:{screen:{name:'DP-1'}}})({screen:'DP-1'})
    assert.equal(root.workspaceOnly,true)
    assert.equal(root.expanded,!workspaceSetupRequired)
    assert.equal(root.activePage,'workspaces')
    root.previewCoordinator={panelWorkspaceOnly:true,panelExpanded:true}
    panelFunction('restorePanelExpanded',root)()
    assert.equal(root.expanded,!workspaceSetupRequired)
  }
})
test("opening display settings returns to the display icon and preserves edits and previews", () => {
  for (const previewTransaction of ["", "active-preview"]) {
    const draft = {name:"Workspace edits", workspaces:{total:9}}
    const origin = {screen:"DP-1",x:10,y:0,width:140,height:26}
    const root = {workspaceOnly:true,expanded:true,activePage:"workspaces",
      draftProfile:draft,draftDirty:true,previewTransaction,workspaceLaunchOrigin:origin}
    let focused = false
    panelFunction("showDisplaySettings",root,{keyCatcher:{forceActiveFocus:()=>{focused=true}}})()
    assert.equal(root.workspaceOnly,false)
    assert.equal(root.activePage,"layout")
    assert.equal(root.expanded,true)
    assert.equal(root.draftProfile,draft)
    assert.equal(root.draftDirty,true)
    assert.equal(root.previewTransaction,previewTransaction)
    assert.equal(root.workspaceLaunchOrigin,null)
    assert.equal(focused,true)
  }
})
test("the picker UI route never sends a daemon command", () => {
  const guard=previewGuard()
  guard.root.workspacePageRequested=()=>{guard.root.workspacePageHandled=true}
  assert.equal(guard.root.openWorkspacePage('{}'),'ok')
  assert.equal(guard.root.openWorkspacePage('broken'),'invalid request')
  assert.deepEqual(guard.requests,[])
})

test('workspace switching from the planner is direct and blocked during drafts or previews', () => {
  const calls=[]
  const root={workspaceOnly:true,pickerBlockedReason:'',close:()=>calls.push('close')}
  const switchWorkspace=panelFunction('switchWorkspace',root,{Picker:require('./script')('WorkspacePicker.js'),Hyprland:{usingLua:true,dispatch:value=>calls.push(value)}})
  switchWorkspace(4)
  assert.deepEqual(calls,['hl.dsp.focus({ workspace = "4" })','close'])
  calls.length=0
  root.pickerBlockedReason='Save your changes first'
  switchWorkspace(5)
  assert.deepEqual(calls,[])
})

test("the panel offers Rename and Calibrate only to a daemon that supports them", () => {
  const panel = require("node:fs").readFileSync(require("node:path").join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(panel, /root\.document\.daemon\.rename_supported === true/)
  assert.match(panel, /root\.renameSupported \? \[\{ id: "rename"/)
  assert.match(panel, /root\.rotation\.calibration_supported === true/)
  assert.match(panel, /send\("rename_profile", \{ name: name, new_name: next \}/)
})

test("Per display counts workspaces per display, 1 to 10, absent meaning 10", () => {
  assert.equal(Model.workspaceSlotsPerDisplay({}), 10)
  assert.equal(Model.workspaceSlotsPerDisplay({ slots_per_display: 0 }), 10)
  assert.equal(Model.workspaceSlotsPerDisplay({ slots_per_display: 4 }), 4)
  assert.equal(Model.workspaceSlotsPerDisplay({ slots_per_display: 11 }), 10)
  assert.equal(Model.workspaceSlotsPerDisplay(undefined), 10)

  const edits = []
  const root = { managedChecked: true, editPending: false, previewTransaction: "",
    draftProfile: { workspaces: { enabled: true, strategy: "per_display", max_workspaces: 9 } },
    workspaceKeyboardIndex: 1, workspacesOff: false, workspacePerDisplay: true,
    workspacePerDisplayDelegated: true, workspaceGroupSizeApplicable: false,
    workspacePlanKeyboardCount: () => 2, pickerOfferVisible: false,
    workspacePersistenceKeyboardIndex: -1, workspaceListKeyboardStart: 2, workspaceSlotsMaximum: 10,
    editorDocument: { workspace_persistence_supported: true },
    bounded: (v, lo, hi) => Math.min(hi, Math.max(lo, v)),
    editWorkspaces: value => edits.push(JSON.parse(JSON.stringify(value))) }
  root.setWorkspaceSlots = panelFunction("setWorkspaceSlots", root)
  const adjust = panelFunction("adjustWorkspaceKeyboard", root)
  // Editable under Omarchy too, and clamped to the ten-wide block.
  adjust(1)
  assert.deepEqual(edits.pop(), { slots_per_display: 10 })
  adjust(-1)
  assert.deepEqual(edits.pop(), { slots_per_display: 9 })
  root.draftProfile.workspaces.slots_per_display = 1
  adjust(-1)
  assert.deepEqual(edits.pop(), { slots_per_display: 1 })
  root.workspacePerDisplayDelegated = false
  root.draftProfile.workspaces.slots_per_display = 5
  adjust(1)
  assert.deepEqual(edits.pop(), { slots_per_display: 6 })
  // It never edits max_workspaces, which Per display ignores.
  assert.equal(edits.length, 0)

  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /id: workspaceSlotsField[\s\S]*?from: 1\s+to: root\.workspaceSlotsMaximum\s+value: Model\.workspaceSlotsPerDisplay/)
  assert.match(qml, /"workspace\.perDisplayCount", "%1 per display",\s+workspaceSlotsField\.value/)
})

test("Per display plans read by slot, keeping global IDs for rules and switching", () => {
  const profile = { outputs: [{ key: "a", name: "eDP-1" }, { key: "b", name: "DP-1" }],
    workspaces: { enabled: true, strategy: "per_display", slots_per_display: 3 } }
  const plan = [
    { output_key: "a", workspaces: ["1", "2", "3"] },
    { output_key: "b", workspaces: ["11", "12", "13"] },
    { output_key: "c", workspaces: ["30"] }
  ]
  const rows = Model.workspacePlanRows(plan, profile)
  assert.deepEqual(rows.map(row => row.workspaces), ["1, 2, 3", "1, 2, 3 (11-13)", "10 (30)"])
  assert.deepEqual(rows.map(row => row.ids), ["1, 2, 3", "11, 12, 13", "30"])
  assert.ok(rows.every(row => row.slots === true))
  assert.equal(Model.workspaceSlot("20"), "10")
  assert.equal(Model.workspaceSlot(21), "1")
  assert.equal(Model.workspaceSlot("name"), "name")

  // Other strategies, and Off, keep bare global IDs.
  profile.workspaces.strategy = "sequential"
  assert.equal(Model.workspacePlanRows(plan, profile)[1].workspaces, "11, 12, 13")
  profile.workspaces = { enabled: false, strategy: "per_display" }
  assert.equal(Model.workspacePlanRows(plan, profile)[1].workspaces, "11, 12, 13")

  const qml = fs.readFileSync(path.join(__dirname, "..", "Panel.qml"), "utf8")
  assert.match(qml, /workspaceIds: Picker\.workspaceIds\(String\(modelData\.ids \|\| ""\)\)\s+slotLabels: modelData\.slots === true/)
  const row = fs.readFileSync(path.join(__dirname, "..", "WorkspacePlanRow.qml"), "utf8")
  assert.match(row, /text: root\.slotLabels \? Model\.workspaceSlot\(modelData\) : String\(modelData\)/)
  assert.match(row, /onClicked: root\.chosen\(Number\(modelData\)\)/)
})

test('the display canvas labels per-display workspaces by slot and keeps IDs elsewhere', () => {
  assert.equal(Model.workspaceSlotLabels({ workspaces: { enabled: true, strategy: 'per_display' } }), true)
  assert.equal(Model.workspaceSlotLabels({ workspaces: { enabled: false, strategy: 'per_display' } }), false)
  assert.equal(Model.workspaceSlotLabels({ workspaces: { enabled: true, strategy: 'sequential' } }), false)
  assert.equal(Model.workspaceSlotLabels(null), false)
  assert.deepEqual(['11', '12', '20'].map(Model.workspaceSlot), ['1', '2', '10'])
  const canvas = require('node:fs').readFileSync(require('node:path').join(__dirname, '..', 'DisplayCanvas.qml'), 'utf8')
  assert.match(canvas, /root\.slotLabels && card\.chipsFit \? Model\.workspaceSlot\(modelData\)/)
  assert.match(canvas, /registerChip\(String\(modelData\), chip\)/)
})

// Issue #54: a TUI whose connection blips makes its preview reclaimable for a
// moment. Once the TUI (or anyone else) holds it again, the guard must step
// aside instead of offering a Keep the daemon will refuse.
test("the guard drops an adopted preview once another client holds it again", () => {
  const guard = previewGuard()
  const preview = { transaction_id: "tui", deadline: new Date(Date.now() + 10000).toISOString(), profile_name: "Desk", reclaimable: true }
  guard.receive({ type: "event", event: "status", data: { daemon: { preview } } })
  assert.equal(guard.root.stage, "confirm")
  guard.receive({ type: "event", event: "status", data: { daemon: { preview: { ...preview, reclaimable: false } } } })
  assert.equal(guard.root.opened, false)
  assert.equal(guard.root.transactionId, "")
  assert.equal(guard.root.keep(), false)
  assert.equal(guard.requests.filter(request => request.method === "commit").length, 0)
})

test("the guard keeps its own preview and an adopted one it is confirming", () => {
  const guard = previewGuard()
  const deadline = new Date(Date.now() + 10000).toISOString()
  guard.root.startDraftPreview({ name: "Desk" }, 10)
  guard.receive({ type: "response", id: guard.requests[0].id, result: { id: "ours", deadline } })
  guard.receive({ type: "event", event: "status", data: { daemon: { preview: { transaction_id: "ours", deadline, reclaimable: false } } } })
  assert.equal(guard.root.stage, "confirm")

  const adopted = previewGuard()
  const preview = { transaction_id: "orphan", deadline, reclaimable: true }
  adopted.receive({ type: "event", event: "status", data: { daemon: { preview } } })
  assert.equal(adopted.root.keep(), true)
  // The commit itself reclaims the transaction for this connection.
  adopted.receive({ type: "event", event: "status", data: { daemon: { preview: { ...preview, reclaimable: false } } } })
  assert.equal(adopted.root.stage, "confirm")
  // A failed save leaves the preview armed and now owned by this connection.
  adopted.receive({ type: "response", id: adopted.requests[0].id, error: { message: "could not save profile" } })
  adopted.receive({ type: "event", event: "status", data: { daemon: { preview: { ...preview, reclaimable: false } } } })
  assert.equal(adopted.root.stage, "confirm")
  assert.equal(adopted.root.actionError, "could not save profile")
  assert.equal(adopted.root.revert(), true)
})

test("the guard steps aside when the daemon says another client holds the preview", () => {
  const guard = previewGuard()
  guard.root.syncPreview({ transaction_id: "tui", reclaimable: true })
  assert.equal(guard.root.keep(), true)
  guard.receive({ type: "response", id: guard.requests[0].id,
    error: { code: "operation_failed", message: "interactive preview belongs to another client" } })
  assert.equal(guard.root.opened, false)
  assert.equal(guard.root.transactionId, "")
})

test("the panel drops an adopted preview once another client holds it again", () => {
  const cleared = []
  const root = { previewTransaction: "", ownedPreviewTransaction: "", previewPending: false, opened: true,
    previewCoordinator: null, previewCoordinatorReady: () => false,
    updatePreviewClock() {}, clearPreview(reload) { cleared.push(reload); root.previewTransaction = "" } }
  const sync = panelFunction("syncDaemonPreview", root, { previewTimer: { start() {} }, previewRecoveryTimer: { running: false, start() {} } })
  sync({ transaction_id: "tui", reclaimable: true })
  assert.equal(root.previewTransaction, "tui")
  sync({ transaction_id: "tui", reclaimable: false })
  assert.equal(root.previewTransaction, "")
  assert.deepEqual(cleared, [false])

  root.ownedPreviewTransaction = "ours"
  root.previewTransaction = "ours"
  sync({ transaction_id: "ours", reclaimable: false })
  assert.equal(root.previewTransaction, "ours")
})
