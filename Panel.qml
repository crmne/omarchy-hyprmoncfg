import QtQuick
import QtQuick.Controls
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "WorkspacePicker.js" as Picker
import "Strings.js" as Strings

Panel {
  id: root
  moduleName: "crmne.hyprmoncfg"
  ipcTarget: "crmne.hyprmoncfg"
  manageIpc: false

  property var anchorItem: null
  property var workspaceLaunchOrigin: null
  // The bar window's content item, taken when the picker opens the page.
  property Item workspaceLaunchContent: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  property bool installed: false
  property string installedVersion: ""
  property string installedPackage: ""
  property bool installingBinary: false
  property bool compatible: false
  property bool checkingInstallation: true
  property bool installationStateKnown: false
  property bool installing: false
  property bool serviceEnabled: false
  property bool serviceActive: false
  property bool serviceStateKnown: false
  property bool serviceActionPending: false
  property bool serviceTargetManaged: false
  property string serviceAction: ""
  property bool connectionGrace: false
  property bool backendConnected: backendSocket.connected
  property var document: ({ profiles: [], monitors: [], daemon: { running: false } })
  property bool documentReady: false
  property string lastError: ""
  property int requestSequence: 0
  property var pendingMethods: ({})
  property var pendingContexts: ({})
  property int statusRevision: 0
  readonly property bool readPending: Object.keys(root.pendingMethods).some(function(id) {
    return ["status", "subscribe", "editor_state"].indexOf(root.pendingMethods[id]) >= 0
  })
  property bool displaysConnecting: false
  property bool statusRetry: false
  property bool editorRetry: false
  property int cursorIndex: 0
  property bool cursorActive: false
  property bool keyboardHelpOpen: false
  property var pickerStatus: null
  readonly property bool pickerOfferVisible: !root.pickerStatus || !root.pickerStatus.enabled
  readonly property string pickerBlockedReason: root.editorPreviewBlocked || root.identifyBlockedByPreview
    ? Strings.t("picker.blockedPreview", "Finish the display preview before changing the bar.")
    : root.draftDirty || root.editPending || root.creatingProfile
      ? Strings.t("picker.blockedDraft", "Save or discard your changes before changing the bar.")
      : root.installing || root.serviceActionPending ? Strings.t("picker.blockedBusy", "Wait for the current operation to finish.") : ""
  readonly property var pickerOffer: pickerProbe.running
    ? ({ action: "", label: Strings.t("picker.checking", "Checking…"), description: Strings.t("picker.grouped", "Workspaces grouped by monitor in your bar."), enabled: false })
    : Picker.offer(root.pickerStatus, Array.isArray(root.document.workspace_plan),
        Array.isArray(root.document.workspace_plan) && root.document.workspace_plan.some(function(group) { return group.workspaces && group.workspaces.length > 0 }),
        root.pickerBlockedReason !== "")
  readonly property string pickerScript: decodeURIComponent(String(Qt.resolvedUrl("scripts/workspace-picker.rb")).replace(/^file:\/\//, ""))
  property string keyboardLayoutPane: "canvas"
  property int keyboardInspectorField: 0
  property int workspaceKeyboardIndex: 0
  property bool manualWorkspaceRulesInitialized: false
  property bool execEditing: false
  property string renameProfileName: ""
  property string renameDraft: ""
  property string renamedProfileName: ""
  readonly property bool prioritySupported: !!(root.document && root.document.daemon && root.document.daemon.priority_supported === true)
  readonly property bool renameSupported: !!(root.document && root.document.daemon && root.document.daemon.rename_supported === true)
  property string execDraft: ""
  property string deleteProfileName: ""

  property var editorDocument: ({
    profile: { outputs: [], workspaces: {} },
    profiles: [],
    displays: [],
    workspace_plan: [],
    profile_workspace_plans: ({})
  })
  property var draftProfile: ({ outputs: [], workspaces: {} })
  property var profileDefaults: ({ outputs: [], workspaces: {} })
  property var workspacePlan: []
  property bool editorReady: false
  property bool editorLoading: false
  property bool editorRefreshQueued: false
  property bool editorResetQueued: false
  property int monitorTopologyRevision: 0
  property int editorInteractionRevision: 0
  // Completed previews also invalidate reads that began before the transition.
  property int editorPreviewRevision: 0
  readonly property bool editorPreviewBlocked: root.previewPending || root.previewTransaction !== ""
    || (!!root.previewCoordinator && (root.previewCoordinator.requestPending === true
      || root.previewCoordinator.actionPending === true
      || String(root.previewCoordinator.transactionId || "") !== ""))
  readonly property bool editorRefreshBlocked: !root.opened || root.draftDirty
    || root.creatingProfile || root.editPending || root.profileModePending || root.priorityPending
    || root.editorPreviewBlocked
    || keyCatcher.blocked
  readonly property bool editorSnapshotStale: root.editorRefreshQueued || root.editorRetry
    || root.statusRetry || root.displaysConnecting
    || !Model.monitorSnapshotsMatch(root.document, root.editorDocument)
  property bool editPending: false
  property bool draftDirty: false
  property string sourceProfile: ""
  property string suggestedProfile: ""
  property string selectedOutputKey: ""
  property string activePage: "layout"
  property bool expanded: false
  property bool workspaceOnly: false
  // The picker uses this panel's installer and service controls until its
  // daemon is ready. Keep edits and preview recovery visible across a restart.
  readonly property bool workspaceSetupRequired: root.workspaceOnly
    && (!root.compatible || !root.backendConnected)
    && !root.draftDirty && !root.editorPreviewBlocked
  onWorkspaceSetupRequiredChanged: {
    if (root.workspaceOnly) root.expanded = !root.workspaceSetupRequired
  }
  property string inspectorPage: "display"
  property string selectedSavedProfileName: ""
  property string profileChoice: ""
  property bool profileModePending: false
  property bool priorityPending: false
  property bool creatingProfile: false
  property string saveName: ""
  property string previewTransaction: ""
  // The preview this panel started or asked to settle, as opposed to one it
  // adopted while the daemon offered it as reclaimable.
  property string ownedPreviewTransaction: ""
  property string previewKind: ""
  property string previewDeadline: ""
  property int previewSeconds: 0
  property bool previewPending: false
  onPreviewPendingChanged: { root.statusRevision++; root.editorPreviewRevision++ }
  onPreviewTransactionChanged: { root.statusRevision++; root.editorPreviewRevision++ }
  readonly property bool identifyBlockedByPreview: root.previewPending || root.previewTransaction !== ""
    || !!root.daemonPreview || (!!root.previewCoordinator && root.previewCoordinator.opened === true)
  onIdentifyBlockedByPreviewChanged: {
    if (root.identifyBlockedByPreview && root.previewCoordinator
        && typeof root.previewCoordinator.cancelIdentify === "function") root.previewCoordinator.cancelIdentify()
  }
  property int brightnessPercent: 1
  property int pendingBrightnessPercent: 1
  property bool brightnessAvailable: false
  property bool brightnessLoading: false
  property bool brightnessReadQueued: false
  property string brightnessReadConnector: ""
  property bool brightnessSetQueued: false
  property string brightnessSetConnector: ""
  property string pendingBrightnessConnector: ""

  // Automatic reads must not replace input started after their request. The
  // existing key catcher also covers text buffers, dropdowns, and exec editing.
  onEditorRefreshBlockedChanged: root.editorInteractionRevision++
  onSelectedSavedProfileNameChanged: root.editorInteractionRevision++
  onSelectedOutputKeyChanged: root.editorInteractionRevision++
  onProfileChoiceChanged: root.editorInteractionRevision++

  readonly property var monitorSummaries: document && document.monitors instanceof Array ? document.monitors : []
  readonly property var layoutDisplays: root.daemonPreview && root.daemonPreview.profile
    ? Model.profileLayoutDisplays(root.daemonPreview.profile, root.editorDocument.displays)
    : (root.editorReady
      ? Model.profileLayoutDisplays(root.draftProfile, root.editorDocument.displays)
      : Model.layoutDisplays(root.backendConnected ? monitorSummaries : [], Quickshell.screens || []))
  readonly property var layoutBounds: Model.layoutBounds(layoutDisplays)

  // ---- Content-sized panel. The math lives in Model.js; QML only feeds it
  // measured content heights and binds to the result.
  readonly property real sizingUnit: Style.spaceReal(1)
  // Extend | Mirror, offered above the stage for a laptop with an external.
  readonly property var displayMode: Model.displayModeState(root.draftProfile, root.editorDocument.displays)
  readonly property bool displayModeEnabled: root.managedChecked && root.editorReady && !root.editPending
    && !root.editorPreviewBlocked
  // With one display there is nothing to arrange; rotation stays reachable.
  readonly property bool rotatable: root.managedChecked && root.editorReady && !root.editPending
    && root.previewTransaction === ""
  readonly property bool arrangeable: !Model.singleDisplay(root.draftProfile, root.editorDocument.displays)
  readonly property bool layoutOffRow: Model.nonSpatialDisplays(root.daemonPreview && root.daemonPreview.profile
    ? root.daemonPreview.profile : root.draftProfile, root.editorDocument.displays, false, root.displayNotes).length > 0
  readonly property var profileBounds: Model.layoutBounds(Model.profileLayoutDisplays(
    root.selectedSavedProfile || ({ outputs: [] }), root.editorDocument.displays))
  readonly property bool profileOffRow: Model.nonSpatialDisplays(root.selectedSavedProfile || ({ outputs: [] }),
    root.editorDocument.displays, true, root.displayNotes).length > 0
  readonly property real panelHorizontalInset: panel.padding * 2
    + Border.left(panel.borderSpec) + Border.right(panel.borderSpec)
  readonly property var panelLayout: Model.expandedPanelLayout({
    unit: root.sizingUnit,
    page: root.activePage,
    bounds: root.layoutBounds,
    offRow: root.layoutOffRow,
    modeRow: root.displayMode.available,
    chromeHeight: editorNav.height + Style.space(20) + editorFooter.height
      + (previewBanner.visible ? previewBanner.height + Style.space(8) : 0),
    // The active inspector page sets the height, so the Color tab grows the panel
    // instead of scrolling; the viewport only scrolls once the screen clamps it.
    // Sized closed, so opening Advanced never resizes the panel or moves the canvas.
    inspectorHeight: inspectorTabs.implicitHeight + Style.space(8)
      + (root.inspectorPage === "display"
        ? displayControls.implicitHeight - (root.displayAdvancedOpen ? displayAdvanced.implicitHeight + displayControls.spacing : 0)
        : colorControls.implicitHeight - (root.colorAdvancedOpen ? colorAdvanced.implicitHeight + colorControls.spacing : 0)),
    hardwareHeight: inspectorPane.implicitHeight,
    profileBounds: root.profileBounds,
    profileOffRow: root.profileOffRow,
    profileCount: profileEntries.count,
    profileListHeaderHeight: Style.space(30) + profileListTop.implicitHeight + Style.space(6),
    profileDetailsHeight: Style.space(30) + profileDetailsContent.implicitHeight,
    // Fixed settings plus Monitor order rows; the manual list is counted as rows.
    workspaceSettingsHeight: Style.space(30) + workspaceSettingsColumn.implicitHeight
      - (manualAssignmentList.visible ? manualAssignmentList.height + workspaceSettingsColumn.spacing : 0),
    workspaceRowCount: manualAssignmentList.visible ? root.manualWorkspaceRows.length : 0,
    workspacePlanHeight: workspacePlanPane.height + (root.pickerOfferVisible ? workspacePickerOffer.implicitHeight + Style.space(32) : 0),
    availableWidth: panel.availableCardWidth - root.panelHorizontalInset,
    availableHeight: panel.availableCardHeight - panel.verticalContentInset
  })
  readonly property var compactLayout: Model.compactPanelLayout({
    headerHeight: compactHeader.implicitHeight,
    bodyHeight: compactBodyColumn.implicitHeight,
    footerHeight: compactFooter.visible ? compactFooter.implicitHeight : 0,
    gap: Style.space(14),
    availableHeight: panel.availableCardHeight - panel.verticalContentInset
  })
  readonly property real profileStageHeight: Model.stageHeightForWidth(root.profileBounds,
    root.panelLayout.width - root.panelLayout.sideWidth - root.panelLayout.columnGap,
    root.sizingUnit, { offRow: root.profileOffRow })
  // True while the content-sized panel is between sizes; chips never travel then.
  readonly property bool panelResizing: root.expanded
    && (Math.round(root.appliedPanelHeight) !== Math.round(root.panelLayout.height)
      || Math.round(root.appliedPanelWidth) !== Math.round(root.panelLayout.width))
  readonly property bool canvasDragging: layoutCanvas.dragging || compactCanvas.dragging
  property real appliedPanelWidth: 0
  property real appliedPanelHeight: 0
  property bool panelSizeAnimated: false
  Behavior on appliedPanelWidth {
    enabled: root.panelSizeAnimated
    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
  }
  Behavior on appliedPanelHeight {
    enabled: root.panelSizeAnimated
    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
  }

  // The hidden expanded editor lays out at the compact width, where wrapped
  // hardware facts measure screen-tall. Its heights only settle once the new
  // width lands, so a mode switch keeps jumping until then instead of easing
  // down from the stale height.
  property bool panelSizeSettling: false
  Timer {
    id: panelSettleTimer
    interval: 100
    onTriggered: root.panelSizeSettling = false
  }

  function applyPanelSize(modeChanged) {
    if (modeChanged === true) {
      root.panelSizeSettling = true
      panelSettleTimer.restart()
    }
    var target = root.panelLayout
    var first = root.appliedPanelWidth <= 0
    if (!first && !Model.panelResizeAllowed({
        open: root.opened && root.expanded,
        modeChanged: root.panelSizeSettling,
        dragging: root.canvasDragging,
        pointerInside: panelPointer.hovered,
        barPosition: root.bar ? String(root.bar.position || "top") : "top",
        widthChanged: Math.round(target.width) !== Math.round(root.appliedPanelWidth)
      })) return
    // Mode switches and first layout jump; everything else eases.
    root.panelSizeAnimated = !first && !root.panelSizeSettling && root.opened && root.expanded
    root.appliedPanelWidth = target.width
    // The new width re-measures content and can re-enter; take the height after it.
    root.appliedPanelHeight = root.panelLayout.height
  }

  onPanelLayoutChanged: root.applyPanelSize(false)
  onCanvasDraggingChanged: root.applyPanelSize(false)
  onExpandedChanged: root.applyPanelSize(true)
  // A preview rebuilds the per-monitor bars and this panel with them. Keep the
  // expanded mode in the shell-level service and restore it from there.
  Connections {
    target: root
    function onWorkspaceOnlyChanged() {
      if (root.previewCoordinator && typeof root.previewCoordinator.setPanelWorkspaceOnly === "function")
        root.previewCoordinator.setPanelWorkspaceOnly(root.workspaceOnly)
    }
    function onExpandedChanged() {
      if (root.previewCoordinator && typeof root.previewCoordinator.setPanelExpanded === "function")
        root.previewCoordinator.setPanelExpanded(root.expanded)
    }
  }
  onPreviewCoordinatorChanged: root.restorePanelExpanded()
  function restorePanelExpanded() {
    if (root.previewCoordinator && root.previewCoordinator.panelWorkspaceOnly === true) {
      root.workspaceOnly = true
      root.activePage = "workspaces"
    }
    if (root.previewCoordinator && root.previewCoordinator.panelExpanded === true)
      root.expanded = !root.workspaceSetupRequired
  }
  readonly property var displayNotes: Model.displayNotes(root.backendConnected ? monitorSummaries : [])
  readonly property string hiddenDisplays: root.daemonPreview && root.daemonPreview.profile
    ? Model.hiddenProfileDisplays(root.daemonPreview.profile)
    : (root.editorReady
      ? Model.hiddenProfileDisplays(root.draftProfile)
      : Model.hiddenDisplays(root.backendConnected ? monitorSummaries : []))
  readonly property int monitorCount: {
    return root.backendConnected && root.documentReady
      ? root.monitorSummaries.length : layoutDisplays.length
  }
  readonly property string activeProfile: root.managedChecked
    ? Model.currentProfileName(root.document) : ""
  readonly property string recommendedProfile: root.managedChecked && document && document.recommended_profile
    ? String(document.recommended_profile.name || "")
    : ""
  readonly property var daemonPreview: root.document && root.document.daemon && root.document.daemon.preview
    ? root.document.daemon.preview : null
  readonly property string pendingProfileName: root.daemonPreview
    ? String(root.daemonPreview.profile_name || "") : ""
  // Automatic rotation of built-in panels; null from a daemon without it.
  readonly property var rotation: Model.rotationStatus(root.document)
  readonly property bool selectedRotationAutoSupported: !!root.editorDocument
    && Model.rotationAutoSupported(root.editorDocument.displays, root.selectedOutputKey)
  readonly property bool selectedRotationAuto: !!root.selectedOutput && root.selectedOutput.rotation_auto === true
  property bool rotationLockPending: false
  readonly property string profileOverride: root.document && root.document.daemon
    ? String(root.document.daemon.profile_override || "")
    : ""
  readonly property var exactDisplayProfile: Model.exactDisplayProfile(root.document)
  readonly property string exactDisplayProfileName: root.exactDisplayProfile
    ? String(root.exactDisplayProfile.name || "") : ""
  readonly property int connectedDisplayCount: root.document && root.document.monitors instanceof Array
    ? root.document.monitors.length : 0
  readonly property string displayedProfile: pendingProfileName !== ""
    ? pendingProfileName
    : (profileOverride !== "" ? profileOverride
      : (activeProfile !== "" ? activeProfile : recommendedProfile))
  readonly property bool profileAutomatic: root.profileOverride === ""
  readonly property bool newSetupAvailable: root.profileAutomatic && root.documentReady
    && root.connectedDisplayCount > 0 && !root.exactDisplayProfile
    && !root.daemonPreview && root.previewTransaction === "" && !root.previewPending
  readonly property string profileStatusTitle: {
    if (!root.managedChecked) return Strings.t("status.notManaged", "Not managed by hyprmoncfg")
    if (root.displaysConnecting) return Strings.t("status.displaysConnecting", "Displays connecting…")
    if (!root.documentReady) return root.serviceActionPending ? Strings.t("status.starting", "Starting hyprmoncfg…") : Strings.t("status.loadingProfile", "Loading profile…")
    if (root.pendingProfileName !== "") return root.pendingProfileName
    if (!root.profileAutomatic && root.displayedProfile !== "") return root.displayedProfile
    if (root.profileAutomatic && root.exactDisplayProfileName !== "") return root.exactDisplayProfileName
    if (root.profileAutomatic && root.connectedDisplayCount > 0) return Strings.t("status.newSetup", "New display setup")
    return Strings.t("status.customLayout", "Custom layout")
  }
  readonly property string profileStatusSubtitle: {
    if (!root.managedChecked) return Strings.t("status.turnOnManagement", "Turn on management for automatic profiles")
    if (root.displaysConnecting) return Strings.t("status.waitingDisplays", "Waiting for display information; keeping the current view")
    if (!root.documentReady) return Strings.t("status.readingLayout", "Reading the active display layout")
    var displays = Strings.tn("status.displayCount", root.connectedDisplayCount, "%1 display", "%1 displays")
    if (root.pendingProfileName !== "") return Strings.t("status.awaitingConfirmation", "%1 · Awaiting confirmation", displays)
    if (!root.profileAutomatic) return Strings.t("status.matchingPaused", "Automatic matching is paused")
    if (root.exactDisplayProfileName !== "") return displays
    if (root.connectedDisplayCount > 0) return Strings.t("status.noProfileMatch", "No saved profile matches these displays")
    return Strings.t("status.noDisplays", "No connected displays")
  }
  readonly property bool daemonUnmanaged: !!(root.document && root.document.daemon && root.document.daemon.unmanaged)
  readonly property bool managedChecked: serviceActionPending
    ? serviceTargetManaged
    : (root.documentReady && root.backendConnected
      ? !root.daemonUnmanaged
      : (serviceEnabled || serviceActive || backendConnected))
  readonly property string runningVersion: Model.releaseVersion(root.document ? root.document.version : "")
  readonly property string installedRelease: Model.releaseVersion(root.installedVersion)
  readonly property bool daemonOutdated: root.backendConnected
    && root.documentReady
    && Model.daemonNeedsRestart(root.installedVersion, root.document ? root.document.version : "")
  readonly property bool canSwitchToBinary: root.installedPackage === "hyprmoncfg"
    && !root.installing && !root.serviceActionPending && !root.draftDirty
    && !root.editPending && !root.editorPreviewBlocked && !root.daemonPreview
  // Every actionable row in one list, so their cursor positions cannot drift
  // apart from what is on screen.
  readonly property var actionRows: {
    var rows = []
    if (root.serviceBroken)
      rows.push({
        id: "restart-service",
        icon: "󰑓",
        title: Strings.t("daemon.restartService", "Restart hyprmoncfg"),
        subtitle: Strings.t("daemon.tryAgain", "Try the background service again")
      })
    else if (root.daemonOutdated)
      rows.push({
        id: "restart-service",
        icon: "󰑓",
        title: Strings.t("daemon.restart", "Restart daemon"),
        subtitle: root.runningVersion === "" ? Strings.t("daemon.unknownBuild", "Unknown daemon build; check service")
          : Strings.t("daemon.versionMismatch", "Running %1, installed %2", root.runningVersion, root.installedRelease)
      })
    if (root.canSwitchToBinary)
      rows.push({
        id: "switch-to-binary",
        icon: "󰏗",
        title: Strings.t("daemon.switchPackage", "Switch to prebuilt package"),
        subtitle: Strings.t("daemon.switchPackageHint", "Faster updates, no compilation")
      })
    return rows
  }
  readonly property int layoutRowIndex: 1 + root.actionRows.length
  readonly property bool serviceBroken: serviceStateKnown
    && serviceEnabled
    && !backendConnected
    && !connectionGrace
    && !serviceActionPending
  readonly property string runtimeDir: String(Quickshell.env("XDG_RUNTIME_DIR") || "")
  readonly property string socketPath: root.runtimeDir + "/hyprmoncfgd.sock"
  readonly property string installFailurePath: root.runtimeDir + "/hyprmoncfg-panel-install.failed"
  readonly property string installCompletePath: root.runtimeDir + "/hyprmoncfg-panel-install.complete"
  readonly property var previewCoordinator: {
    var host = root.bar && root.bar.shell ? root.bar.shell : null
    if (!host) return null
    if (typeof host.serviceFor === "function") {
      var own = null
      try { own = host.serviceFor(root.moduleName) } catch (e) { own = null }
      if (own) return own
    }
    var services = host._services || null
    return services && services[root.moduleName] ? services[root.moduleName] : null
  }
  readonly property bool barIconDimmed: root.installationStateKnown
    && root.compatible
    && root.serviceStateKnown
    && !root.managedChecked
    && !root.serviceActionPending
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property real unmanagedOpacity: 0.45
  // NumberField is backed by a QML int. Keep only that technical boundary;
  // workspace planning itself has no product-level maximum.
  readonly property int workspaceValueMaximum: 2147483647
  // Per display's blocks are ten wide, so each display has at most ten.
  readonly property int workspaceSlotsMaximum: 10
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var selectedOutput: Model.outputByKey(root.draftProfile, root.selectedOutputKey)
  readonly property string profileDefaultsLabel: root.sourceProfile !== ""
    ? root.sourceProfile : Strings.t("reset.loadedLayout", "loaded layout")
  readonly property var selectedOutputMetadata: Model.editorMetadata(root.editorDocument.displays, root.selectedOutputKey)
  readonly property bool identifyAvailable: !!root.previewCoordinator
    && typeof root.previewCoordinator.identifyDisplays === "function"
    && root.previewCoordinator.connected && !root.previewCoordinator.opened
    && !root.previewCoordinator.identifyPending && !root.daemonPreview && !root.previewPending

  function identifyDisplays(key) {
    if (!root.identifyAvailable) return
    if (!root.previewCoordinator.identifyDisplays(key))
      root.lastError = root.previewCoordinator.identifyError
    else root.lastError = ""
  }
  readonly property var brightnessTarget: Model.brightnessTarget(root.draftProfile,
    root.selectedOutputKey, root.editorDocument.displays)
  readonly property string brightnessConnector: String(root.brightnessTarget.connector || "")
  readonly property string brightnessDisplayLabel: String(root.brightnessTarget.label || "")
  readonly property var savedProfiles: root.editorDocument && root.editorDocument.profiles instanceof Array
    ? root.editorDocument.profiles : []
  readonly property var selectedSavedProfile: Model.savedProfileByName(root.editorDocument, root.selectedSavedProfileName)
  readonly property var selectedSavedSummary: Model.profileSummaryByName(root.document, root.selectedSavedProfileName)
  readonly property bool selectedSavedProfileCurrent: Model.profileIsCurrent(root.selectedSavedSummary, root.document)
  readonly property var selectedSavedWorkspacePlan: Model.profileWorkspacePlan(root.editorDocument, root.selectedSavedProfileName)
  readonly property var selectedSavedWorkspaceRows: Model.workspacePlanRows(root.selectedSavedWorkspacePlan, root.selectedSavedProfile)
  readonly property var selectedSavedMatchReasons: Model.profileMatchReasonRows(root.selectedSavedSummary)
  readonly property var selectedSavedHiddenRows: Model.profileHiddenDisplayRows(root.selectedSavedProfile)
  readonly property int selectedSavedDetailRowCount: 5
    + root.selectedSavedMatchReasons.length
    + root.selectedSavedHiddenRows.length
    + Math.max(1, root.selectedSavedWorkspaceRows.length)
  readonly property var workspaceRows: Model.workspacePlanRows(root.workspacePlan, root.draftProfile)
  readonly property var manualWorkspaceRows: Model.manualWorkspaceRows(root.draftProfile)
  readonly property int manualWorkspaceTargetCount: Model.manualWorkspaceTargetKeys(root.draftProfile).length
  readonly property string workspaceStrategy: String(((root.draftProfile || {}).workspaces || {}).strategy || "manual")
  readonly property string workspaceStrategyChoice: Model.workspaceStrategyChoice((root.draftProfile || {}).workspaces)
  readonly property bool workspacesOff: root.workspaceStrategyChoice === "off"
  readonly property bool workspaceGroupSizeApplicable: !root.workspacesOff && root.workspaceStrategy === "sequential"
  // Per display gives each display its own block of workspaces. Where Omarchy
  // runs its own per-monitor workspaces, it also picks the blocks and what persists.
  readonly property bool workspacePerDisplay: !root.workspacesOff && root.workspaceStrategy === "per_display"
  readonly property bool workspacePerDisplayDelegated: root.workspacePerDisplay
    && Model.workspacePerDisplayDelegate(root.editorDocument) !== ""
  readonly property var workspaceStrategyOptions: Model.workspaceStrategyOptions(
    (root.editorDocument || {}).workspace_strategies)
  // Off leaves only Strategy editable, so the inert rows are not keyboard stops.
  // Per display edits its count per display in place of the workspace count, and
  // under Omarchy only Strategy and that count remain.
  readonly property int workspacePersistenceKeyboardIndex: root.workspacesOff || root.workspacePerDisplayDelegated ? -1
    : root.workspaceGroupSizeApplicable ? 3 : 2
  readonly property int workspaceListKeyboardStart: root.workspacesOff ? 1
    : root.workspacePerDisplayDelegated ? 2 : root.workspacePersistenceKeyboardIndex + 1
  readonly property string selectedWorkspaceDisplayKey: {
    var index = root.workspaceKeyboardIndex - root.workspaceListKeyboardStart
    if (index < 0 || root.workspacesOff) return ""
    var settings = (root.draftProfile || {}).workspaces || {}
    if (String(settings.strategy || "") === "manual") {
      if (index >= root.manualWorkspaceRows.length) return ""
      return String((root.manualWorkspaceRows[index] || {}).output_key || "")
    }
    var order = settings.monitor_order instanceof Array ? settings.monitor_order : []
    return index < order.length ? String(order[index] || "") : ""
  }
  readonly property var pageOptions: [
    { value: "layout", label: "1  " + Strings.t("tab.layout", "Layout") },
    { value: "workspaces", label: "2  " + Strings.t("tab.workspaces", "Workspaces") },
    { value: "profiles", label: "3  " + Strings.t("tab.profiles", "Profiles") }
  ]
  readonly property var inspectorOptions: [
    { value: "display", label: Strings.t("tab.display", "Display") },
    { value: "color", label: Strings.t("tab.color", "Color") }
  ]
  // Field 21 is Place beside nearest, 22 is Flipped (part of the transform),
  // 23 is Refresh, 24 Lock, 25 Calibrate, 26 and 27 the two Advanced rows.
  // Advanced stays open per tab for the session, not per display.
  property bool displayAdvancedOpen: false
  property bool colorAdvancedOpen: false
  readonly property bool rotationCalibrationAvailable: root.selectedRotationAuto && !!root.rotation
    && root.rotation.available === true && root.rotation.calibration_supported === true
  readonly property var displayKeyboardFields: Model.displayInspectorFields(root.arrangeable,
    root.selectedRotationAuto, root.rotationCalibrationAvailable, root.displayAdvancedOpen)
  readonly property var selectedDisplayModes: Model.displayModes(root.editorDocument.displays,
    root.selectedOutputKey, root.selectedOutput ? Model.outputMode(root.selectedOutput) : "")
  readonly property var selectedRefreshOptions: Model.refreshOptions(root.selectedDisplayModes,
    root.selectedOutput ? Model.modeResolution(Model.outputMode(root.selectedOutput)) : "")
  readonly property var colorKeyboardFields: Model.colorInspectorFields(root.colorAdvancedOpen)
  // In Hyprland's numeric order, as the TUI lists them.
  readonly property var vrrOptions: Model.supportedVRROptions([
    { value: "-1", label: Strings.t("option.vrrGlobal", "Follow global") },
    { value: "0", label: Strings.t("option.vrrOff", "Off") },
    { value: "1", label: Strings.t("option.vrrOn", "On") },
    { value: "2", label: Strings.t("option.vrrFullscreen", "Fullscreen") },
    { value: "3", label: Strings.t("option.vrrGames", "Fullscreen (games)") }
  ], root.editorDocument.vrr_modes)
  readonly property var bitdepthOptions: [
    { value: "8", label: "8-bit" },
    { value: "10", label: "10-bit" }
  ]
  readonly property var colorManagementOptions: [
    { value: "srgb", label: "sRGB (SDR)" },
    { value: "auto", label: Strings.t("option.colorAutomatic", "Automatic") },
    { value: "wide", label: "BT.2020 (SDR)" },
    { value: "hdr", label: "BT.2020 + PQ (HDR)" },
    { value: "hdredid", label: Strings.t("option.colorEdidPq", "EDID primaries + PQ") },
    { value: "dcip3", label: "DCI-P3" },
    { value: "dp3", label: "Display P3" },
    { value: "adobe", label: "Adobe RGB" },
    { value: "edid", label: Strings.t("option.colorEdid", "EDID primaries (SDR)") }
  ]
  readonly property var sdrEotfOptions: [
    { value: "default", label: Strings.t("option.eotfDefault", "Default") },
    { value: "gamma22", label: "Gamma 2.2" },
    { value: "srgb", label: "sRGB" }
  ]
  readonly property var triStateOptions: [
    { value: "-1", label: Strings.t("option.forceOff", "Force off") },
    { value: "0", label: Strings.t("option.autoDetect", "Auto-detect") },
    { value: "1", label: Strings.t("option.forceOn", "Force on") }
  ]

  onBrightnessConnectorChanged: {
    root.brightnessAvailable = false
    root.brightnessLoading = root.brightnessConnector !== ""
    if (root.opened) brightnessSelectionTimer.restart()
  }

  function open() {
    var alreadyOpen = root.opened
    root.controller.show()
    root.cursorActive = false
    root.cursorIndex = 0
    root.checkInstallation()
    if (root.compatible) root.checkServiceState()
    // onOpenedChanged reloads a newly opened panel. Summoning an open panel
    // must preserve its draft and must not queue a second destructive read.
    if (alreadyOpen && root.backendConnected) root.requestEditorState(true)
  }

  function openFromHotkey() {
    root.workspaceLaunchOrigin = null
    root.workspaceOnly = !!(root.previewCoordinator && root.previewCoordinator.transactionId !== ""
      && root.previewCoordinator.panelWorkspaceOnly === true)
    root.open()
  }
  function openWorkspacePage(origin) {
    if (!panel.screen || panel.screen.name !== origin.screen) return
    var barWindow = root.anchorItem ? root.anchorItem.QsWindow.window : null
    root.workspaceLaunchContent = barWindow ? barWindow.contentItem : null
    root.workspaceLaunchOrigin = origin.width !== undefined && root.workspaceLaunchContent ? origin : null
    root.workspaceOnly = true
    root.expanded = !root.workspaceSetupRequired
    root.activePage = "workspaces"
    root.open()
    if (root.previewCoordinator) root.previewCoordinator.workspacePageHandled = true
  }
  function switchWorkspace(id) {
    if (!root.workspaceOnly || root.pickerBlockedReason !== "") return
    var request = Picker.focusRequest(id, Hyprland.usingLua)
    if (!request) return
    Hyprland.dispatch(request)
    root.close()
  }
  function showDisplaySettings() {
    root.workspaceLaunchOrigin = null
    root.workspaceOnly = false
    root.activePage = "layout"
    keyCatcher.forceActiveFocus()
  }
  function checkWorkspacePicker() {
    if (!pickerProbe.running) pickerProbe.running = true
  }
  function activateWorkspacePicker() {
    if (!root.pickerOffer.enabled || root.pickerBlockedReason !== "") return
    var action = root.pickerOffer.action
    if (action === "check") { root.checkWorkspacePicker(); return }
    var command
    if (action === "install") command = ["omarchy", "launch", "floating", "terminal", "with", "presentation",
      "ruby " + Util.shellQuote(root.pickerScript) + " install"]
    else if (action === "use") command = ["ruby", root.pickerScript, "use"]
    else return
    root.close()
    pickerAction.command = command
    // Changing the bar rebuilds its widgets. Let the action finish independently.
    Qt.callLater(function() { pickerAction.startDetached() })
  }
  function close() {
    if (root.previewTransaction !== "" && !root.previewCoordinator) root.revertPreview()
    root.keyboardHelpOpen = false
    root.execEditing = false
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function refreshBrightness() {
    var connector = root.brightnessConnector
    if (!root.opened || connector === "") {
      root.brightnessLoading = false
      root.brightnessAvailable = false
      return
    }
    if (brightnessReadProcess.running || brightnessSetProcess.running) {
      root.brightnessReadQueued = true
      return
    }

    root.brightnessReadQueued = false
    root.brightnessReadConnector = connector
    if (!root.brightnessAvailable) root.brightnessLoading = true
    brightnessReadProcess.command = ["omarchy-brightness-display", "--monitor", connector]
    brightnessReadProcess.running = true
  }

  function previewBrightness(value) {
    if (root.brightnessConnector === "" || !root.brightnessAvailable) return
    root.brightnessPercent = Model.clampBrightness(value)
    brightnessSetDebounce.restart()
  }

  function startBrightnessSet(connector, percent) {
    if (connector === "") return
    root.brightnessSetConnector = connector
    brightnessSetProcess.command = [
      "omarchy-brightness-display", "--no-osd", "--monitor", connector, percent + "%"
    ]
    brightnessSetProcess.running = true
  }

  function setBrightness(value) {
    var connector = root.brightnessConnector
    if (connector === "" || !root.brightnessAvailable) return
    var percent = Model.clampBrightness(value)
    root.brightnessPercent = percent
    root.pendingBrightnessPercent = percent
    root.pendingBrightnessConnector = connector

    if (brightnessSetProcess.running) {
      root.brightnessSetQueued = true
      return
    }

    root.brightnessSetQueued = false
    root.startBrightnessSet(connector, percent)
  }

  function checkPackage() {
    if (!packageProcess.running) packageProcess.running = true
  }

  function checkInstallation() {
    if (whichProcess.running) return
    if (!root.installationStateKnown) root.checkingInstallation = true
    whichProcess.command = [
      "sh",
      "-c",
      "if test \"$3\" = \"1\"; then if test -f \"$1\"; then cat \"$1\"; exit 2; elif ! test -f \"$2\"; then exit 3; fi; fi; if command -v hyprmoncfg >/dev/null 2>&1; then hyprmoncfg version; else exit 1; fi",
      "sh",
      root.installFailurePath,
      root.installCompletePath,
      root.installing ? "1" : "0"
    ]
    whichProcess.running = true
  }

  function checkServiceState() {
    if (!root.compatible || serviceProcess.running || enabledProcess.running || activeProcess.running) return
    enabledProcess.command = ["systemctl", "--user", "is-enabled", "--quiet", "hyprmoncfgd.service"]
    enabledProcess.running = true
  }

  function switchToBinary() {
    if (!root.canSwitchToBinary) return
    root.install(true)
  }

  function install(switchToBinary) {
    if (root.installing) return
    if (root.runtimeDir === "") {
      root.lastError = Strings.t("error.runtimeDir", "Could not find the user runtime directory.")
      return
    }
    root.installingBinary = switchToBinary === true
    root.installing = true
    root.lastError = ""
    installPreparationProcess.command = ["rm", "-f", root.installFailurePath, root.installCompletePath]
    installPreparationProcess.running = true
  }

  function setManaged(enabled) {
    if (!root.compatible || serviceProcess.running || root.serviceActionPending) return
    root.lastError = ""
    root.serviceActionPending = true
    root.serviceTargetManaged = enabled === true
    root.serviceAction = enabled === true ? "enable" : "disable"
    serviceProcess.command = enabled === true
      ? ["sh", "-c", "systemctl --user enable --now hyprmoncfgd.service && hyprmoncfg manage"]
      : ["hyprmoncfg", "unmanage"]
    serviceProcess.running = true
  }

  function restartService() {
    if (!root.compatible || serviceProcess.running || root.serviceActionPending) return
    root.lastError = ""
    root.serviceActionPending = true
    root.serviceTargetManaged = true
    root.serviceAction = "restart"
    serviceProcess.command = ["systemctl", "--user", "restart", "hyprmoncfgd.service"]
    serviceProcess.running = true
  }

  function launchTui() {
    tuiProcess.command = ["gtk-launch", "hyprmoncfg-omarchy"]
    root.close()
    Qt.callLater(function() { tuiProcess.startDetached() })
  }

  function connectBackend() {
    if (!root.compatible || backendSocket.connected || root.socketPath === "/hyprmoncfgd.sock") return
    if (!root.serviceEnabled && !root.serviceActive && !(root.serviceActionPending && root.serviceTargetManaged)) return
    backendSocket.connected = true
  }

  function send(method, params, context) {
    if (!backendSocket.connected) {
      root.previewPending = false
      root.editPending = false
      root.editorLoading = false

      root.lastError = Strings.t("error.reconnecting", "hyprmoncfg is reconnecting. Try again in a moment.")
      return ""
    }
    root.requestSequence++
    var id = String(root.requestSequence)
    var request = {
      type: "request",
      protocol_version: 1,
      id: id,
      method: method
    }
    if (params !== undefined && params !== null) request.params = params
    var methods = Object.assign({}, root.pendingMethods)
    methods[id] = method
    root.pendingMethods = methods
    if (method === "status" || method === "subscribe")
      context = Object.assign({}, context || {}, { statusRevision: root.statusRevision })
    if (context !== undefined && context !== null) root.pendingContexts[id] = context
    backendSocket.write(JSON.stringify(request) + "\n")
    backendSocket.flush()
    return id
  }

  function subscribe() { root.send("subscribe", {}) }

  function retryConnectingDisplays() {
    if (root.readPending || root.previewPending) return
    if (root.statusRetry) root.send("status", {})
    else if (root.editorResetQueued) root.requestEditorState()
    else if (root.editorRetry && !root.editorRefreshBlocked) root.requestEditorState(true)
  }

  function queueEditorRefresh(automatic) {
    root.editorRefreshQueued = true
    if (automatic !== true) root.editorResetQueued = true
  }

  function requestEditorState(automatic) {
    if (!root.backendConnected) return
    var automaticRefresh = automatic === true && !root.editorResetQueued
    if (root.editorPreviewBlocked) {
      root.queueEditorRefresh(automaticRefresh)
      return
    }
    if (automaticRefresh && root.editorRefreshBlocked) return
    if (root.editorLoading || root.readPending || root.statusRetry) {
      root.queueEditorRefresh(automaticRefresh)
      return
    }
    root.editorRefreshQueued = false
    root.editorResetQueued = false
    root.editorLoading = true
    root.send("editor_state", {}, {
      automaticEditorRefresh: automaticRefresh,
      interactionRevision: root.editorInteractionRevision,
      previewRevision: root.editorPreviewRevision,
      topologyRevision: root.monitorTopologyRevision
    })
  }

  function updateEditor(value, preserveSelection) {
    if (!Model.validEditorDocument(value)) {
      root.editorLoading = false
      root.lastError = Strings.t("error.invalidEditor", "hyprmoncfg returned an invalid editor state.")
      return
    }
    root.editorDocument = value
    root.draftProfile = Model.clone(value.profile)
    root.workspacePlan = value.workspace_plan instanceof Array ? value.workspace_plan : []
    var workspaceSettings = (root.draftProfile || {}).workspaces || {}
    root.manualWorkspaceRulesInitialized = String(workspaceSettings.strategy || "") === "manual"
      && workspaceSettings.rules instanceof Array && workspaceSettings.rules.length > 0
    root.sourceProfile = String(value.source_profile || "")
    root.suggestedProfile = String(value.suggested_profile || "")
    var savedDefaults = root.sourceProfile !== ""
      ? Model.savedProfileByName(value, root.sourceProfile) : null
    root.profileDefaults = Model.clone(savedDefaults || value.profile)
    if (!preserveSelection || !Model.outputByKey(root.draftProfile, root.selectedOutputKey))
      root.selectedOutputKey = Model.initialOutputKey(root.draftProfile, value.displays)
    if (!preserveSelection || !Model.savedProfileByName(value, root.profileChoice))
      root.profileChoice = root.activeProfile !== "" ? root.activeProfile : root.suggestedProfile
    if (root.renamedProfileName !== "" && Model.savedProfileByName(value, root.renamedProfileName)) {
      root.selectedSavedProfileName = root.renamedProfileName
      root.renamedProfileName = ""
    } else if (!preserveSelection || !Model.savedProfileByName(value, root.selectedSavedProfileName))
      root.selectedSavedProfileName = root.profileChoice !== ""
        ? root.profileChoice
        : (value.profiles instanceof Array && value.profiles.length > 0 ? String(value.profiles[0].name || "") : "")
    root.saveName = root.sourceProfile
    root.editorReady = true
    root.editorLoading = false
    root.editPending = false
    root.draftDirty = false
    root.creatingProfile = false

    root.editorRetry = false
    Qt.callLater(function() {
      root.normalizeWorkspaceCursor()
      if (root.activePage === "workspaces") root.ensureManualWorkspaceRules()
    })
  }

  function editDraft(edit) {
    if (!root.managedChecked || !root.editorReady || root.editPending || root.previewTransaction !== "") return
    root.lastError = ""
    root.editPending = true
    root.send("edit_profile", { profile: root.draftProfile, edit: edit })
  }

  // edit_profile takes one output at a time, so a change spanning displays is
  // a chain: each reply carries the draft the next edit starts from. editPending
  // holds for the whole chain, and any end to it drops what was left.
  property var outputEditQueue: []
  property bool applyAfterOutputEdits: false
  // A saved profile in use takes the change with it, so a display switched off
  // from the canvas menu stays off after hotplug and wake.
  property bool saveAfterOutputEdits: false
  onEditPendingChanged: if (!root.editPending) {
    root.outputEditQueue = []
    root.applyAfterOutputEdits = false
    root.saveAfterOutputEdits = false
  }

  function editOutputs(edits, applyAfter, saveAfter) {
    if (edits.length === 0 || !root.managedChecked || !root.editorReady || root.editPending
        || root.previewTransaction !== "") return
    root.outputEditQueue = edits.slice(1)
    root.applyAfterOutputEdits = applyAfter === true
    root.saveAfterOutputEdits = saveAfter === true
    root.editDraft(edits[0])
  }

  function finishOutputEdit() {
    var queued = root.outputEditQueue
    var applyAfter = root.applyAfterOutputEdits
    var saveAfter = root.saveAfterOutputEdits
    root.editPending = false
    if (queued.length > 0) root.editOutputs(queued, applyAfter, saveAfter)
    else if (applyAfter) {
      if (saveAfter && root.draftName() !== "") root.previewDraft()
      else root.applyDraft()
    }
  }

  // Where the externals sat before Mirror, for Extend after a Keep has reloaded
  // the draft from Hyprland. Session state, never saved.
  property var mirrorArrangement: ({})

  // A clean draft goes straight to the preview guard's Keep/Revert; a dirty one
  // only gains the change, so unrelated edits are never applied with it.
  function setDisplayMode(mode) {
    if (!root.displayMode.available || mode === root.displayMode.mode || !root.displayModeEnabled) return
    var displays = root.editorDocument.displays
    var edits = Model.displayModeEdits(root.draftProfile, displays, mode, root.mirrorArrangement)
    if (edits.length === 0) return
    root.mirrorArrangement = mode === "mirror"
      ? Model.mirrorArrangement(root.draftProfile, displays, root.mirrorArrangement) : ({})
    root.editOutputs(edits, !root.draftDirty)
  }

  function toggleDisplayMode() {
    root.setDisplayMode(root.displayMode.mode === "mirror" ? "extend" : "mirror")
  }

  function openRotateMenu(key, item, x, y) {
    rotateMenu.targetKey = key
    rotateMenu.openAt(item, x, y)
  }

  function rotateOutput(key, value) {
    var output = Model.outputByKey(root.draftProfile, key)
    if (!output || value === Model.rotationFieldValue(output)) return
    root.editOutput(Model.rotationEdit(output, value), key)
  }

  function editOutput(fields, key) {
    var edit = fields || {}
    edit.output_key = String(key || root.selectedOutputKey)
    var output = Model.outputByKey(root.draftProfile, edit.output_key)
    if (edit.enabled === false && output && output.enabled !== false
        && Model.enabledOutputCount(root.draftProfile) <= 1) {
      root.lastError = Strings.t("error.keepOneEnabled", "At least one display must stay enabled.")
      return
    }
    root.editDraft(edit)
  }

  // The canvas menu's on/off action, unlike the inspector's Enabled toggle,
  // applies at once (Keep/Revert) and writes the profile in use, so a display
  // stays off across hotplug and wake. A draft with other edits only gains the
  // change, so unrelated edits are never applied with it.
  function setOutputEnabled(key, enabled) {
    if (!root.managedChecked || !root.editorReady || root.editPending
        || root.previewTransaction !== "" || root.previewPending || root.daemonPreview) return
    var output = Model.outputByKey(root.draftProfile, key)
    if (!output) return
    if (output.enabled === enabled) return
    if (enabled === false && Model.enabledOutputCount(root.draftProfile) <= 1) {
      root.lastError = Strings.t("error.keepOneEnabled", "At least one display must stay enabled.")
      return
    }
    root.lastError = ""
    root.editOutputs([{ output_key: String(key), enabled: enabled === true }], !root.draftDirty,
      !root.draftDirty && root.draftName() !== "")
  }

  // ---- Scale descriptions from the daemon's scale_info (sharpness is Go's).
  // Replies are cached by mode and scale, so any draft, however it was made,
  // reads the right verdict. A daemon without the method answers "unknown IPC
  // method"; the Scale row then shows no pills, no Blurry marker and no Custom….
  property var scaleInfos: ({})
  property var scaleInfoPending: ({})
  property bool scaleInfoSupported: true
  readonly property string selectedScaleKey: root.selectedOutput
    ? Model.scaleInfoKey(root.selectedOutput.width, root.selectedOutput.height, root.selectedOutput.scale) : ""
  readonly property var selectedScaleInfo: {
    var info = root.selectedScaleKey !== "" ? root.scaleInfos[root.selectedScaleKey] : undefined
    return info && !info.error ? info : null
  }
  onSelectedScaleKeyChanged: Qt.callLater(root.requestSelectedScaleInfo)
  onBackendConnectedChanged: if (root.backendConnected) Qt.callLater(root.requestSelectedScaleInfo)

  function requestSelectedScaleInfo() {
    var output = root.selectedOutput
    if (output) root.requestScaleInfo(output.width, output.height, output.scale)
  }

  function requestScaleInfo(width, height, scale) {
    var w = Number(width || 0), h = Number(height || 0), value = Number(scale)
    if (!root.scaleInfoSupported || !backendSocket.connected || w <= 0 || h <= 0 || !isFinite(value)) return
    var key = Model.scaleInfoKey(w, h, value)
    if (root.scaleInfos[key] !== undefined || root.scaleInfoPending[key]) return
    var pending = Object.assign({}, root.scaleInfoPending)
    pending[key] = true
    root.scaleInfoPending = pending
    root.send("scale_info", { width: w, height: h, scale: value }, { scaleKey: key })
  }

  function receiveScaleInfo(key, envelope) {
    var pending = Object.assign({}, root.scaleInfoPending)
    delete pending[key]
    root.scaleInfoPending = pending
    var infos = Object.assign({}, root.scaleInfos)
    if (envelope.error) {
      var message = String(envelope.error.message || "")
      if (/unknown IPC method/.test(message)) {
        root.scaleInfoSupported = false
        return
      }
      infos[key] = { error: message }
    } else {
      infos[key] = envelope.result || {}
    }
    root.scaleInfos = infos
  }

  function outputFieldChanged(field) {
    return Model.outputFieldChanged(root.draftProfile, root.profileDefaults,
      root.selectedOutputKey, field)
  }

  function outputFieldResetTooltip(key, english) {
    return Strings.t(key, english, root.profileDefaultsLabel)
  }

  function resetOutputField(field) {
    var edit = Model.outputFieldResetEdit(root.profileDefaults, root.selectedOutputKey, field)
    if (edit) root.editOutput(edit)
  }

  function editWorkspaces(fields) {
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    var changes = fields || {}
    for (var key in changes) settings[key] = changes[key]
    root.editDraft({ workspaces: settings })
  }

  function changeWorkspaceStrategy(value) {
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    var current = String(settings.strategy || "manual")
    var next = String(value || "manual")
    var changes = Model.workspaceStrategyChanges(settings, next)
    if (next === "off") {
      root.editWorkspaces(changes)
      return
    }
    if (next === "manual" && current !== "manual" && !root.manualWorkspaceRulesInitialized) {
      changes.rules = Model.manualWorkspaceRulesFromPlan(root.workspacePlan, root.draftProfile)
      root.manualWorkspaceRulesInitialized = changes.rules.length > 0
    }
    root.editWorkspaces(changes)
  }

  function setWorkspaceCount(value) {
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    var maximum = Math.floor(root.bounded(Number(value || 1), 1, root.workspaceValueMaximum))
    if (String(settings.strategy || "") === "manual") {
      root.editWorkspaces({
        max_workspaces: maximum,
        rules: Model.resizeManualWorkspaceRules(settings.rules, root.draftProfile, maximum)
      })
      root.manualWorkspaceRulesInitialized = true
      return
    }
    root.editWorkspaces({ max_workspaces: maximum })
  }

  function setWorkspaceSlots(value) {
    root.editWorkspaces({ slots_per_display: Math.floor(root.bounded(Number(value || 1), 1, root.workspaceSlotsMaximum)) })
  }

  function moveManualWorkspace(row, delta) {
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    root.workspaceKeyboardIndex = root.workspaceListKeyboardStart + Number(row || 0)
    root.editWorkspaces({
      rules: Model.cycleManualWorkspaceRule(settings.rules, root.draftProfile, row, delta)
    })
    root.manualWorkspaceRulesInitialized = true
  }

  function ensureManualWorkspaceRules() {
    if (!root.managedChecked || !root.editorReady || root.editPending
        || root.previewTransaction !== "") return
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    // Opening an Off plan must not edit the draft it is only displaying.
    if (!settings.enabled || String(settings.strategy || "") !== "manual"
        || (settings.rules instanceof Array && settings.rules.length > 0)) return
    var rules = Model.manualWorkspaceRulesFromPlan(root.workspacePlan, root.draftProfile)
    if (rules.length === 0) return
    root.manualWorkspaceRulesInitialized = true
    root.editWorkspaces({ rules: rules })
  }

  function moveWorkspaceMonitor(key, delta) {
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    var order = settings.monitor_order instanceof Array ? settings.monitor_order.slice() : []
    var index = order.indexOf(String(key || ""))
    var target = index + Number(delta || 0)
    if (index < 0 || target < 0 || target >= order.length) return
    var moved = order[index]
    order[index] = order[target]
    order[target] = moved
    root.editWorkspaces({ monitor_order: order })
  }

  function selectOutput(delta) {
    var next = Model.adjacentOutputKey(root.draftProfile, root.selectedOutputKey, delta)
    if (next !== "") root.selectedOutputKey = next
  }

  function nudgeSelectedOutput(dx, dy) {
    var output = root.selectedOutput
    if (!output || !root.arrangeable || !root.managedChecked || root.editPending || root.previewTransaction !== "") return
    if (String(output.mirror_of || "") !== "") {
      root.lastError = Strings.t("error.mirrorsAnother", "%1 mirrors another display and follows it.", String(output.name || Strings.t("error.thisDisplay", "This display")))
      return
    }
    root.editOutput({
      x: Number(output.x || 0) + Number(dx || 0),
      y: Number(output.y || 0) + Number(dy || 0)
    })
  }

  function snapSelectedOutput(direction) {
    if (!root.arrangeable || !root.managedChecked || root.editPending || root.previewTransaction !== "") return
    var position = Model.snapOutputPosition(root.draftProfile, root.selectedOutputKey, direction)
    if (!position) {
      root.lastError = Strings.t("error.noSnapTarget", "No other enabled display is available for snapping.")
      return
    }
    root.editOutput({ x: position.x, y: position.y })
  }

  function cycleLayoutKeyboardPane(direction) {
    var panes = ["canvas", "display", "color"]
    var current = panes.indexOf(root.keyboardLayoutPane)
    root.keyboardLayoutPane = panes[Model.wrapIndex(current + direction, panes.length)]
    if (root.keyboardLayoutPane !== "canvas") {
      root.inspectorPage = root.keyboardLayoutPane
      var fields = root.keyboardLayoutPane === "display"
        ? root.displayKeyboardFields : root.colorKeyboardFields
      if (fields.indexOf(root.keyboardInspectorField) < 0)
        root.keyboardInspectorField = fields[0]
    }
  }

  function moveInspectorCursor(delta) {
    var fields = root.inspectorPage === "display"
      ? root.displayKeyboardFields : root.colorKeyboardFields
    var current = fields.indexOf(root.keyboardInspectorField)
    root.keyboardInspectorField = fields[Model.wrapIndex(current + delta, fields.length)]
  }

  function inspectorHasCursor(field) {
    return root.expanded && root.activePage === "layout"
      && root.keyboardLayoutPane !== "canvas"
      && root.keyboardInspectorField === field
  }

  function bounded(value, minimum, maximum) {
    return Math.max(minimum, Math.min(maximum, value))
  }

  // Arrows stop at the ends of a closed set, as Omarchy's ButtonGroup does.
  // Only Color depth's two chips wrap, on Enter; selectors open their list.
  function pillStep(options, value, delta, wrap) {
    return wrap ? Model.cycleOptionValue(options, value, delta) : Model.stepOptionValue(options, value, delta)
  }

  function adjustInspectorField(delta, wrap) {
    var output = root.selectedOutput
    if (!output || !root.managedChecked || root.editPending || root.previewTransaction !== "") return
    var field = root.keyboardInspectorField
    var edit = ({})
    if (field === 0) edit.enabled = output.enabled === false
    else if (field === 1) edit.mode = Model.stepResolutionMode(root.selectedDisplayModes,
      Model.outputMode(output), delta)
    else if (field === 23) edit.mode = root.pillStep(root.selectedRefreshOptions,
      Model.outputMode(output), delta, wrap)
    else if (field === 2) edit.scale = Number(Model.stepScaleOption(
      Model.scaleOptions(root.editorDocument.displays, root.selectedOutputKey, output.scale, root.selectedScaleInfo),
      Model.formatScale(output.scale), delta))
    else if (field === 3) edit.bitdepth = Number(root.pillStep(root.bitdepthOptions,
      String(output.bitdepth || 8), delta, wrap))
    else if (field === 4) edit.cm = Model.cycleOptionValue(root.colorManagementOptions,
      String(output.cm || "srgb"), delta)
    else if (field === 5) edit.vrr = Number(root.pillStep(root.vrrOptions,
      String(output.vrr || 0), delta, wrap))
    else if (field === 6) {
      if (!Model.transformKnown(Number(output.transform || 0))) return
      var rotationOptions = Model.rotationFieldOptions(root.selectedRotationAutoSupported)
      edit = Model.rotationEdit(output, root.pillStep(rotationOptions, Model.rotationFieldValue(output), delta, wrap))
    }
    else if (field === 7) edit.x = Number(output.x || 0) + delta * 10
    else if (field === 8) edit.y = Number(output.y || 0) + delta * 10
    else if (field === 9) edit.mirror_of = Model.cycleOptionValue(
      Model.mirrorOptions(root.draftProfile, root.selectedOutputKey), String(output.mirror_of || ""), delta)
    else if (field === 10) edit.sdr_brightness = root.bounded(Number(output.sdr_brightness || 1) + delta * 0.05, 0, 3)
    else if (field === 11) edit.sdr_saturation = root.bounded(Number(output.sdr_saturation || 1) + delta * 0.05, 0, 3)
    else if (field === 12) edit.sdr_min_luminance = root.bounded(Number(output.sdr_min_luminance || 0) + delta * 0.005, 0, 1)
    else if (field === 13) edit.sdr_max_luminance = root.bounded(Number(output.sdr_max_luminance || 0) + delta * 10, 0, 1000)
    else if (field === 14) edit.sdr_eotf = root.pillStep(root.sdrEotfOptions,
      String(output.sdr_eotf || "default"), delta, wrap)
    else if (field === 15) edit.min_luminance = root.bounded(Number(output.min_luminance || 0) + delta * 0.001, 0, 1000)
    else if (field === 16) edit.max_luminance = root.bounded(Number(output.max_luminance || 0) + delta * 10, 0, 2000)
    else if (field === 17) edit.max_avg_luminance = root.bounded(Number(output.max_avg_luminance || 0) + delta * 10, 0, 2000)
    else if (field === 18) edit.supports_wide_color = Number(root.pillStep(root.triStateOptions,
      String(output.supports_wide_color || 0), delta, wrap))
    else if (field === 19) edit.supports_hdr = Number(root.pillStep(root.triStateOptions,
      String(output.supports_hdr || 0), delta, wrap))
    else if (field === 24) {
      if (root.rotation) root.setRotationLock(root.rotation.locked !== true)
      return
    } else if (field === 22) {
      if (!Model.transformKnown(output.transform || 0)) return
      edit.transform = Model.transformWith(Number(output.transform || 0), null,
        !Model.transformFlipped(output.transform || 0))
    }
    else return
    root.editOutput(edit)
  }

  function toggleAdvanced() {
    if (root.inspectorPage === "display") root.displayAdvancedOpen = !root.displayAdvancedOpen
    else root.colorAdvancedOpen = !root.colorAdvancedOpen
    // Closing with the cursor inside leaves it on the row.
    var fields = root.inspectorPage === "display" ? root.displayKeyboardFields : root.colorKeyboardFields
    if (fields.indexOf(root.keyboardInspectorField) < 0)
      root.keyboardInspectorField = root.inspectorPage === "display" ? 26 : 27
  }

  function activateInspectorField() {
    if (!root.selectedOutput || !root.managedChecked || root.editPending || root.editorPreviewBlocked) return
    var field = root.keyboardInspectorField
    if (field === 26 || field === 27) root.toggleAdvanced()
    else if (field === 0 || field === 3 || field === 22 || field === 24) root.adjustInspectorField(1, true)
    else if (field === 25) root.calibrateRotation()
    else if (field === 1) modeDropdown.open()
    else if (field === 2) scaleField.dropdown.open()
    else if (field === 23) refreshField.open()
    else if (field === 5) vrrField.open()
    else if (field === 6) rotationField.open()
    else if (field === 21) placementField.open()
    else if (field === 14) sdrCurveField.open()
    else if (field === 18) forceWideField.open()
    else if (field === 19) forceHdrField.open()
    else if (field === 4) colorManagementDropdown.open()
    else if (field === 7) positionXField.input.forceActiveFocus()
    else if (field === 8) positionYField.input.forceActiveFocus()
    else if (field === 9) mirrorDropdown.open()
    else if (field === 10) sdrBrightnessField.input.forceActiveFocus()
    else if (field === 11) sdrSaturationField.input.forceActiveFocus()
    else if (field === 12) sdrMinLuminanceField.input.forceActiveFocus()
    else if (field === 13) sdrMaxLuminanceField.input.forceActiveFocus()
    else if (field === 15) minLuminanceField.input.forceActiveFocus()
    else if (field === 16) maxLuminanceField.input.forceActiveFocus()
    else if (field === 17) maxAvgLuminanceField.input.forceActiveFocus()
    else if (field === 20) iccProfileInput.forceActiveFocus()
  }

  function selectSavedProfile(delta) {
    var profiles = root.editorDocument && root.editorDocument.profiles instanceof Array
      ? root.editorDocument.profiles : []
    var selected = Model.adjacentProfileName(profiles, root.selectedSavedProfileName, delta)
    if (selected !== "") root.selectedSavedProfileName = selected
  }

  function loadSelectedSavedProfile() {
    if (root.editPending || !root.selectedSavedProfile) return
    root.draftProfile = Model.clone(root.selectedSavedProfile)
    root.profileDefaults = Model.clone(root.selectedSavedProfile)
    root.workspacePlan = Model.clone(root.selectedSavedWorkspacePlan) || []
    var workspaceSettings = (root.draftProfile || {}).workspaces || {}
    root.manualWorkspaceRulesInitialized = String(workspaceSettings.strategy || "") === "manual"
      && workspaceSettings.rules instanceof Array && workspaceSettings.rules.length > 0
    root.mirrorArrangement = ({})
    root.sourceProfile = root.selectedSavedProfileName
    root.saveName = root.selectedSavedProfileName
    root.selectedOutputKey = Model.initialOutputKey(root.draftProfile, root.editorDocument.displays)
    root.draftDirty = true
    root.creatingProfile = false
    root.activePage = "layout"
    root.keyboardLayoutPane = "canvas"
    root.lastError = ""
  }

  function deleteSelectedSavedProfile() {
    var name = String(root.selectedSavedProfileName || "")
    if (name === "" || root.previewTransaction !== "" || root.previewPending) return
    if (root.draftDirty || root.editPending) {
      root.lastError = Strings.t("error.editsBeforeDelete", "Save or discard your edits before deleting a profile.")
      return
    }
    root.deleteProfileName = name
    deleteConfirmation.open()
  }

  function confirmProfileDelete() {
    var name = root.deleteProfileName
    root.deleteProfileName = ""
    if (name === "" || root.previewTransaction !== "" || root.previewPending) return
    root.lastError = ""
    root.send("delete", { name: name }, { name: name })
  }

  function beginRename() {
    var name = root.selectedSavedProfileName
    if (name === "" || !root.renameSupported) return
    if (root.draftDirty || root.editPending) {
      root.lastError = Strings.t("error.editsBeforeRename", "Save or discard your edits before renaming a profile.")
      return
    }
    root.renameProfileName = name
    root.renameDraft = name
    renameDialog.open()
  }

  function confirmRename() {
    var name = root.renameProfileName, next = String(root.renameDraft || "").trim()
    root.renameProfileName = ""
    if (name === "" || next === "" || next === name || root.previewTransaction !== "" || root.previewPending) return
    root.lastError = ""
    root.send("rename_profile", { name: name, new_name: next }, { name: next })
  }

  function beginExecEdit() {
    if (!root.selectedSavedProfile) return
    if (root.draftDirty || root.editPending) {
      root.lastError = Strings.t("error.editsBeforeCommand", "Save or discard your edits before editing a profile command.")
      return
    }
    root.execDraft = String(root.selectedSavedProfile.exec || "")
    root.execEditing = true
    Qt.callLater(function() { profileExecInput.forceActiveFocus() })
  }

  function commitExecEdit() {
    if (!root.selectedSavedProfile) {
      root.execEditing = false
      return
    }
    var profile = Model.clone(root.selectedSavedProfile)
    profile.exec = String(root.execDraft || "").trim()
    root.execEditing = false
    root.send("save", { profile: profile }, { kind: "exec", name: profile.name })
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function workspacePlanKeyboardCount() {
    var settings = ((root.draftProfile || {}).workspaces || {})
    if (root.workspacesOff || root.workspacePerDisplayDelegated) return root.workspaceListKeyboardStart
    if (root.workspaceStrategy === "manual")
      return root.workspaceListKeyboardStart + root.manualWorkspaceRows.length
    var order = settings.monitor_order || []
    return root.workspaceListKeyboardStart + order.length
  }
  function workspaceKeyboardCount() {
    return root.workspacePlanKeyboardCount() + (root.pickerOfferVisible ? 1 : 0)
  }

  function normalizeWorkspaceCursor() {
    root.workspaceKeyboardIndex = Model.wrapIndex(
      root.workspaceKeyboardIndex, root.workspaceKeyboardCount())
    if (manualAssignmentList.visible
        && root.workspaceKeyboardIndex >= root.workspaceListKeyboardStart
        && root.workspaceKeyboardIndex < root.workspacePlanKeyboardCount())
      manualAssignmentList.positionViewAtIndex(
        root.workspaceKeyboardIndex - root.workspaceListKeyboardStart, ListView.Contain)
  }

  function moveWorkspaceCursor(delta) {
    root.workspaceKeyboardIndex = Model.wrapIndex(
      root.workspaceKeyboardIndex + delta, root.workspaceKeyboardCount())
    if (manualAssignmentList.visible
        && root.workspaceKeyboardIndex >= root.workspaceListKeyboardStart
        && root.workspaceKeyboardIndex < root.workspacePlanKeyboardCount())
      manualAssignmentList.positionViewAtIndex(
        root.workspaceKeyboardIndex - root.workspaceListKeyboardStart, ListView.Contain)
  }

  function adjustWorkspaceKeyboard(delta) {
    if (root.pickerOfferVisible && root.workspaceKeyboardIndex === root.workspacePlanKeyboardCount()) return
    if (!root.managedChecked || root.editPending || root.previewTransaction !== "") return
    var settings = Model.clone((root.draftProfile || {}).workspaces || {}) || {}
    var index = root.workspaceKeyboardIndex
    if (index === 0) root.changeWorkspaceStrategy(
      Model.cycleOptionValue(root.workspaceStrategyOptions,
        Model.workspaceStrategyChoice(settings), delta))
    else if (index === 1 && root.workspacePerDisplay)
      root.setWorkspaceSlots(Model.workspaceSlotsPerDisplay(settings) + delta)
    else if (root.workspacesOff || root.workspacePerDisplayDelegated) return
    else if (index === root.workspacePersistenceKeyboardIndex) {
      if (root.editorDocument.workspace_persistence_supported === true && root.workspaceStrategy !== "manual")
        root.editWorkspaces({ persist_all: !settings.persist_all })
    }
    else if (index === 1) root.setWorkspaceCount(
      (String(settings.strategy || "") === "manual"
        ? Model.manualWorkspaceCount(settings)
        : Number(settings.max_workspaces || 9)) + delta)
    else if (index === 2 && root.workspaceGroupSizeApplicable) {
      root.editWorkspaces({
        group_size: Math.floor(root.bounded(Number(settings.group_size || 3) + delta,
          1, root.workspaceValueMaximum))
      })
    }
    else {
      if (String(settings.strategy || "") === "manual") {
        root.moveManualWorkspace(index - root.workspaceListKeyboardStart, delta)
        return
      }
      var order = settings.monitor_order instanceof Array ? settings.monitor_order : []
      var orderIndex = index - root.workspaceListKeyboardStart
      var target = orderIndex + delta
      if (orderIndex < 0 || orderIndex >= order.length || target < 0 || target >= order.length) return
      root.moveWorkspaceMonitor(String(order[orderIndex] || ""), delta)
      root.workspaceKeyboardIndex = root.workspaceListKeyboardStart + target
    }
  }

  function draftName() {
    return root.sourceProfile !== "" ? root.sourceProfile : String(root.saveName || "").trim()
  }

  function previewCoordinatorReady(method) {
    return !!root.previewCoordinator
      && root.previewCoordinator.connected === true
      && typeof root.previewCoordinator[method] === "function"
  }

  function previewDraft() {
    if (!root.managedChecked) return
    var name = root.draftName()
    if (name === "") {
      // The button stays clickable without a name, so say why nothing
      // happened and put the cursor where the name goes.
      root.lastError = Strings.t("error.nameBeforePreview", "Give this layout a profile name before previewing it.")
      Qt.callLater(function() { profileNameInput.forceActiveFocus() })
      return
    }
    root.lastError = ""
    root.previewPending = true
    if (root.previewCoordinatorReady("startDraftPreview")) {
      if (!root.previewCoordinator.startDraftPreview(
          Model.namedProfile(root.draftProfile, name), 30)) {
        root.previewPending = false
        root.lastError = String(root.previewCoordinator.errorMessage
          || Strings.t("error.openConfirmation", "Could not open the display confirmation."))
      }
      return
    }
    root.send("preview", {
      profile: Model.namedProfile(root.draftProfile, name),
      timeout_seconds: 30,
      save_on_commit: true
    }, { kind: "draft" })
  }

  function applyDraft() {
    if (!root.managedChecked || root.previewTransaction !== "" || root.previewPending) return
    var name = root.draftName() || "draft"
    var profile = Model.namedProfile(root.draftProfile, name)
    root.lastError = ""
    root.previewPending = true
    if (root.previewCoordinatorReady("startDraftApply")) {
      if (!root.previewCoordinator.startDraftApply(profile, 30)) {
        root.previewPending = false
        root.lastError = String(root.previewCoordinator.errorMessage
          || Strings.t("error.openConfirmation", "Could not open the display confirmation."))
      }
      return
    }
    root.send("preview", {
      profile: profile,
      timeout_seconds: 30,
      save_on_commit: false
    }, { kind: "draft-apply" })
  }

  function keyboardSaveDraft() {
    if (root.draftName() !== "") {
      root.previewDraft()
      return
    }
    root.creatingProfile = true
    root.saveName = ""
    Qt.callLater(function() { profileNameInput.forceActiveFocus() })
  }

  function handleExpandedMove(dx, dy) {
    if (root.keyboardHelpOpen) {
      root.keyboardHelpOpen = false
      return
    }
    if (root.previewTransaction !== "") return
    if (root.activePage === "layout") {
      // The key catcher swaps Left and Right for right-to-left text, but the
      // canvas is physical space: Left always moves a display left.
      if (root.keyboardLayoutPane === "canvas") root.nudgeSelectedOutput((Strings.rightToLeft() ? -dx : dx) * 100, dy * 100)
      else if (dy !== 0) root.moveInspectorCursor(dy)
      else if (dx !== 0) root.adjustInspectorField(dx)
    } else if (root.activePage === "profiles") {
      if (dy !== 0) root.selectSavedProfile(dy)
    } else if (root.activePage === "workspaces") {
      if (dy !== 0) root.moveWorkspaceCursor(dy)
      else if (dx !== 0) root.adjustWorkspaceKeyboard(dx)
    }
  }

  function handleExpandedActivate(returnPressed) {
    if (root.keyboardHelpOpen) {
      root.keyboardHelpOpen = false
      return
    }
    if (root.previewTransaction !== "") {
      root.keepPreview()
      return
    }
    if (root.activePage === "layout") {
      if (root.keyboardLayoutPane === "canvas") {
        if (returnPressed) root.cycleLayoutKeyboardPane(1)
        else if (root.selectedOutput) root.editOutput({ enabled: root.selectedOutput.enabled === false })
      } else root.activateInspectorField()
    } else if (root.activePage === "profiles") {
      if (returnPressed) root.activateSelectedSavedProfile()
      else root.setProfileAutomatic(!root.profileAutomatic)
    } else if (root.activePage === "workspaces") {
      if (root.pickerOfferVisible && root.workspaceKeyboardIndex === root.workspacePlanKeyboardCount()) root.activateWorkspacePicker()
      else root.adjustWorkspaceKeyboard(1)
    }
  }

  function handleExpandedTab(direction) {
    if (root.keyboardHelpOpen) {
      root.keyboardHelpOpen = false
      return
    }
    if (root.activePage === "layout") root.cycleLayoutKeyboardPane(direction)
  }

  function handleExpandedText(text) {
    var key = String(text || "")
    if (root.keyboardHelpOpen) {
      root.keyboardHelpOpen = false
      return
    }
    if (root.previewTransaction !== "") {
      if (key === "y" || key === "Y") root.keepPreview()
      else if (key === "n" || key === "N") root.revertPreview()
      return
    }
    if (key === "1" || key === "2" || key === "3") {
      if (root.workspaceOnly) return
      root.activePage = key === "1" ? "layout" : (key === "2" ? "workspaces" : "profiles")
      return
    }
    if (key === "?") {
      root.keyboardHelpOpen = true
      return
    }
    if (key === "q") {
      root.close()
      return
    }
    if (key === "R") {
      if (root.daemonOutdated) root.restartService()
      return
    }
    if (key === "r") {
      root.requestEditorState()
      return
    }
    if (key === "s") {
      root.keyboardSaveDraft()
      return
    }
    if (key === "a") {
      if (root.activePage === "profiles") root.activateSelectedSavedProfile()
      else root.applyDraft()
      return
    }

    if (root.activePage === "layout") {
      if (key === "0") { if (root.arrangeable) root.editOutput({ x: 0, y: 0 }) }
      else if (key === "m") root.toggleDisplayMode()
      else if (key === "[") root.selectOutput(-1)
      else if (key === "]") root.selectOutput(1)
      else if (root.keyboardLayoutPane === "canvas" && key === "H") root.nudgeSelectedOutput(-500, 0)
      else if (root.keyboardLayoutPane === "canvas" && key === "L") root.nudgeSelectedOutput(500, 0)
      else if (root.keyboardLayoutPane === "canvas" && key === "K") root.nudgeSelectedOutput(0, -500)
      else if (root.keyboardLayoutPane === "canvas" && key === "J") root.nudgeSelectedOutput(0, 500)
      else if (root.keyboardLayoutPane !== "canvas" && (key === "-" || key === "_")) root.adjustInspectorField(-1)
      else if (root.keyboardLayoutPane !== "canvas" && (key === "+" || key === "=")) root.adjustInspectorField(1)
    } else if (root.activePage === "profiles") {
      if (key === "e") root.beginExecEdit()
      else if (key === "d") root.deleteSelectedSavedProfile()
    } else if (root.activePage === "workspaces") {
      if (key === "-" || key === "_") root.adjustWorkspaceKeyboard(-1)
      else if (key === "+" || key === "=") root.adjustWorkspaceKeyboard(1)
    }
  }

  function previewProfile(name) {
    var selected = String(name || root.profileChoice || "")
    if (selected === "") return
    if (!root.managedChecked) return
    if (root.previewPending || root.previewTransaction !== "") return
    root.lastError = ""
    root.previewPending = true
    if (root.previewCoordinatorReady("startSavedProfilePreview")) {
      if (!root.previewCoordinator.startSavedProfilePreview(selected, 30)) {
        root.previewPending = false
        root.lastError = String(root.previewCoordinator.errorMessage
          || Strings.t("error.openConfirmation", "Could not open the display confirmation."))
      }
      return
    }
    root.send("preview", { profile_name: selected, timeout_seconds: 30 }, {
      kind: "profile",
      name: selected
    })
  }

  function activateSelectedSavedProfile() {
    if (root.draftDirty || root.editPending) {
      root.lastError = Strings.t("error.editsBeforeUse", "Save or discard your edits before using another profile.")
      return
    }
    var selected = String(root.selectedSavedProfileName || "")
    if (selected === "" || selected === root.activeProfile) return
    root.profileChoice = selected
    root.previewProfile(selected)
  }

  function adjustPriority(name, delta) {
    if (!root.prioritySupported || !root.backendConnected || root.priorityPending || root.draftDirty
        || root.editPending || root.previewPending || root.previewTransaction !== "") return
    const saved = Model.profileSummaryByName(root.document, name)
    if (!saved || (delta !== 1 && delta !== -1)) return
    const value = Number(saved.priority || 0) + delta
    if (!Number.isInteger(value) || value < -100 || value > 100) return
    root.lastError = ""
    root.priorityPending = root.send("set_profile_priority", { name: name, priority: value }) !== ""
  }

  function setProfileAutomatic(enabled) {
    if (!root.managedChecked || !root.backendConnected || root.profileModePending || root.previewTransaction !== "") return
    // Pausing pins the saved profile on screen. When none matches, preview the
    // recommended one: keeping it pins it, and reverting leaves matching on.
    if (!enabled && root.activeProfile === "") {
      if (root.recommendedProfile !== "") root.previewProfile(root.recommendedProfile)
      return
    }
    root.lastError = ""
    if (enabled && root.activeProfile !== "") {
      root.profileChoice = root.activeProfile
      root.selectedSavedProfileName = root.activeProfile
    }
    root.profileModePending = true
    root.send("set_profile_auto", { enabled: enabled })
  }

  // The rotation lock is live state, not part of the draft: it holds the turn
  // the sensor gives panels that rotate automatically.
  function setRotationLock(locked) {
    if (!root.rotation || root.rotation.available !== true || root.rotationLockPending) return
    root.lastError = ""
    root.rotationLockPending = true
    root.send("set_rotation", { locked: locked === true })
  }

  // Makes the device's current position its upright one.
  function calibrateRotation() {
    if (!root.rotation || root.rotation.available !== true || root.rotationLockPending) return
    root.lastError = ""
    root.rotationLockPending = true
    root.send("set_rotation", { calibrate: true })
  }

  function resetRotation() {
    var edit = Model.outputFieldResetEdit(root.profileDefaults, root.selectedOutputKey, "transform") || {}
    if (root.selectedRotationAuto || root.outputFieldChanged("rotation_auto")) {
      var auto = Model.outputFieldResetEdit(root.profileDefaults, root.selectedOutputKey, "rotation_auto")
      if (auto) edit.rotation_auto = auto.rotation_auto
    }
    root.editOutput(edit)
  }

  function beginCreateProfile() {
    if (!root.managedChecked || !root.editorReady || root.editPending
        || root.daemonPreview || root.previewTransaction !== "" || root.previewPending) return
    root.lastError = ""
    root.profileDefaults = Model.clone(root.draftProfile)
    root.sourceProfile = ""
    root.saveName = ""
    root.creatingProfile = true
    root.activePage = "layout"
    root.expanded = true
    Qt.callLater(function() { profileNameInput.forceActiveFocus() })
  }

  function keepPreview() {
    if (root.previewTransaction === "" || root.previewPending) return
    root.previewPending = true
    if (root.previewCoordinator
        && String(root.previewCoordinator.transactionId || "") === root.previewTransaction) {
      if (!root.previewCoordinator.keep()) root.previewPending = false
      return
    }
    root.ownedPreviewTransaction = root.previewTransaction
    root.send("commit", {
      transaction_id: root.previewTransaction,
      save: root.previewKind === "draft"
    }, { kind: root.previewKind })
  }

  function revertPreview() {
    if (root.previewTransaction === "" || root.previewPending) return
    root.previewPending = true
    if (root.previewCoordinator
        && String(root.previewCoordinator.transactionId || "") === root.previewTransaction) {
      if (!root.previewCoordinator.revert()) root.previewPending = false
      return
    }
    root.ownedPreviewTransaction = root.previewTransaction
    root.send("revert", { transaction_id: root.previewTransaction }, { kind: root.previewKind })
  }

  function clearPreview(reload) {
    root.previewTransaction = ""
    root.ownedPreviewTransaction = ""
    root.previewKind = ""
    root.previewDeadline = ""
    root.previewSeconds = 0
    root.previewPending = false
    previewTimer.stop()
    if (reload) root.requestEditorState()
  }

  function updatePreviewClock() {
    var deadline = Date.parse(root.previewDeadline)
    if (!isFinite(deadline)) return
    root.previewSeconds = Math.max(0, Math.ceil((deadline - Date.now()) / 1000))
    if (root.previewSeconds === 0) root.clearPreview(true)
  }

  function updateDocument(value) {
    if (!value || typeof value !== "object") return
    root.statusRevision++
    root.statusRetry = false
    root.displaysConnecting = false
    if (root.lastError === "Displays are still connecting; try again shortly.") root.lastError = ""
    var monitorsChanged = Model.monitorStateSignature(root.monitorSummaries)
      !== Model.monitorStateSignature(value.monitors)
      || String((root.document || {}).monitor_set_hash || "") !== String(value.monitor_set_hash || "")
    root.document = value
    root.documentReady = true
    root.syncDaemonPreview(value.daemon ? value.daemon.preview : null)
    if (monitorsChanged) {
      root.monitorTopologyRevision++
      root.queueEditorRefresh(true)
    }
    if (root.serviceActionPending) {
      var unmanaged = !!(value.daemon && value.daemon.unmanaged)
      if (root.serviceTargetManaged === !unmanaged) {
        root.serviceActionPending = false
        root.serviceAction = ""
        serviceConfirmationTimer.stop()
      }
    }
  }

  function syncDaemonPreview(pending) {
    var id = pending ? String(pending.transaction_id || "") : ""
    if (id !== "") {
      var coordinated = root.previewCoordinator
        && String(root.previewCoordinator.transactionId || "") === id
      if (!coordinated && !Model.canConfirmPreview(pending, root.ownedPreviewTransaction)) {
        // Another client holds the preview this panel adopted, such as a TUI
        // whose connection came back. Leave its confirmation to that client.
        if (root.previewTransaction === id && !root.previewPending) root.clearPreview(false)
        return
      }
      // The shell service recovers abandoned previews when it is available.
      if (!coordinated && root.previewTransaction !== id
          && root.previewCoordinatorReady("keep")) return
      root.previewTransaction = id
      root.previewKind = pending.save_on_commit ? "draft" : "profile"
      root.previewDeadline = String(pending.deadline || "")
      if (pending.profile && pending.profile.outputs instanceof Array) {
        root.draftProfile = Model.clone(pending.profile)
        root.profileChoice = String(pending.profile_name || pending.profile.name || "")
        root.selectedSavedProfileName = root.profileChoice
      }
      root.updatePreviewClock()
      previewTimer.start()
      if ((!root.previewCoordinator || !root.previewCoordinator.connected)
          && !root.opened && !previewRecoveryTimer.running)
        previewRecoveryTimer.start()
      return
    }
    if (root.previewTransaction !== "" && !root.previewPending) root.clearPreview(false)
  }

  function handleMessage(line) {
    var envelope = Model.parseEnvelope(line)
    if (!envelope) {
      root.lastError = Strings.t("error.invalidIpc", "hyprmoncfg returned an invalid IPC message.")
      return
    }
    if (envelope.type === "event") {
      if (envelope.event === "status") root.updateDocument(envelope.data)
      return
    }

    var method = root.pendingMethods[String(envelope.id)] || ""
    var context = root.pendingContexts[String(envelope.id)] || ({})
    delete root.pendingMethods[String(envelope.id)]
    root.pendingMethods = Object.assign({}, root.pendingMethods)
    delete root.pendingContexts[String(envelope.id)]
    // Events and preview transitions supersede snapshots from earlier reads.
    if ((method === "status" || method === "subscribe")
        && context.statusRevision !== root.statusRevision) {
      // The snapshot is obsolete, but subscription still completes reconnect.
      if (method === "subscribe" && root.opened && !root.editorReady && !root.editorLoading)
        root.requestEditorState()
      return
    }
    if (method === "scale_info") {
      root.receiveScaleInfo(context.scaleKey, envelope)
      return
    }
    if (envelope.error) {
      if (method === "editor_state") root.editorLoading = false
      if (method === "edit_profile") root.editPending = false
      if (method === "preview" || method === "commit" || method === "revert") root.previewPending = false
      if ((method === "commit" || method === "revert") && Model.previewOwnedElsewhere(envelope.error)) {
        root.clearPreview(false)
        return
      }
      if (method === "set_profile_priority") root.priorityPending = false
      if (method === "set_profile_auto") root.profileModePending = false
      if (method === "set_rotation") root.rotationLockPending = false
      root.lastError = String(envelope.error.message || Strings.t("error.requestFailed", "hyprmoncfg request failed"))
      if (envelope.error.code === "compositor_busy") {
        root.displaysConnecting = true
        root.statusRetry = true
        if (method === "editor_state") {
          root.editorRetry = true
          root.queueEditorRefresh(context.automaticEditorRefresh === true)
        }
      }
      return
    }
    if (method === "editor_state") {
      var snapshotChanged = !Model.monitorSnapshotsMatch(root.document, envelope.result)
      if (snapshotChanged || context.topologyRevision !== root.monitorTopologyRevision
          || root.editorPreviewBlocked || context.previewRevision !== root.editorPreviewRevision
          || (context.automaticEditorRefresh
            && (root.editorRefreshBlocked
              || context.interactionRevision !== root.editorInteractionRevision))) {
        root.editorLoading = false
        root.queueEditorRefresh(context.automaticEditorRefresh === true)
        // A newer editor snapshot can arrive before status, or after a lost
        // status event. Refresh status as well so recovery can make progress.
        if (snapshotChanged) root.statusRetry = true
        return
      }
    }
    if (method === "status" || method === "subscribe") {
      root.updateDocument(envelope.result)
      if (method === "subscribe" && root.opened) root.requestEditorState()
    }
    else if (method === "editor_state") root.updateEditor(envelope.result, context.automaticEditorRefresh === true)
    else if (method === "edit_profile") {
      var result = envelope.result || {}
      if (!result.profile || !(result.profile.outputs instanceof Array)) {
        root.editPending = false
        root.lastError = Strings.t("error.invalidProfile", "hyprmoncfg returned an invalid edited profile.")
        return
      }
      root.draftProfile = result.profile
      root.workspacePlan = result.workspace_plan instanceof Array ? result.workspace_plan : []
      root.draftDirty = true
      root.finishOutputEdit()
      Qt.callLater(function() {
        root.normalizeWorkspaceCursor()
        if (root.activePage === "workspaces") root.ensureManualWorkspaceRules()
      })
    } else if (method === "preview") {
      var transaction = envelope.result || {}
      root.previewTransaction = String(transaction.id || "")
      root.ownedPreviewTransaction = root.previewTransaction
      root.previewKind = String(context.kind || "profile")
      root.previewDeadline = String(transaction.deadline || "")
      root.previewPending = false
      root.updatePreviewClock()
      previewTimer.start()
    } else if (method === "commit" || method === "revert") {
      root.clearPreview(true)
    } else if (method === "set_profile_priority") {
      root.priorityPending = false
      root.requestEditorState()
    } else if (method === "set_profile_auto") {
      root.profileModePending = false
    } else if (method === "set_rotation") {
      root.rotationLockPending = false
    } else if (method === "save" || method === "delete") {
      root.requestEditorState()
    } else if (method === "rename_profile") {
      root.renamedProfileName = context.name || ""
      root.requestEditorState()
    }
  }

  function itemCount() {
    if (!root.compatible) return 1
    return root.layoutRowIndex + 1
  }

  function moveCursor(delta) {
    root.cursorActive = true
    // Rows below 0 are Text size and Terminal, above Management, when their
    // commands exist.
    root.cursorIndex = Math.max(0 - root.compactTopRows.length,
      Math.min(root.itemCount() - 1, root.cursorIndex + delta))
  }

  function adjustCompactTopRow(deltaSteps) {
    var row = Model.compactTopRow(root.compactTopRows, root.cursorIndex)
    // The chips sit on the canvas, which doesn't mirror, but the key catcher
    // swaps Left and Right for right-to-left text.
    if (row === "displaymode") root.setDisplayMode((Strings.rightToLeft() ? -deltaSteps : deltaSteps) < 0 ? "extend" : "mirror")
    else if (row === "textsize") root.adjustTextSize(deltaSteps)
    else if (row === "terminal") root.adjustTerminalSize(deltaSteps)
  }

  // ---- Text size: Omarchy's desktop-wide setting, changed only through
  // omarchy-display-text-size. Live desktop state like brightness; never part
  // of a profile and never written by this panel.
  property bool textSizeAvailable: false
  property int textSizePreviewIndex: -1
  // A text-size change rescales the whole panel and slides rows under a still
  // pointer. While true, hover may not move the keyboard cursor.
  property bool reflowingText: false
  // Hyprland's animations:enabled, the desktop's motion preference.
  property bool reducedMotion: false

  function markReflowing() {
    root.reflowingText = true
    reflowSettle.restart()
  }

  function checkTextSizeCommand() {
    if (textSizeProbe.running) return
    textSizeProbe.command = ["sh", "-c", "command -v omarchy-display-text-size >/dev/null 2>&1"]
    textSizeProbe.running = true
  }

  function setTextSize(pixels) {
    if (!root.textSizeAvailable) return
    root.markReflowing()
    root.textSizePreviewIndex = Model.nearestTextStop(pixels)
    textSizeProcess.command = ["omarchy-display-text-size", String(pixels)]
    if (!textSizeProcess.running) textSizeProcess.running = true
  }

  function adjustTextSize(deltaSteps) {
    if (!root.textSizeAvailable) return
    var index = Model.steppedTextIndex(
      Model.textStopIndex(root.textSizePreviewIndex, Style.font.baseSize), deltaSteps)
    root.setTextSize(Model.textSizeStops[index])
  }

  // ---- Terminal font size: the terminals' font alone, through Omarchy's
  // omarchy-terminal-font-size. Until an Omarchy release ships it, the copy in
  // bin/ runs instead, and only on Omarchy. Text size sets it too, in
  // proportion, so it is read again after every text size change. Live
  // desktop state like text size: never part of a profile.
  property int terminalSize: 0
  property int terminalSizePreviewIndex: -1
  property bool terminalSizeReadPending: false
  readonly property bool terminalSizeAvailable: terminalSize > 0
  readonly property string bundledTerminalSizeCommand:
    decodeURIComponent(String(Qt.resolvedUrl("bin/omarchy-terminal-font-size")).replace(/^file:\/\//, ""))
  readonly property var compactTopRows: Model.compactTopRows(textSizeAvailable, terminalSizeAvailable,
    root.compatible && root.displayMode.available)
  onCompactTopRowsChanged: {
    if (root.cursorIndex < -root.compactTopRows.length) root.cursorIndex = -root.compactTopRows.length
  }

  function terminalSizeCommand(args) {
    return ["sh", "-c",
      "if command -v omarchy-terminal-font-size >/dev/null 2>&1; then exec omarchy-terminal-font-size \"$@\"; "
        + "elif command -v omarchy-cmd-present >/dev/null 2>&1; then exec bash \"$0\" \"$@\"; fi",
      root.bundledTerminalSizeCommand].concat(args || [])
  }

  function readTerminalSize() {
    if (terminalSizeReader.running) {
      root.terminalSizeReadPending = true
      return
    }
    terminalSizeReader.command = root.terminalSizeCommand([])
    terminalSizeReader.running = true
  }

  function setTerminalSize(points) {
    if (!root.terminalSizeAvailable) return
    root.terminalSizePreviewIndex = Model.nearestStop(Model.terminalSizeStops, points)
    terminalSizeProcess.command = root.terminalSizeCommand([String(points)])
    if (!terminalSizeProcess.running) terminalSizeProcess.running = true
  }

  function adjustTerminalSize(deltaSteps) {
    if (!root.terminalSizeAvailable) return
    var index = Model.steppedTerminalIndex(
      Model.terminalStopIndex(root.terminalSizePreviewIndex, root.terminalSize), deltaSteps)
    root.setTerminalSize(Model.terminalSizeStops[index])
  }

  function checkMotionPreference() {
    if (motionProbe.running) return
    motionProbe.command = ["hyprctl", "-j", "getoption", "animations:enabled"]
    motionProbe.running = true
  }

  function activateCursor() {
    if (!root.compatible) {
      root.install()
      return
    }
    if (root.cursorIndex < 0) {
      if (Model.compactTopRow(root.compactTopRows, root.cursorIndex) === "displaymode") root.toggleDisplayMode()
      return
    }
    if (root.cursorIndex === 0) {
      root.setManaged(!root.managedChecked)
      return
    }
    var row = root.actionRows[root.cursorIndex - 1]
    if (row) {
      root.activateRow(String(row.id))
      return
    }
    root.launchTui()
  }

  function activateRow(id) {
    if (id === "restart-service") root.restartService()
    else if (id === "switch-to-binary") root.switchToBinary()
  }

  Component.onCompleted: {
    root.checkInstallation()
    root.checkTextSizeCommand()
    root.readTerminalSize()
    root.restorePanelExpanded()
  }
  onActivePageChanged: {
    if (root.workspaceOnly && root.activePage !== "workspaces") { root.activePage = "workspaces"; return }
    if (root.activePage === "workspaces") {
      Qt.callLater(function() { root.ensureManualWorkspaceRules() })
      if (root.opened) root.checkWorkspacePicker()
    }
  }

  Connections {
    target: root.previewCoordinator
    ignoreUnknownSignals: true
    function onWorkspacePageRequested(origin) { root.openWorkspacePage(origin) }
    function onTransactionIdChanged() { root.statusRevision++; root.editorPreviewRevision++; root.syncDaemonPreview(root.daemonPreview) }
    function onRequestPendingChanged() { root.statusRevision++; root.editorPreviewRevision++ }
    function onActionPendingChanged() { root.statusRevision++; root.editorPreviewRevision++ }
    function onPreviewFinished() { root.clearPreview(true) }
    function onIdentifyErrorChanged() {
      if (root.previewCoordinator.identifyError) root.lastError = root.previewCoordinator.identifyError
    }
    function onRequestFinished(success, message) {
      root.previewPending = false
      if (!success && String(message || "") !== "") root.lastError = String(message)
    }
  }

  onOpenedChanged: {
    if (!opened && rotateMenu.visible) rotateMenu.close()
    if (opened) {
      root.cursorIndex = 0
      root.cursorActive = false
      root.keyboardLayoutPane = "canvas"
      root.keyboardInspectorField = 0
      root.workspaceKeyboardIndex = 0
      root.checkWorkspacePicker()
      root.checkInstallation()
      root.checkTextSizeCommand()
      root.readTerminalSize()
      root.checkMotionPreference()
      if (root.compatible) root.checkServiceState()
      if (root.backendConnected) root.requestEditorState()
      brightnessSelectionTimer.restart()
    } else {
      brightnessSetDebounce.stop()

      profileActions.close()
      deleteConfirmation.close()
      root.deleteProfileName = ""
    }
  }

  Socket {
    id: backendSocket
    path: root.socketPath
    connected: false
    parser: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { root.handleMessage(line) }
    }
    onConnectedChanged: {
      if (connected) {
        root.connectionGrace = false
        root.lastError = ""
        root.installing = false
        root.subscribe()
      } else {
        root.pendingMethods = ({})
        root.pendingContexts = ({})
        // The next daemon may be another version: ask it afresh.
        root.scaleInfos = ({})
        root.scaleInfoPending = ({})
        root.scaleInfoSupported = true
        root.editorReady = false
        root.editorLoading = false
        root.editorRefreshQueued = false
        root.editorResetQueued = false
        root.monitorTopologyRevision++
        root.editPending = false
        root.profileModePending = false
        root.priorityPending = false

        root.statusRetry = false
        root.editorRetry = false
        root.displaysConnecting = false
        root.clearPreview(false)
        if (root.compatible && (root.serviceEnabled || root.serviceActive))
          serviceRefreshTimer.restart()
      }
    }
    onError: function(error) {
      // Quickshell 0.3.2 still uses its socket after emitting error. Disconnecting
      // synchronously can clear that pointer inside its error handler.
      Qt.callLater(function() { backendSocket.connected = false })
    }
  }

  Process {
    id: packageProcess
    command: ["sh", "-c", Model.packageProbeCommand()]
    stdout: StdioCollector { id: packageOutput; waitForEnd: true }
    // pacman returns nonzero for absent names even when another one is installed.
    onExited: root.installedPackage = Model.installedPackage(packageOutput.text)
  }

  Process {
    id: whichProcess
    stdout: StdioCollector { id: versionOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 3 && root.installing) return
      root.checkPackage()

      root.checkingInstallation = false
      root.installationStateKnown = true
      var probedInstalled = exitCode === 0
      var probedCompatible = probedInstalled && Model.versionAtLeast(versionOutput.text, "1.24.0")

      if (root.installing && exitCode === 2) {
        root.installing = false
        installPoll.stop()
        installTimeout.stop()
        root.lastError = String(versionOutput.text || "").trim() === "130"
          ? Strings.t("install.canceled", "Installation was canceled.")
          : Strings.t("install.unfinished", "Installation did not finish. Check the Omarchy terminal and try again.")
        return
      }

      if (root.installing && !probedCompatible) {
        root.installing = false
        installPoll.stop()
        installTimeout.stop()
        root.lastError = Strings.t("install.versionStillRequired", "The update finished, but hyprmoncfg %1 or newer is still required.", "1.24.0")
        return
      }

      root.installed = probedInstalled
      root.installedVersion = probedInstalled ? String(versionOutput.text || "") : ""
      root.compatible = probedCompatible
      if (root.compatible) {
        root.installing = false
        installPoll.stop()
        installTimeout.stop()
        root.checkServiceState()
      } else {
        backendSocket.connected = false
        root.serviceStateKnown = false
      }
    }
  }

  Process {
    id: enabledProcess
    onExited: function(exitCode) {
      root.serviceEnabled = exitCode === 0
      activeProcess.command = ["systemctl", "--user", "is-active", "--quiet", "hyprmoncfgd.service"]
      activeProcess.running = true
    }
  }

  Process {
    id: activeProcess
    onExited: function(exitCode) {
      var wasActive = root.serviceActive
      root.serviceActive = exitCode === 0
      root.serviceStateKnown = true
      if (root.serviceActive) {
        if (!root.backendConnected) {
          if (!wasActive) {
            root.connectionGrace = true
            connectionGraceTimer.restart()
          }
          root.connectBackend()
        }
      } else {
        root.connectionGrace = false
        backendSocket.connected = false
      }
      if (root.serviceActionPending && !serviceProcess.running) {
        // Turning management off no longer stops the unit, so only the
        // managed direction can be confirmed from systemctl. The other one is
        // confirmed by the daemon's status document in updateDocument.
        var confirmed = root.serviceTargetManaged
          && root.serviceEnabled
          && root.serviceActive
        if (confirmed) {
          root.serviceActionPending = false
          root.serviceAction = ""
          serviceConfirmationTimer.stop()
        } else {
          serviceRefreshTimer.restart()
        }
      }
    }
  }

  Process {
    id: installPreparationProcess
    onExited: function(exitCode) {
      if (!root.installing) return
      if (exitCode !== 0) {
        root.installing = false
        root.lastError = Strings.t("install.prepareFailed", "Could not prepare the hyprmoncfg update.")
        return
      }
      installerProcess.command = Model.installProcessArgs(root.installingBinary)
      // Release the overlay's keyboard focus before presenting a sudo prompt.
      root.close()
      Qt.callLater(function() { installerProcess.startDetached() })
      installPoll.restart()
      installTimeout.restart()
    }
  }

  Process { id: installerProcess }
  Process {
    id: pickerProbe
    command: ["timeout", "5s", "omarchy", "plugin", "list", "--json"]
    stdout: StdioCollector { id: pickerOutput; waitForEnd: true }
    onExited: function(exitCode) { root.pickerStatus = exitCode === 0 ? Picker.parseStatus(pickerOutput.text) : null }
  }
  Process { id: pickerAction }

  Process {
    id: serviceProcess
    stderr: StdioCollector { id: serviceStderr; waitForEnd: true }
    onExited: function(exitCode) {
      var action = root.serviceAction
      if (exitCode !== 0) {
        root.serviceActionPending = false
        root.serviceAction = ""
        var fallback = action === "disable" ? Strings.t("error.returnManagement", "Could not return display management to Omarchy.") : Strings.t("error.startFailed", "Could not start hyprmoncfg.")
        root.lastError = String(serviceStderr.text || fallback).trim()
      } else if (action === "disable") {
        root.checkServiceState()
      } else {
        root.connectionGrace = true
        connectionGraceTimer.restart()
        reconnectTimer.restart()
      }
      if (exitCode === 0) serviceConfirmationTimer.restart()
      serviceRefreshTimer.restart()
    }
  }

  Process { id: tuiProcess }

  Process {
    id: textSizeProbe
    onExited: function(exitCode) { root.textSizeAvailable = exitCode === 0 }
  }

  Process {
    id: textSizeProcess
    stdout: StdioCollector { waitForEnd: true }
    // A failed change leaves the live size where it was; follow it again.
    // Either way the terminal font may have moved with it.
    onExited: function(exitCode) {
      if (exitCode !== 0) root.textSizePreviewIndex = -1
      root.readTerminalSize()
    }
  }

  Process {
    id: terminalSizeReader
    stdout: StdioCollector {
      id: terminalSizeOutput
      waitForEnd: true
      onStreamFinished: {
        root.terminalSize = Model.parseTerminalSize(terminalSizeOutput.text)
        root.terminalSizePreviewIndex = -1
        if (root.terminalSizeReadPending) {
          root.terminalSizeReadPending = false
          root.readTerminalSize()
        }
      }
    }
  }

  // The size is read back afterwards, which also drops the pending stop.
  Process {
    id: terminalSizeProcess
    onExited: root.readTerminalSize()
  }

  Process {
    id: motionProbe
    stdout: StdioCollector {
      id: motionOutput
      waitForEnd: true
      onStreamFinished: root.reducedMotion = Model.motionReduced(motionOutput.text)
    }
  }

  Timer {
    id: reflowSettle
    interval: 300
    onTriggered: root.reflowingText = false
  }

  // When the live base size lands on the pending stop, follow it again. The
  // change reflows the panel, so hover stays quiet for a beat.
  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      root.markReflowing()
      if (Model.textPreviewSettled(root.textSizePreviewIndex, Style.font.baseSize))
        root.textSizePreviewIndex = -1
    }
  }

  // Status events arrive while the panel remains open, including hotplug and
  // automatic profile changes. Refresh its separate editor snapshot after the
  // burst settles, preserving edits and waiting for any in-flight read.
  Timer {
    interval: 1000
    repeat: true
    running: root.opened && root.backendConnected && (root.statusRetry || root.editorRetry)
    onTriggered: root.retryConnectingDisplays()
  }

  Timer {
    id: editorRefreshTimer
    interval: 200
    repeat: true
    running: root.backendConnected && (root.editorResetQueued
      || (root.editorRefreshQueued && !root.editorRefreshBlocked))
    onTriggered: root.requestEditorState(!root.editorResetQueued)
  }

  Timer {
    id: brightnessSelectionTimer
    interval: 80
    repeat: false
    onTriggered: root.refreshBrightness()
  }

  Timer {
    id: brightnessSetDebounce
    interval: 180
    repeat: false
    onTriggered: root.setBrightness(root.brightnessPercent)
  }

  Timer {
    interval: 5000
    repeat: true
    running: root.opened && root.brightnessConnector !== ""
    onTriggered: root.refreshBrightness()
  }

  Process {
    id: brightnessReadProcess
    stdout: StdioCollector { id: brightnessReadOutput; waitForEnd: true }
    onExited: function(exitCode) {
      var connector = root.brightnessReadConnector
      var parsed = Number(String(brightnessReadOutput.text || "").trim())
      if (connector === root.brightnessConnector) {
        root.brightnessLoading = false
        root.brightnessAvailable = exitCode === 0 && isFinite(parsed)
        if (root.brightnessAvailable) root.brightnessPercent = Model.clampBrightness(parsed)
      }
      if (root.brightnessReadQueued) {
        root.brightnessReadQueued = false
        brightnessSelectionTimer.restart()
      }
    }
  }

  Process {
    id: brightnessSetProcess
    onExited: function(exitCode) {
      var completedConnector = root.brightnessSetConnector
      if (exitCode !== 0 && completedConnector === root.brightnessConnector) {
        root.brightnessAvailable = false
      }

      if (root.brightnessSetQueued) {
        root.brightnessSetQueued = false
        if (root.pendingBrightnessConnector === root.brightnessConnector)
          root.startBrightnessSet(root.pendingBrightnessConnector, root.pendingBrightnessPercent)
        return
      }

      if (root.brightnessReadQueued) {
        root.brightnessReadQueued = false
        // Avoid Omarchy's known immediate-read race after a successful write.
        // A new selection needs a read now; this display can wait for the
        // regular five-second reconciliation.
        if (completedConnector !== root.brightnessConnector || exitCode !== 0)
          brightnessSelectionTimer.restart()
      }
    }
  }

  Timer {
    id: installPoll
    interval: 1000
    repeat: true
    running: root.installing && !root.compatible
    onTriggered: root.checkInstallation()
  }

  Timer {
    id: installTimeout
    interval: 300000
    onTriggered: {
      if (!root.installing) return
      root.installing = false
      installPoll.stop()
      root.lastError = Strings.t("install.waiting", "Installation is still waiting. Check the Omarchy terminal and try again.")
    }
  }

  Timer {
    id: serviceRefreshTimer
    interval: 250
    onTriggered: root.checkServiceState()
  }

  Timer {
    id: serviceDiscoveryTimer
    interval: 2000
    repeat: true
    running: root.compatible && !root.backendConnected && !root.serviceActionPending
    onTriggered: root.checkServiceState()
  }

  Timer {
    id: connectionGraceTimer
    interval: 2000
    onTriggered: root.connectionGrace = false
  }

  Timer {
    id: serviceConfirmationTimer
    interval: 5000
    onTriggered: {
      if (!root.serviceActionPending) return
      root.serviceActionPending = false
      root.serviceAction = ""
      root.lastError = Strings.t("error.confirmSwitching", "Could not confirm the automatic switching state.")
      root.checkServiceState()
    }
  }

  Timer {
    id: reconnectTimer
    interval: 1000
    repeat: true
    running: root.compatible
      && (root.serviceActive || (root.serviceActionPending && root.serviceTargetManaged))
      && !root.backendConnected
    onTriggered: {
      root.checkServiceState()
      root.connectBackend()
    }
  }

  Timer {
    id: previewTimer
    interval: 250
    repeat: true
    onTriggered: root.updatePreviewClock()
  }

  // Applying a profile can rebuild Omarchy's per-screen bar and destroy the
  // panel that initiated the preview. The daemon keeps the transaction alive;
  // ask the shared bar host to reopen this widget on the focused output so the
  // replacement instance can show the same Keep/Revert choice.
  Timer {
    id: previewRecoveryTimer
    property int attempts: 0
    interval: 150
    repeat: true
    onRunningChanged: if (running) attempts = 0
    onTriggered: {
      attempts++
      if (root.previewTransaction === "" || root.opened) {
        stop()
        return
      }
      var host = root.bar && root.bar.shell ? root.bar.shell : null
      if (host && typeof host.summon === "function")
        host.summon(root.moduleName, "")
      if (attempts >= 20) stop()
    }
  }

  // The picker sends where it was clicked in the bar window's coordinates, so
  // the card hangs from an item at that place in the bar window itself. It
  // used to sit inside the icon, offset by the icon's position measured once
  // at load; a widget beside the icon changing width later moved the card.
  // KeyboardPanel tracks this item as it tracks any anchor.
  //
  // It joins the bar window only when the picker opens the page, never from a
  // binding on the window: the shell attaches a rebuilt bar window to its
  // items, and an item that joined it during that pass was counted in it
  // twice, kept the window once it was freed, and crashed the shell on a
  // monitor's return (crmne/omarchy-hyprmoncfg#58).
  Item {
    id: workspaceLaunchAnchor
    parent: root.workspaceLaunchOrigin ? root.workspaceLaunchContent : null
    readonly property var origin: root.workspaceLaunchOrigin || ({x:0,y:0,width:0,height:0})
    x: origin.x; y: origin.y
    width: origin.width; height: origin.height
  }
  // Shift+h/j/k/l stay the TUI's 500px jump, so only Ctrl and Alt gain letters.
  readonly property bool canvasKeysEnabled: root.opened && root.expanded && root.activePage === "layout"
    && root.keyboardLayoutPane === "canvas" && root.arrangeable
    && !root.keyboardHelpOpen && !root.execEditing && !keyCatcher.blocked
  KeyboardPanel {
    id: panel
    anchorItem: root.workspaceLaunchOrigin ? workspaceLaunchAnchor : root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: keyCatcher
    contentWidth: root.expanded
      ? panel.fittedContentWidth(root.appliedPanelWidth + root.panelHorizontalInset)
      : panel.fittedContentWidth(Style.space(430))
    contentHeight: root.expanded
      ? panel.fittedContentHeight(root.appliedPanelHeight)
      : panel.fittedContentHeight(root.compactLayout.height)

    Item {
      width: 0
      height: 0

      Shortcut {
        sequence: "Shift+Left"
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(-10, 0)
      }
      Shortcut {
        sequence: "Shift+Right"
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(10, 0)
      }
      Shortcut {
        sequence: "Shift+Up"
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(0, -10)
      }
      Shortcut {
        sequence: "Shift+Down"
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(0, 10)
      }
      Shortcut {
        sequences: ["Ctrl+Left", "Ctrl+H"]
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(-1, 0)
      }
      Shortcut {
        sequences: ["Ctrl+Right", "Ctrl+L"]
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(1, 0)
      }
      Shortcut {
        sequences: ["Ctrl+Up", "Ctrl+K"]
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(0, -1)
      }
      Shortcut {
        sequences: ["Ctrl+Down", "Ctrl+J"]
        enabled: root.canvasKeysEnabled
        onActivated: root.nudgeSelectedOutput(0, 1)
      }
      Shortcut {
        sequences: ["Alt+Left", "Alt+H"]
        enabled: root.canvasKeysEnabled
        onActivated: root.snapSelectedOutput("left")
      }
      Shortcut {
        sequences: ["Alt+Right", "Alt+L"]
        enabled: root.canvasKeysEnabled
        onActivated: root.snapSelectedOutput("right")
      }
      Shortcut {
        sequences: ["Alt+Up", "Alt+K"]
        enabled: root.canvasKeysEnabled
        onActivated: root.snapSelectedOutput("up")
      }
      Shortcut {
        sequences: ["Alt+Down", "Alt+J"]
        enabled: root.canvasKeysEnabled
        onActivated: root.snapSelectedOutput("down")
      }
      Shortcut {
        sequence: "L"
        enabled: !root.editPending && root.opened && root.expanded && root.activePage === "profiles"
          && !root.keyboardHelpOpen && !root.execEditing && !keyCatcher.blocked
        onActivated: root.loadSelectedSavedProfile()
      }
    }

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      property bool returnPressed: false
      blocked: root.execEditing || profileActions.visible || rotateMenu.visible || deleteConfirmation.visible || renameDialog.visible
        || profileNameInput.activeFocus
        || positionXField.input.activeFocus || positionYField.input.activeFocus
        || workspaceCountField.field.activeFocus || workspaceGroupSizeField.field.activeFocus
        || workspaceSlotsField.field.activeFocus
        || sdrBrightnessField.input.activeFocus || sdrSaturationField.input.activeFocus
        || sdrMinLuminanceField.input.activeFocus || sdrMaxLuminanceField.input.activeFocus
        || minLuminanceField.input.activeFocus || maxLuminanceField.input.activeFocus
        || maxAvgLuminanceField.input.activeFocus || iccProfileInput.activeFocus
        || modeDropdown.popupOpen || scaleField.dropdown.popupOpen || scaleField.customInput.activeFocus
        || mirrorDropdown.popupOpen || colorManagementDropdown.popupOpen
        || refreshField.popupOpen || vrrField.popupOpen || rotationField.popupOpen || placementField.popupOpen
        || sdrCurveField.popupOpen || forceWideField.popupOpen || forceHdrField.popupOpen
        || workspaceStrategyDropdown.popupOpen || workspacePersistenceDropdown.popupOpen
      onMoveRequested: function(dx, dy) {
        if (!root.expanded && dy !== 0) root.moveCursor(dy)
        else if (!root.expanded && dx !== 0 && root.cursorIndex < 0) root.adjustCompactTopRow(dx)
        else if (root.expanded) root.handleExpandedMove(dx, dy)
      }
      onReturnRequested: returnPressed = true
      onActivateRequested: {
        if (!root.expanded) root.activateCursor()
        else root.handleExpandedActivate(returnPressed)
        returnPressed = false
      }
      onCloseRequested: {
        if (root.keyboardHelpOpen) root.keyboardHelpOpen = false
        else if (root.previewTransaction !== "") root.revertPreview()
        else root.close()
      }
      onTabRequested: function(direction) {
        if (root.expanded) root.handleExpandedTab(direction)
        else root.switchPanel(direction)
      }
      onTextKey: function(text) { if (root.expanded) root.handleExpandedText(text) }

      // Pointer presence for the resize policy; passive, takes no input.
      HoverHandler { id: panelPointer; onHoveredChanged: root.applyPanelSize(false) }

      // Compact view: a fixed header, a body that scrolls only when the card is
      // clamped to the screen, and a fixed footer, so the current setup and its
      // actions are never cut off. Heights come from Model.compactPanelLayout.
      Item {
        id: compactColumn
        visible: !root.expanded
        anchors.fill: parent

        Column {
          id: compactHeader
          width: parent.width
          spacing: Style.space(14)

          Item {
            width: parent.width
            implicitHeight: Math.max(compactHeroIcon.implicitHeight, compactHeroLabels.implicitHeight, compactExpandButton.implicitHeight)

            DisplayIcon {
              id: compactHeroIcon
              size: Style.font.display
              optical: false
              monitorCount: root.monitorCount
              connected: root.backendConnected
              fontFamily: root.fontFamily
              foreground: root.foreground
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              opacity: root.backendConnected ? 1.0 : 0.6

            }

            Column {
              id: compactHeroLabels
              anchors.left: compactHeroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: compactExpandButton.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(1)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.workspaceOnly ? Strings.t("tab.workspaces", "Workspaces") : Strings.t("common.display", "Display")
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: "hyprmoncfg"
                horizontalAlignment: Text.AlignLeft
                font.capitalization: Font.AllUppercase
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
                elide: Text.ElideRight
              }
            }

            Button {
              id: compactExpandButton
              visible: root.compatible && !root.workspaceOnly
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: Strings.t("action.expand", "Expand")
              iconText: "󰊓"
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.expanded = true
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: root.lastError !== ""
            width: parent.width
            text: root.lastError
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
        }

        InspectorViewport {
          id: compactBody
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: compactHeader.bottom
          anchors.topMargin: Style.space(14)
          height: root.compactLayout.bodyHeight
          scrollBarGap: Style.space(4)
          formHeight: compactBodyColumn.implicitHeight
          // The keyboard cursor's row is scrolled into view.
          currentField: !root.cursorActive ? null
            : (root.cursorIndex < 0
              ? ({ displaymode: compactDisplayMode, terminal: compactTerminalSize, textsize: compactTextSize })[
                  Model.compactTopRow(root.compactTopRows, root.cursorIndex)] || null
              : (root.cursorIndex === 0 ? compactManagedToggle
                : compactActionRows.itemAt(root.cursorIndex - 1)))

          Column {
            id: compactBodyColumn
            width: parent.width
            spacing: Style.space(14)

            Column {
              visible: !root.compatible && !root.checkingInstallation
              width: parent.width
              spacing: Style.space(14)

              PanelSeparator { foreground: root.foreground }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.installed
                  ? Strings.t("install.updateHint", "Update hyprmoncfg to use the visual editor.")
                  : Strings.t("install.installHint", "Install hyprmoncfg to manage monitor layouts.")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
              }

              Button {
                width: parent.width
                text: root.installing
                  ? (root.installed ? Strings.t("install.updating", "Updating hyprmoncfg…") : Strings.t("install.installing", "Installing hyprmoncfg…"))
                  : (root.installed ? Strings.t("install.update", "Update hyprmoncfg") : Strings.t("install.install", "Install hyprmoncfg"))
                iconText: root.installed ? "󰚰" : "󰏔"
                iconSpinning: root.installing
                selected: !root.installed
                bordered: true
                enabled: !root.installing
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.install()
              }
            }

            Column {
              visible: root.compatible
              width: parent.width
              spacing: Style.space(14)

              PanelSeparator { foreground: root.foreground }

              EditorPane {
                width: parent.width
                // Fit the arrangement's aspect within the compact clamps. Size
                // from the viewport's full width, not this pane's: the pane
                // narrows when the body's scrollbar appears, which would
                // shorten the stage, hide the scrollbar, widen the pane and
                // grow the stage again in an endless layout loop.
                height: Model.compactStageHeight(root.layoutBounds, compactBody.width, root.sizingUnit,
                  root.layoutOffRow, root.displayMode.available)
                title: ""
                meta: ""
                active: true
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

                DisplayCanvas {
                  id: compactCanvas
                  anchors.fill: parent
                  chipTravelEnabled: root.opened
                  reducedMotion: root.reducedMotion
                  resizing: root.panelResizing
                  profile: root.draftProfile
                  editorDisplays: root.editorDocument.displays
                  notes: root.displayNotes
                  workspacePlan: root.workspacePlan
                  emphasis: "layout"
                  selectedKey: root.selectedOutputKey
                  interactive: false
                  selectable: root.editorReady
                  movable: root.rotatable && root.arrangeable
                  rotatable: root.rotatable
                  detailed: true
                  framed: true
                  foreground: root.foreground
                  dim: root.dim
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                  headerHeight: root.displayMode.available ? compactDisplayMode.implicitHeight + Style.space(14) : 0
                  onOutputSelected: function(key) { root.selectedOutputKey = key }
                  onOutputMoved: function(key, x, y, snapDistance) {
                    root.editOutput({ x: x, y: y, snap_distance: snapDistance }, key)
                  }
                  onOutputContextRequested: function(key, item, x, y) { root.openRotateMenu(key, item, x, y) }

                  DisplayModeSwitch {
                    id: compactDisplayMode
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Style.space(7)
                    visible: root.displayMode.available
                    enabled: root.displayModeEnabled
                    value: root.displayMode.mode
                    hasCursor: root.cursorActive && Model.compactTopRow(root.compactTopRows, root.cursorIndex) === "displaymode"
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onChanged: function(value) { root.setDisplayMode(value) }
                  }
                }
              }

              BorderSurface {
                id: compactDraftBar
                // Keep/Revert and Discard/Preview must be seen when they appear.
                onVisibleChanged: if (visible) Qt.callLater(function() { compactBody.reveal(compactDraftBar) })
                visible: root.draftDirty || root.previewTransaction !== ""
                width: parent.width
                implicitHeight: compactDraftActions.implicitHeight + Style.space(16)
                color: Style.selectedFillFor(root.foreground, Commons.Color.accent)
                borderSpec: Border.controlSpec("selected", root.foreground, Commons.Color.accent)
                radius: Style.cornerRadius
                opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

                Row {
                  id: compactDraftActions
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(7)

                  Column {
                    width: parent.width - compactDiscardDraft.width - compactApplyDraft.width - parent.spacing * 2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(1)

                    Text {
                      textFormat: Text.PlainText
                      width: parent.width
                      text: root.previewTransaction !== ""
                        ? (root.previewKind === "profile" ? Strings.t("preview.keepProfileTitle", "Keep this profile?") : Strings.t("preview.keepLayoutTitle", "Keep this layout?"))
                        : (root.editPending ? Strings.t("status.checkingLayout", "Checking layout…") : Strings.t("status.layoutChanged", "Layout changed"))
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      elide: Text.ElideRight
                    }

                    Text {
                      textFormat: Text.PlainText
                      visible: root.previewTransaction !== ""
                      width: parent.width
                      text: Strings.tn("preview.secondsToDecide", root.previewSeconds, "%1 second to decide", "%1 seconds to decide")
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  Button {
                    id: compactDiscardDraft
                    text: root.previewTransaction !== "" ? Strings.t("action.revert", "Revert") : Strings.t("action.discard", "Discard")
                    bordered: true
                    enabled: root.previewTransaction !== ""
                      ? !root.previewPending
                      : (!root.editorLoading && !root.editPending)
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(4)
                    onClicked: {
                      if (root.previewTransaction !== "") root.revertPreview()
                      else root.requestEditorState()
                    }
                  }

                  Button {
                    id: compactApplyDraft
                    text: root.previewTransaction !== ""
                      ? Strings.t("action.keep", "Keep")
                      : (root.sourceProfile !== "" ? Strings.t("action.preview", "Preview") : Strings.t("action.finishInEditor", "Finish in editor"))
                    selected: true
                    bordered: true
                    enabled: !root.editPending && !root.previewPending
                      && root.managedChecked
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(4)
                    onClicked: {
                      if (root.previewTransaction !== "") root.keepPreview()
                      else if (root.sourceProfile !== "") root.previewDraft()
                      else root.expanded = true
                    }
                  }
                }
              }

              PanelSeparator { visible: root.brightnessConnector !== "" || root.textSizeAvailable || root.terminalSizeAvailable; foreground: root.foreground }

              BrightnessControl {
                visible: root.brightnessConnector !== ""
                width: parent.width
                bar: root.bar
                connector: root.brightnessConnector
                displayLabel: root.brightnessDisplayLabel
                value: root.brightnessPercent
                available: root.brightnessAvailable
                loading: root.brightnessLoading
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onPreviewed: function(value) { root.previewBrightness(value) }
                onCommitted: function(value) {
                  brightnessSetDebounce.stop()
                  root.setBrightness(value)
                }
              }

              PanelSeparator { visible: (root.textSizeAvailable || root.terminalSizeAvailable) && root.brightnessConnector !== ""; foreground: root.foreground }

              TextSizeControl {
                id: compactTextSize
                visible: root.textSizeAvailable
                width: parent.width
                bar: root.bar
                previewIndex: root.textSizePreviewIndex
                hasCursor: root.cursorActive && Model.compactTopRow(root.compactTopRows, root.cursorIndex) === "textsize"
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onCommitted: function(size) { root.setTextSize(size) }
                onHoveredRow: if (!root.reflowingText) {
                  root.cursorActive = true
                  root.cursorIndex = Model.compactTopIndex(root.compactTopRows, "textsize")
                }
              }

              TextSizeControl {
                id: compactTerminalSize
                visible: root.terminalSizeAvailable
                width: parent.width
                bar: root.bar
                title: Strings.t("terminal.title", "TERMINAL")
                stops: Model.terminalSizeStops
                unit: "pt"
                baseSize: root.terminalSize
                previewIndex: root.terminalSizePreviewIndex
                hasCursor: root.cursorActive && Model.compactTopRow(root.compactTopRows, root.cursorIndex) === "terminal"
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onCommitted: function(size) { root.setTerminalSize(size) }
                onHoveredRow: if (!root.reflowingText) {
                  root.cursorActive = true
                  root.cursorIndex = Model.compactTopIndex(root.compactTopRows, "terminal")
                }
              }

              PanelSeparator { foreground: root.foreground }

              Column {
                width: parent.width
                spacing: Style.space(6)

                PanelSectionHeader {
                  text: Strings.t("management.title", "MONITOR MANAGEMENT")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                }

                Toggle {
                  id: compactManagedToggle
                  width: parent.width
                  label: Strings.t("management.managed", "Managed by hyprmoncfg")
                  description: {
                    if (root.serviceActionPending)
                      return root.serviceTargetManaged ? Strings.t("management.takingControl", "Taking control of display configuration…") : Strings.t("management.handingBack", "Handing display control back…")
                    if (root.serviceBroken) return Strings.t("management.serviceFailed", "The background service could not start")
                    if (root.managedChecked && root.profileAutomatic)
                      return Strings.t("management.automaticHint", "Switch layouts on monitor, lid, and resume events")
                    if (root.managedChecked) return Strings.t("management.ownsHint", "Owns and applies monitor configuration")
                    return Strings.t("management.readOnly", "Read-only: display configuration is controlled elsewhere")
                  }
                  checked: root.managedChecked
                  enabled: !root.serviceActionPending
                  hasCursor: root.cursorActive && root.cursorIndex === 0
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.setManaged(!root.managedChecked)
                }
              }

              Repeater {
                id: compactActionRows
                model: root.actionRows

                ActionRow {
                  required property var modelData
                  required property int index
                  width: parent.width
                  rowIndex: 1 + index
                  icon: String(modelData.icon)
                  title: String(modelData.title)
                  subtitle: String(modelData.subtitle)
                  onActivated: root.activateRow(String(modelData.id))
                }
              }
            }
          }
        }

        Column {
          id: compactFooter
          visible: root.compatible
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          spacing: Style.space(14)

          PanelSeparator { foreground: root.foreground }

          Column {
            width: parent.width
            spacing: Style.space(6)
            opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

            PanelSectionHeader {
              text: Strings.t("profile.header", "PROFILE")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            ProfileStatus {
              id: compactProfileStatus
              width: parent.width
              title: root.profileStatusTitle
              subtitle: root.profileStatusSubtitle
              iconText: root.monitorCount > 1 ? "󰍺" : "󰍹"
              foreground: root.foreground
              dim: root.dim
              fontFamily: root.fontFamily
            }

            Button {
              width: parent.width
              visible: !root.profileAutomatic
              text: root.profileModePending ? Strings.t("action.resumingMatching", "Resuming automatic matching…") : Strings.t("action.resumeMatching", "Resume automatic matching")
              selected: true
              bordered: true
              enabled: root.managedChecked && !root.profileModePending
                && root.previewTransaction === "" && !root.previewPending
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.setProfileAutomatic(true)
            }

            Button {
              width: parent.width
              visible: root.newSetupAvailable
              text: Strings.t("action.createProfile", "Create profile")
              selected: true
              bordered: true
              enabled: root.managedChecked && root.editorReady
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.beginCreateProfile()
            }

          }
        }
      }

      Item {
        id: expandedEditor
        visible: root.expanded
        anchors.fill: parent

        Item {
          id: editorNav
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: Style.space(38)

          Row {
            id: editorTabsRow
            visible: !root.workspaceOnly
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Repeater {
              model: root.pageOptions

              Button {
                required property var modelData
                focusable: true
                text: String(modelData.label || "")
                selected: String(modelData.value || "") === root.activePage
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                horizontalPadding: Style.space(7)
                verticalPadding: Style.space(3)
                onClicked: root.activePage = String(modelData.value || "layout")
              }
            }
          }

          Text {
            visible: root.workspaceOnly
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: Strings.t("tab.workspaces", "Workspaces")
            textFormat: Text.PlainText
            font.family: root.fontFamily; font.pixelSize: Style.font.title
            color: root.foreground
          }

          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Button {
              objectName: "workspaceDisplaySettings"
              visible: root.workspaceOnly
              anchors.verticalCenter: parent.verticalCenter
              text: "hyprmoncfg"
              tooltipText: Strings.t("header.openDisplaySettings", "Open display settings")
              focusable: true
              implicitHeight: identifyAllButton.implicitHeight
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.showDisplaySettings()
            }

            Button {
              id: identifyAllButton
              anchors.verticalCenter: parent.verticalCenter
              text: Strings.t("header.identifyAll", "Identify all")
              enabled: root.identifyAvailable
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              bordered: true
              onClicked: root.identifyDisplays("")
            }

            Button {
              id: keyboardHelpButton
              anchors.verticalCenter: parent.verticalCenter
              text: Strings.t("header.keys", "Keys")
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              implicitHeight: identifyAllButton.implicitHeight
              onClicked: root.keyboardHelpOpen = true
            }

            Button {
              id: openTuiButton
              visible: !root.workspaceOnly
              anchors.verticalCenter: parent.verticalCenter
              text: "TUI"
              implicitHeight: identifyAllButton.implicitHeight
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.launchTui()
            }

            Button {
              id: compactButton
              anchors.verticalCenter: parent.verticalCenter
              text: root.workspaceOnly ? Strings.t("action.close", "Close") : Strings.t("header.compact", "Compact")
              implicitHeight: identifyAllButton.implicitHeight
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: { if (root.workspaceOnly) root.close(); else root.expanded = false }
            }
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)
          }
        }

        BorderSurface {
          id: previewBanner
          visible: root.previewTransaction !== ""
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: editorNav.bottom
          anchors.topMargin: Style.space(8)
          height: Style.space(58)
          color: Style.selectedFillFor(root.foreground, Commons.Color.accent)
          borderSpec: Border.controlSpec("selected", root.foreground, Commons.Color.accent)
          radius: Style.cornerRadius

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(12)
            spacing: Style.space(10)

            Column {
              width: parent.width - keepExpandedPreview.width - revertExpandedPreview.width - parent.spacing * 2
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(1)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: Strings.t("preview.keepLayoutTitle", "Keep this layout?")
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: Strings.tn("preview.secondsBeforeReturn", root.previewSeconds, "%1 second before the previous layout returns", "%1 seconds before the previous layout returns")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            Button {
              id: revertExpandedPreview
              anchors.verticalCenter: parent.verticalCenter
              text: Strings.t("action.revert", "Revert")
              bordered: true
              enabled: !root.previewPending
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.revertPreview()
            }

            Button {
              id: keepExpandedPreview
              anchors.verticalCenter: parent.verticalCenter
              text: root.previewKind === "draft" ? Strings.t("action.keepAndSave", "Keep & save") : Strings.t("action.keep", "Keep")
              selected: true
              bordered: true
              enabled: !root.previewPending
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.keepPreview()
            }
          }
        }

        Item {
          id: editorBody
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: previewBanner.visible ? previewBanner.bottom : editorNav.bottom
          anchors.bottom: editorFooter.top
          anchors.topMargin: Style.space(10)
          anchors.bottomMargin: Style.space(10)

          Item {
            visible: root.activePage === "layout"
            anchors.fill: parent

            EditorPane {
              id: layoutPane
              anchors.left: parent.left
              anchors.top: parent.top
              // Not panelLayout: its height inputs depend on this pane's width.
              width: parent.width - Model.layoutInspectorSpan(root.sizingUnit)
              // The stage takes what the hardware facts leave; the panel height
              // itself comes from Model.expandedPanelLayout.
              height: Math.max(Style.space(160), parent.height - inspectorPane.height - Style.space(10))
              title: ""
              meta: ""
              active: root.keyboardLayoutPane === "canvas"
              foreground: root.foreground
              dim: root.dim
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

              DisplayCanvas {
                id: layoutCanvas
                anchors.fill: parent
                chipTravelEnabled: root.opened
                reducedMotion: root.reducedMotion
                resizing: root.panelResizing
                focusOutline: root.keyboardLayoutPane === "canvas" && root.arrangeable
                profile: root.draftProfile
                editorDisplays: root.editorDocument.displays
                notes: root.displayNotes
                workspacePlan: root.workspacePlan
                emphasis: "layout"
                selectedKey: root.selectedOutputKey
                interactive: false
                selectable: root.editorReady
                movable: root.rotatable && root.arrangeable
                rotatable: root.rotatable
                detailed: true
                framed: true
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                headerHeight: root.displayMode.available ? layoutDisplayMode.implicitHeight + Style.space(14) : 0
                onOutputSelected: function(key) { root.selectedOutputKey = key }
                onOutputMoved: function(key, x, y, snapDistance) {
                  root.editOutput({ x: x, y: y, snap_distance: snapDistance }, key)
                }
                onOutputContextRequested: function(key, item, x, y) { root.openRotateMenu(key, item, x, y) }

                DisplayModeSwitch {
                  id: layoutDisplayMode
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.margins: Style.space(7)
                  visible: root.displayMode.available
                  enabled: root.displayModeEnabled
                  value: root.displayMode.mode
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onChanged: function(value) { root.setDisplayMode(value) }
                }
              }
            }

            // Hardware facts describe the screen pictured above them, and stay
            // apart from the editable controls in the right column.
            MonitorInfo {
              id: inspectorPane
              anchors.left: layoutPane.left
              anchors.right: layoutPane.right
              anchors.bottom: parent.bottom
              height: implicitHeight
              columns: width >= Style.space(520) ? 2 : 1
              output: root.selectedOutput
              metadata: root.selectedOutputMetadata
              foreground: root.foreground
              dim: root.dim
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              canIdentify: root.identifyAvailable && !!root.selectedOutput
              onIdentifyRequested: root.identifyDisplays(root.selectedOutputKey)
            }

            Rectangle {
              anchors.left: layoutPane.right
              anchors.leftMargin: Style.space(12)
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: 1
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.14)
            }

            Column {
              anchors.left: layoutPane.right
              anchors.leftMargin: root.panelLayout.columnGap
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              spacing: Style.space(16)

              EditorPane {
                width: parent.width
                height: parent.height
                active: root.keyboardLayoutPane !== "canvas"
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily

                ButtonGroup {
                  id: inspectorTabs
                  anchors.left: parent.left
                  anchors.top: parent.top
                  options: root.inspectorOptions
                  value: root.inspectorPage
                  foreground: root.foreground
                  background: root.bar ? root.bar.background : Commons.Color.background
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  onChanged: function(value) {
                    root.inspectorPage = value
                    root.keyboardLayoutPane = value
                  }
                }

                InspectorViewport {
                  id: inspectorViewport
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: inspectorTabs.bottom
                  anchors.bottom: parent.bottom
                  anchors.topMargin: Style.space(8)
                  scrollBarGap: Style.space(4)
                  formHeight: root.inspectorPage === "display"
                    ? displayControls.implicitHeight : colorControls.implicitHeight
                  property string page: root.inspectorPage
                  onPageChanged: contentY = 0
                  currentField: root.keyboardLayoutPane === root.inspectorPage
                    ? [displayEnabledToggle, modeDropdown, scaleField, bitdepthField,
                       colorManagementDropdown, vrrField, rotationField, positionXField,
                       positionYField, mirrorDropdown, sdrBrightnessField, sdrSaturationField,
                       sdrMinLuminanceField, sdrMaxLuminanceField, sdrCurveField,
                       minLuminanceField, maxLuminanceField, maxAvgLuminanceField,
                       forceWideField, forceHdrField, iccProfileInput, placementField, flippedToggle,
                       refreshField, rotationLockToggle, calibrateButton,
                       displayAdvancedRow, colorAdvancedRow][root.keyboardInspectorField]
                    : null

                  Column {
                    id: displayControls
                    visible: root.inspectorPage === "display"
                    width: parent.width
                    spacing: Style.space(9)

                    Item {
                      width: parent.width
                      height: displayEnabledToggle.height

                      Toggle {
                        id: displayEnabledToggle
                        anchors.left: parent.left
                        anchors.right: enabledResetAction.visible ? enabledResetAction.left : parent.right
                        anchors.rightMargin: enabledResetAction.visible ? Style.spacing.xxs : 0
                        label: Strings.t("field.enabled", "Enabled")
                        description: checked ? "" : Strings.t("field.savedOff", "Saved as off")
                        checked: root.selectedOutput ? root.selectedOutput.enabled !== false : false
                        enabled: root.managedChecked && !!root.selectedOutput && !root.editPending
                          && (checked ? Model.enabledOutputCount(root.draftProfile) > 1 : true)
                        opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                        hasCursor: root.inspectorHasCursor(0)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.editOutput({ enabled: !checked })
                      }

                      PanelActionButton {
                        id: enabledResetAction
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.outputFieldChanged("enabled")
                        enabled: displayEnabledToggle.enabled
                        iconText: "󰑐"
                        tooltipText: root.outputFieldResetTooltip("reset.enabled", "Reset enabled state to the value saved in %1")
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        focusable: true
                        onClicked: root.resetOutputField("enabled")
                      }
                    }

                    Grid {
                      width: parent.width
                      columns: 2
                      spacing: Style.space(8)
                      enabled: root.managedChecked
                      opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                      readonly property real cellWidth: Model.gridCellWidth(width, spacing, 2)

                      // Mode is edited as Resolution plus Refresh, as in the TUI and
                      // Omarchy's Display panel; both send the one stored mode.
                      PanelDropdown {
                        id: modeDropdown
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        label: Strings.t("field.resolution", "RESOLUTION")
                        options: Model.resolutionOptions(root.selectedDisplayModes)
                        value: root.selectedOutput ? Model.modeResolution(Model.outputMode(root.selectedOutput)) : ""
                        enabled: !!root.selectedOutput && !root.editPending
                        hasCursor: root.inspectorHasCursor(1)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("mode")
                        resetTooltip: root.outputFieldResetTooltip("reset.mode", "Reset display mode to the value saved in %1")
                        onChanged: function(value) {
                          var mode = Model.modeForResolution(root.selectedDisplayModes, value,
                            root.selectedOutput ? Number(root.selectedOutput.refresh || 0) : 0)
                          if (mode !== "") root.editOutput({ mode: mode })
                        }
                        onResetRequested: root.resetOutputField("mode")
                      }

                      PanelDropdown {
                        id: refreshField
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        label: Strings.t("field.refresh", "REFRESH")
                        options: root.selectedRefreshOptions
                        value: root.selectedOutput ? Model.outputMode(root.selectedOutput) : ""
                        enabled: !!root.selectedOutput && !root.editPending && root.selectedRefreshOptions.length > 1
                        hasCursor: root.inspectorHasCursor(23)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onChanged: function(value) { root.editOutput({ mode: value }) }
                      }

                      // Presets lead the list; the rest of the sharp scales follow.
                      ScaleField {
                        id: scaleField
                        width: parent.cellWidth
                        enabled: root.managedChecked && !!root.selectedOutput && !root.editPending
                        opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                        readonly property var row: Model.scaleRow(root.editorDocument.displays, root.selectedOutputKey,
                          root.selectedOutput ? root.selectedOutput.scale : 1, root.selectedScaleInfo)
                        options: row.options
                        sharp: row.sharp
                        triggerText: row.triggerText
                        detail: row.detail
                        modeWidth: root.selectedOutput ? Number(root.selectedOutput.width || 0) : 0
                        modeHeight: root.selectedOutput ? Number(root.selectedOutput.height || 0) : 0
                        urgent: root.urgent
                        customAvailable: row.supported
                        infos: root.scaleInfos
                        value: root.selectedOutput ? Model.formatScale(root.selectedOutput.scale) : "1"
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        hasCursor: root.inspectorHasCursor(2)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("scale")
                        resetTooltip: root.outputFieldResetTooltip("reset.scale", "Reset display scale to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ scale: Number(value) }) }
                        onCustomClosed: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                        // Go snaps a Blurry typed scale to the closest sharp one.
                        onCustomApplied: function(value) { root.editOutput({ scale: value, snap_scale: true }) }
                        onInfoNeeded: function(value) { root.requestScaleInfo(modeWidth, modeHeight, value) }
                        onResetRequested: root.resetOutputField("scale")
                      }

                      PanelDropdown {
                        id: vrrField
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        enabled: !!root.selectedOutput && !root.editPending
                        label: "VRR"
                        options: Model.optionsWithCurrent(root.vrrOptions,
                          root.selectedOutput ? String(root.selectedOutput.vrr || 0) : "0")
                        value: root.selectedOutput ? String(root.selectedOutput.vrr || 0) : "0"
                        hasCursor: root.inspectorHasCursor(5)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("vrr")
                        resetTooltip: root.outputFieldResetTooltip("reset.vrr", "Reset VRR mode to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ vrr: Number(value) }) }
                        onResetRequested: root.resetOutputField("vrr")
                      }

                      // One Hyprland transform, edited as this rotation plus Flipped in Advanced.
                      PanelDropdown {
                        id: rotationField
                        readonly property int transformValue: root.selectedOutput ? Number(root.selectedOutput.transform || 0) : 0
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        enabled: !!root.selectedOutput && !root.editPending && Model.transformKnown(transformValue)
                        label: Strings.t("field.rotation", "ROTATION")
                        triggerText: Model.transformKnown(transformValue) ? "" : "transform " + transformValue
                        options: Model.rotationFieldOptions(root.selectedRotationAutoSupported)
                        value: Model.rotationFieldValue(root.selectedOutput)
                        hasCursor: root.inspectorHasCursor(6)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("transform") || root.outputFieldChanged("rotation_auto")
                        resetTooltip: root.outputFieldResetTooltip("rotation")
                        onChanged: function(value) { root.editOutput(Model.rotationEdit(root.selectedOutput, value)) }
                        onResetRequested: root.resetRotation()
                      }

                      PanelDropdown {
                        id: mirrorDropdown
                        visible: root.arrangeable
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        label: Strings.t("field.mirror", "MIRROR")
                        options: Model.mirrorOptions(root.draftProfile, root.selectedOutputKey)
                        value: root.selectedOutput ? String(root.selectedOutput.mirror_of || "") : ""
                        enabled: root.managedChecked && !!root.selectedOutput && !root.editPending
                        hasCursor: root.inspectorHasCursor(9)
                        opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("mirror_of")
                        resetTooltip: root.outputFieldResetTooltip("reset.mirror", "Reset mirror target to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ mirror_of: value }) }
                        onResetRequested: root.resetOutputField("mirror_of")
                      }
                    }

                    // Live state, not a draft edit, and frequent on convertibles, so it
                    // stays out of Advanced. It carries Rotation's detail.
                    Toggle {
                      id: rotationLockToggle
                      visible: root.selectedRotationAuto
                      width: parent.width
                      label: Strings.t("field.rotationLock", "Lock")
                      description: Model.rotationDetail(root.selectedOutput, root.rotation)
                      checked: !!root.rotation && root.rotation.locked === true
                      enabled: !root.rotationLockPending
                      hasCursor: root.inspectorHasCursor(24)
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      onClicked: root.setRotationLock(!checked)
                    }

                    Button {
                      id: calibrateButton
                      visible: root.rotationCalibrationAvailable
                      enabled: !root.rotationLockPending
                      text: Strings.t("action.calibrate", "Calibrate")
                      tooltipText: Strings.t("rotation.calibrateHint", "Hold the device upright first")
                      bordered: true
                      focusable: true
                      hasCursor: root.inspectorHasCursor(25)
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      onClicked: root.calibrateRotation()
                    }

                    InspectorAdvancedRow {
                      id: displayAdvancedRow
                      visible: root.displayKeyboardFields.indexOf(26) >= 0
                      width: parent.width
                      open: root.displayAdvancedOpen
                      summary: root.selectedOutput && !root.selectedRotationAuto && Model.transformFlipped(Number(root.selectedOutput.transform || 0))
                        ? Strings.t("field.rotationFlipped", "Flipped") : ""
                      changed: root.outputFieldChanged("x") || root.outputFieldChanged("y")
                      hasCursor: root.inspectorHasCursor(26)
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      onToggled: root.toggleAdvanced()
                    }

                    Column {
                      id: displayAdvanced
                      visible: root.displayAdvancedOpen && displayAdvancedRow.visible
                      width: parent.width
                      spacing: Style.space(9)

                      Toggle {
                        id: flippedToggle
                        readonly property int transformValue: rotationField.transformValue
                        visible: !root.selectedRotationAuto
                        width: parent.width
                        // A one-line setting, the height of the fields around it.
                        height: Style.spacing.controlHeight
                        titleSize: Style.font.body
                        label: Strings.t("field.rotationFlipped", "Flipped")
                        checked: Model.transformFlipped(transformValue)
                        enabled: root.managedChecked && !!root.selectedOutput && !root.editPending && Model.transformKnown(transformValue)
                        hasCursor: root.inspectorHasCursor(22)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.editOutput({ transform: Model.transformWith(transformValue, null, !checked) })
                      }

                      Grid {
                        visible: root.arrangeable
                        width: parent.width
                        columns: 2
                        spacing: Style.space(8)
                        enabled: root.managedChecked
                        opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                        readonly property real cellWidth: Model.gridCellWidth(width, spacing, 2)
  
                        CoordinateField {
                          id: positionXField
                          width: parent.cellWidth
                          label: Strings.t("field.positionX", "POSITION X (px)")
                          value: root.selectedOutput ? Number(root.selectedOutput.x || 0) : 0
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(7)
                          foreground: root.foreground
                          fontFamily: root.fontFamily
                          resetVisible: root.outputFieldChanged("x")
                          resetTooltip: root.outputFieldResetTooltip("reset.positionX", "Reset horizontal position to the value saved in %1")
                          onModified: function(value) {
                            var returnToKeyboard = positionXField.input.activeFocus
                            root.editOutput({ x: value })
                            if (returnToKeyboard) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                          }
                          onResetRequested: root.resetOutputField("x")
                        }
  
                        CoordinateField {
                          id: positionYField
                          width: parent.cellWidth
                          label: Strings.t("field.positionY", "POSITION Y (px)")
                          value: root.selectedOutput ? Number(root.selectedOutput.y || 0) : 0
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(8)
                          foreground: root.foreground
                          fontFamily: root.fontFamily
                          resetVisible: root.outputFieldChanged("y")
                          resetTooltip: root.outputFieldResetTooltip("reset.positionY", "Reset vertical position to the value saved in %1")
                          onModified: function(value) {
                            var returnToKeyboard = positionYField.input.activeFocus
                            root.editOutput({ y: value })
                            if (returnToKeyboard) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                          }
                          onResetRequested: root.resetOutputField("y")
                        }
                      }
  

                      // Pointer twin of Alt+arrow snapping: same engine, same result,
                      // and the exact X/Y above update to show where it landed.
                      PanelDropdown {
                        id: placementField
                        readonly property string anchorName: Model.snapAnchorName(root.draftProfile, root.selectedOutputKey)
                        visible: anchorName !== "" && root.arrangeable
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.width
                        enabled: root.managedChecked && !!root.selectedOutput && !root.editPending
                        opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity
                        label: Strings.t("field.placeBeside", "PLACE BESIDE")
                        detail: anchorName
                        tooltipText: Strings.t("field.placeBesideHint", "Snap next to the nearest display, centred on it")
                        triggerText: Strings.t("field.chooseSide", "Choose side")
                        options: Model.placementOptions()
                        hasCursor: root.inspectorHasCursor(21)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onChanged: function(value) { root.snapSelectedOutput(value) }
                      }
                    }
                  }

                  Column {
                    id: colorControls
                    visible: root.inspectorPage === "color"
                    width: parent.width
                    spacing: Style.space(8)
                    enabled: root.managedChecked
                    opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

                    Grid {
                      width: parent.width
                      columns: 2
                      spacing: Style.space(7)
                      readonly property real cellWidth: Model.gridCellWidth(width, spacing, 2)

                      SegmentedField {
                        id: bitdepthField
                        width: parent.cellWidth
                        enabled: !!root.selectedOutput && !root.editPending
                        label: Strings.t("field.colorDepth", "COLOR DEPTH (BPC)")
                        tooltipText: Strings.t("field.colorDepthHint", "Bits per color component.")
                        options: Model.optionsWithCurrent(root.bitdepthOptions, root.selectedOutput ? String(root.selectedOutput.bitdepth || 8) : "8")
                        value: root.selectedOutput ? String(root.selectedOutput.bitdepth || 8) : "8"
                        hasCursor: root.inspectorHasCursor(3)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("bitdepth")
                        resetTooltip: root.outputFieldResetTooltip("reset.colorDepth", "Reset color depth to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ bitdepth: Number(value) }) }
                        onResetRequested: root.resetOutputField("bitdepth")
                      }

                      PanelDropdown {
                        id: colorManagementDropdown
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.cellWidth
                        label: Strings.t("field.colorSpace", "COLOR SPACE / EOTF")
                        tooltipText: Strings.t("field.colorSpaceHint", "Color space and electro-optical transfer function.")
                        options: root.colorManagementOptions
                        value: root.selectedOutput && String(root.selectedOutput.cm || "") !== ""
                          ? String(root.selectedOutput.cm) : "srgb"
                        enabled: !!root.selectedOutput && !root.editPending
                        hasCursor: root.inspectorHasCursor(4)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("cm")
                        resetTooltip: root.outputFieldResetTooltip("reset.colorSpace", "Reset color space and EOTF to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ cm: value }) }
                        onResetRequested: root.resetOutputField("cm")
                      }
                    }

                    InspectorAdvancedRow {
                      id: colorAdvancedRow
                      width: parent.width
                      open: root.colorAdvancedOpen
                      summary: Model.colorAdvancedSummary(root.selectedOutput)
                      changed: ["sdr_brightness", "sdr_saturation", "sdr_min_luminance", "sdr_max_luminance", "sdr_eotf",
                        "min_luminance", "max_luminance", "max_avg_luminance", "supports_wide_color", "supports_hdr", "icc"]
                        .some(function(field) { return root.outputFieldChanged(field) })
                      hasCursor: root.inspectorHasCursor(27)
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      onToggled: root.toggleAdvanced()
                    }

                    Column {
                      id: colorAdvanced
                      visible: root.colorAdvancedOpen
                      width: parent.width
                      spacing: Style.space(8)

                      Grid {
                        width: parent.width
                        columns: 2
                        spacing: Style.space(7)
                        readonly property real cellWidth: Model.gridCellWidth(width, spacing, 2)

                        DecimalField {
                          id: sdrBrightnessField
                          width: parent.cellWidth
                          label: Strings.t("field.sdrLuminance", "SDR LUMINANCE SCALE")
                          value: root.selectedOutput ? Number(root.selectedOutput.sdr_brightness || 1) : 1
                          decimals: 2
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(10)
                          resetVisible: root.outputFieldChanged("sdr_brightness")
                          resetTooltip: root.outputFieldResetTooltip("reset.sdrLuminance", "Reset SDR luminance scale to the value saved in %1")
                          onModified: function(value) { root.editOutput({ sdr_brightness: value }) }
                          onResetRequested: root.resetOutputField("sdr_brightness")
                        }

                        DecimalField {
                          id: sdrSaturationField
                          width: parent.cellWidth
                          label: Strings.t("field.sdrSaturation", "SDR SATURATION SCALE")
                          value: root.selectedOutput ? Number(root.selectedOutput.sdr_saturation || 1) : 1
                          decimals: 2
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(11)
                          resetVisible: root.outputFieldChanged("sdr_saturation")
                          resetTooltip: root.outputFieldResetTooltip("reset.sdrSaturation", "Reset SDR saturation scale to the value saved in %1")
                          onModified: function(value) { root.editOutput({ sdr_saturation: value }) }
                          onResetRequested: root.resetOutputField("sdr_saturation")
                        }

                        DecimalField {
                          id: sdrMinLuminanceField
                          width: parent.cellWidth
                          label: Strings.t("field.sdrBlack", "SDR BLACK LEVEL (cd/m²)")
                          value: root.selectedOutput ? Number(root.selectedOutput.sdr_min_luminance || 0) : 0
                          decimals: 3
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(12)
                          resetVisible: root.outputFieldChanged("sdr_min_luminance")
                          resetTooltip: root.outputFieldResetTooltip("reset.sdrBlack", "Reset SDR black level to the value saved in %1")
                          onModified: function(value) { root.editOutput({ sdr_min_luminance: value }) }
                          onResetRequested: root.resetOutputField("sdr_min_luminance")
                        }

                        DecimalField {
                          id: sdrMaxLuminanceField
                          width: parent.cellWidth
                          label: Strings.t("field.sdrWhite", "SDR WHITE LEVEL (cd/m²)")
                          value: root.selectedOutput ? Number(root.selectedOutput.sdr_max_luminance || 0) : 0
                          decimals: 0
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(13)
                          resetVisible: root.outputFieldChanged("sdr_max_luminance")
                          resetTooltip: root.outputFieldResetTooltip("reset.sdrWhite", "Reset SDR white level to the value saved in %1")
                          onModified: function(value) { root.editOutput({ sdr_max_luminance: Math.round(value) }) }
                          onResetRequested: root.resetOutputField("sdr_max_luminance")
                        }
                      }

                      PanelDropdown {
                        id: sdrCurveField
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.width
                        enabled: !!root.selectedOutput && !root.editPending
                        label: "SDR EOTF"
                        tooltipText: Strings.t("field.sdrEotfHint", "SDR electro-optical transfer function.")
                        options: Model.optionsWithCurrent(root.sdrEotfOptions, root.selectedOutput && String(root.selectedOutput.sdr_eotf || "") !== "" ? String(root.selectedOutput.sdr_eotf) : "default")
                        value: root.selectedOutput && String(root.selectedOutput.sdr_eotf || "") !== "" ? String(root.selectedOutput.sdr_eotf) : "default"
                        hasCursor: root.inspectorHasCursor(14)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("sdr_eotf")
                        resetTooltip: root.outputFieldResetTooltip("reset.sdrEotf", "Reset SDR EOTF to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ sdr_eotf: value }) }
                        onResetRequested: root.resetOutputField("sdr_eotf")
                      }

                      Grid {
                        width: parent.width
                        columns: 2
                        spacing: Style.space(7)
                        readonly property real cellWidth: Model.gridCellWidth(width, spacing, 2)

                        DecimalField {
                          id: minLuminanceField
                          width: parent.cellWidth
                          label: Strings.t("field.displayBlack", "DISPLAY BLACK (cd/m²)")
                          tooltipText: Strings.t("field.luminanceHint", "All display luminance values at 0: use EDID.")
                          value: root.selectedOutput ? Number(root.selectedOutput.min_luminance || 0) : 0
                          decimals: 3
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(15)
                          resetVisible: root.outputFieldChanged("min_luminance")
                          resetTooltip: root.outputFieldResetTooltip("reset.displayBlack", "Reset display black level to the value saved in %1")
                          onModified: function(value) { root.editOutput({ min_luminance: value }) }
                          onResetRequested: root.resetOutputField("min_luminance")
                        }

                        DecimalField {
                          id: maxLuminanceField
                          width: parent.cellWidth
                          label: Strings.t("field.displayPeak", "DISPLAY PEAK (cd/m²)")
                          tooltipText: Strings.t("field.luminanceHint", "All display luminance values at 0: use EDID.")
                          value: root.selectedOutput ? Number(root.selectedOutput.max_luminance || 0) : 0
                          decimals: 0
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(16)
                          resetVisible: root.outputFieldChanged("max_luminance")
                          resetTooltip: root.outputFieldResetTooltip("reset.displayPeak", "Reset display peak luminance to the value saved in %1")
                          onModified: function(value) { root.editOutput({ max_luminance: Math.round(value) }) }
                          onResetRequested: root.resetOutputField("max_luminance")
                        }

                        DecimalField {
                          id: maxAvgLuminanceField
                          width: parent.cellWidth
                          label: Strings.t("field.frameAverage", "MAX FRAME-AVERAGE (cd/m²)")
                          tooltipText: Strings.t("field.luminanceHint", "All display luminance values at 0: use EDID.")
                          value: root.selectedOutput ? Number(root.selectedOutput.max_avg_luminance || 0) : 0
                          decimals: 0
                          enabled: !!root.selectedOutput && !root.editPending
                          hasCursor: root.inspectorHasCursor(17)
                          resetVisible: root.outputFieldChanged("max_avg_luminance")
                          resetTooltip: root.outputFieldResetTooltip("reset.frameAverage", "Reset maximum frame-average luminance to the value saved in %1")
                          onModified: function(value) { root.editOutput({ max_avg_luminance: Math.round(value) }) }
                          onResetRequested: root.resetOutputField("max_avg_luminance")
                        }
                      }

                      PanelDropdown {
                        id: forceWideField
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.width
                        enabled: !!root.selectedOutput && !root.editPending
                        label: Strings.t("field.wcg", "WCG CAPABILITY")
                        tooltipText: Strings.t("field.wcgHint", "Override wide color gamut support.")
                        options: Model.optionsWithCurrent(root.triStateOptions, root.selectedOutput ? String(root.selectedOutput.supports_wide_color || 0) : "0")
                        value: root.selectedOutput ? String(root.selectedOutput.supports_wide_color || 0) : "0"
                        hasCursor: root.inspectorHasCursor(18)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("supports_wide_color")
                        resetTooltip: root.outputFieldResetTooltip("reset.wcg", "Reset wide-color-gamut capability to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ supports_wide_color: Number(value) }) }
                        onResetRequested: root.resetOutputField("supports_wide_color")
                      }

                      PanelDropdown {
                        id: forceHdrField
                        popupParent: keyCatcher
                        ownerOpen: root.opened && root.expanded && !inspectorViewport.moving && !root.editorPreviewBlocked
                        width: parent.width
                        enabled: !!root.selectedOutput && !root.editPending
                        label: Strings.t("field.hdr", "HDR CAPABILITY")
                        options: Model.optionsWithCurrent(root.triStateOptions, root.selectedOutput ? String(root.selectedOutput.supports_hdr || 0) : "0")
                        value: root.selectedOutput ? String(root.selectedOutput.supports_hdr || 0) : "0"
                        hasCursor: root.inspectorHasCursor(19)
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        resetVisible: root.outputFieldChanged("supports_hdr")
                        resetTooltip: root.outputFieldResetTooltip("reset.hdr", "Reset HDR capability to the value saved in %1")
                        onChanged: function(value) { root.editOutput({ supports_hdr: Number(value) }) }
                        onResetRequested: root.resetOutputField("supports_hdr")
                      }

                      Column {
                        width: parent.width
                        spacing: Style.space(4)

                        PanelSectionHeader {
                          text: Strings.t("field.icc", "ICC DEVICE PROFILE")
                          foreground: root.foreground
                          fontFamily: root.fontFamily
                        }

                        Item {
                          width: parent.width
                          height: iccProfileInput.height

                          KeyField {
                            id: iccProfileInput
                            anchors.left: parent.left
                            anchors.right: iccResetAction.visible ? iccResetAction.left : parent.right
                            anchors.rightMargin: iccResetAction.visible ? Style.spacing.xxs : 0
                            text: root.selectedOutput ? String(root.selectedOutput.icc || "") : ""
                            placeholderText: Strings.t("field.iccPlaceholder", "None. Enter an absolute ICC profile path")
                            enabled: !!root.selectedOutput && !root.editPending
                            hasCursor: root.inspectorHasCursor(20)
                            foreground: root.foreground
                            onEditingFinished: {
                              var returnToKeyboard = activeFocus
                              if (text !== String((root.selectedOutput || {}).icc || ""))
                                root.editOutput({ icc: text })
                              if (returnToKeyboard)
                                Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                            }
                          }

                          PanelActionButton {
                            id: iccResetAction
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.outputFieldChanged("icc")
                            enabled: !!root.selectedOutput && !root.editPending
                            iconText: "󰑐"
                            tooltipText: root.outputFieldResetTooltip("reset.icc", "Reset ICC device profile to the value saved in %1")
                            foreground: root.foreground
                            fontFamily: root.fontFamily
                            fontSize: Style.font.body
                            size: Math.min(iccProfileInput.height, Style.space(24))
                            focusable: true
                            onClicked: root.resetOutputField("icc")
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          Item {
            visible: root.activePage === "profiles"
            anchors.fill: parent
            opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

            EditorPane {
              id: profileListPane
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: root.panelLayout.sideWidth
              title: Strings.t("profile.savedTitle", "Saved Profiles")
              meta: Strings.tn("profile.savedCount", root.savedProfiles.length, "%1 saved", "%1 saved")
              active: true
              foreground: root.foreground
              dim: root.dim
              accent: Commons.Color.accent
              fontFamily: root.fontFamily

              Column {
                id: profileListTop
                width: parent.width
                spacing: Style.space(6)

                Toggle {
                  width: parent.width
                  label: Strings.t("profile.automatic", "Automatically use the best profile")
                  description: Model.automaticSelectionNote(root.profileAutomatic, root.profileModePending,
                    root.activeProfile, root.recommendedProfile)
                  checked: root.profileAutomatic
                  enabled: root.managedChecked && !root.profileModePending
                    && root.previewTransaction === "" && !root.previewPending
                    && Model.automaticSelectionCanToggle(root.profileAutomatic, root.activeProfile, root.recommendedProfile)
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.setProfileAutomatic(!checked)
                }

                PanelSeparator { foreground: root.foreground }

                Row {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(7)
                  width: parent.width - Style.space(46)
                  height: Style.space(22)
                  spacing: Style.space(8)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width - Style.space(84) - parent.spacing
                    text: Strings.t("profile.header", "PROFILE")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: Style.space(84)
                    text: Strings.t("profile.matchHeader", "MATCH")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    horizontalAlignment: Text.AlignRight
                  }
                }

              }

              // Rows scroll once more than a handful exist; the panel height
              // counts only the visible rows (Model.expandedPanelLayout).
              Flickable {
                id: profileRowsView
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: profileListTop.bottom
                anchors.topMargin: Style.space(6)
                anchors.bottom: parent.bottom
                clip: true
                contentHeight: profileRowsColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                function ensureSelectedVisible() {
                  for (var i = 0; i < profileEntries.count; i++) {
                    var row = profileEntries.itemAt(i)
                    if (!row || !row.selected) continue
                    if (row.y < contentY) contentY = row.y
                    else if (row.y + row.height > contentY + height)
                      contentY = Math.max(0, row.y + row.height - height)
                    return
                  }
                }

                Connections {
                  target: root
                  function onSelectedSavedProfileNameChanged() { Qt.callLater(profileRowsView.ensureSelectedVisible) }
                }

                Column {
                  id: profileRowsColumn
                  width: profileRowsView.width
                  spacing: Style.space(6)

                  Repeater {
                    id: profileEntries
                    model: root.document && root.document.profiles instanceof Array ? root.document.profiles : []

                    BorderSurface {
                      id: savedEntry
                      function openActions() { profileActions.openAt(profileMenuButton) }
                      required property var modelData
                      width: parent.width
                      height: Style.space(58)
                      readonly property bool selected: String(modelData.name || "") === root.selectedSavedProfileName
                      readonly property bool current: Model.profileIsCurrent(modelData, root.document)
                      color: selected
                        ? Style.selectedFillFor(root.foreground, Commons.Color.accent)
                        : "transparent"
                      borderSpec: selected ? Border.controlSpec("selected", root.foreground, Commons.Color.accent) : Border.none()
                      radius: Style.cornerRadius

                      Row {
                        anchors.fill: parent
                        anchors.leftMargin: Style.space(7)
                        anchors.rightMargin: Style.space(39)
                        spacing: Style.space(10)

                        // The layout itself identifies a profile faster than its name.
                        DisplayCanvas {
                          id: profileThumb
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(74)
                          height: Style.space(44)
                          profile: Model.savedProfileByName(root.editorDocument, String(savedEntry.modelData.name || "")) || ({ outputs: [] })
                          editorDisplays: root.editorDocument.displays
                          interactive: false
                          detailed: false
                          framed: true
                          dotted: false
                          markDisconnected: true
                          foreground: root.foreground
                          dim: root.dim
                          accent: Commons.Color.accent
                          fontFamily: root.fontFamily
                        }

                        Column {
                          anchors.verticalCenter: parent.verticalCenter
                          width: parent.width - profileThumb.width - profileMatchText.width - parent.spacing * 2
                          spacing: Style.space(2)

                          Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            text: String(savedEntry.modelData.name || Strings.t("common.profile", "Profile"))
                            horizontalAlignment: Text.AlignLeft
                            color: savedEntry.current || savedEntry.selected ? root.foreground : Qt.lighter(root.dim, 1.25)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.body
                            font.bold: true
                            elide: Text.ElideRight
                          }

                          Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            text: savedEntry.current
                              ? Strings.tn("profile.currentDisplays", Number(savedEntry.modelData.output_count || 0), "Current · %1 display", "Current · %1 displays")
                              : (savedEntry.modelData.exact_display_match ? Strings.t("profile.matchesDisplays", "Matches these displays") : Strings.t("profile.otherSetup", "Other setup"))
                            color: root.dim
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                          }
                        }

                        Text {
                          textFormat: Text.PlainText
                          id: profileMatchText
                          width: Style.space(84)
                          horizontalAlignment: Text.AlignRight
                          anchors.verticalCenter: parent.verticalCenter
                          text: Number(modelData.match_score || 0) > 0 ? String(modelData.match_score) : "—"
                          color: modelData.recommended ? Commons.Color.accent : root.dim
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          font.bold: modelData.recommended
                        }
                      }

                      MouseArea {
                        id: profileRowMouse
                        anchors.fill: parent
                        anchors.rightMargin: Style.space(36)
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        enabled: String(parent.modelData.name || "") !== ""
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                          var selected = String(parent.modelData.name || "")
                          root.selectedSavedProfileName = selected
                          if (mouse.button === Qt.RightButton) profileActions.openAt(profileRowMouse, mouse.x, mouse.y)
                        }
                      }
                      Button {
                        id: profileMenuButton
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "⋮"
                        tooltipText: Strings.t("profile.actions", "Profile actions")
                        focusable: true
                        onClicked: {
                          root.selectedSavedProfileName = String(savedEntry.modelData.name || "")
                          profileActions.openAt(profileMenuButton)
                        }
                      }
                    }
                  }
                }
              }
            }

            Rectangle {
              anchors.left: profileListPane.right
              anchors.leftMargin: Style.space(12)
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: 1
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.14)
            }

            Column {
              anchors.left: profileListPane.right
              anchors.leftMargin: root.panelLayout.columnGap
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              spacing: Style.space(10)

              EditorPane {
                id: profileStagePane
                width: parent.width
                height: Math.max(Style.space(140), Math.min(root.profileStageHeight,
                  parent.height - parent.spacing - Style.space(120)))
                title: ""
                meta: ""
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily

                DisplayCanvas {
                  anchors.fill: parent
                  profile: root.selectedSavedProfile || ({ outputs: [] })
                  editorDisplays: root.editorDocument.displays
                  notes: root.displayNotes
                  workspacePlan: root.selectedSavedWorkspacePlan
                  emphasis: "profile"
                  selectedKey: ""
                  interactive: false
                  detailed: true
                  framed: true
                  markDisconnected: true
                  foreground: root.foreground
                  dim: root.dim
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                }
              }
              EditorPane {
                id: profileDetailsPane
                width: parent.width
                height: parent.height - profileStagePane.height - parent.spacing
                title: Strings.t("profile.detailsTitle", "Profile Details")
                meta: root.selectedSavedProfileCurrent ? Strings.t("profile.active", "Active") : ""
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily

                Flickable {
                  anchors.fill: parent
                  contentHeight: profileDetailsContent.implicitHeight
                  clip: true
                  boundsBehavior: Flickable.StopAtBounds
                  Column {
                  id: profileDetailsContent
                  width: parent.width
                  spacing: Style.space(4)

                  InfoRow {
                    label: Strings.t("profile.detailName", "Name")
                    value: root.selectedSavedProfile ? String(root.selectedSavedProfile.name || "—") : "—"
                    valueBold: true
                  }
                  InfoRow {
                    label: Strings.t("profile.detailUpdated", "Updated")
                    value: root.selectedSavedProfile ? Model.profileUpdatedLabel(root.selectedSavedProfile.updated_at) : "—"
                  }
                  InfoRow {
                    label: Strings.t("profile.detailMatch", "Match")
                    value: root.selectedSavedSummary
                      ? Model.profileMatchLabel(root.selectedSavedSummary, root.selectedSavedProfileCurrent) : "—"
                    valueAccent: !!root.selectedSavedSummary
                      && (root.selectedSavedProfileCurrent || root.selectedSavedSummary.recommended)
                  }

                  Repeater {
                    model: root.selectedSavedMatchReasons

                    InfoRow {
                      required property var modelData
                      label: ""
                      value: String(modelData.value || "")
                    }
                  }

                  InfoRow {
                    label: Strings.t("profile.detailDisplays", "Displays")
                    value: root.selectedSavedSummary
                      ? Strings.t("profile.displaysSummary", "%1 · %2",
                          Strings.tn("profile.savedCount", Number(root.selectedSavedSummary.output_count || 0), "%1 saved", "%1 saved"),
                          Strings.tn("profile.connectedCount", Number(root.selectedSavedSummary.connected_outputs || 0), "%1 connected", "%1 connected"))
                      : "—"
                  }

                  Repeater {
                    model: root.selectedSavedHiddenRows

                    InfoRow {
                      required property var modelData
                      label: String(modelData.label || "")
                      value: String(modelData.value || "")
                    }
                  }

                  Repeater {
                    model: root.selectedSavedWorkspaceRows

                    ProfileWorkspaceInfoRow {
                      required property var modelData
                      required property int index
                      label: index === 0 ? Strings.t("workspace.rowLabel", "Workspaces") : ""
                      displayName: String(modelData.name || Strings.t("common.display", "Display"))
                      workspaces: String(modelData.workspaces || "—")
                    }
                  }

                  InfoRow {
                    visible: root.selectedSavedWorkspaceRows.length === 0
                    label: Strings.t("workspace.rowLabel", "Workspaces")
                    value: Strings.t("profile.notManaged", "(not managed)")
                  }

                  Column {
                    width: parent.width
                    spacing: Style.space(4)
                    Text {
                      text: Strings.t("profile.command", "Post-apply command")
                      textFormat: Text.PlainText
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                    }
                    Button {
                      width: parent.width
                      text: ""
                      implicitHeight: commandLabel.implicitHeight + verticalPadding * 2 + Style.normalBorderWidth * 2
                      Text {
                        id: commandLabel
                        anchors.fill: parent
                        anchors.leftMargin: parent.horizontalPadding
                        anchors.rightMargin: parent.horizontalPadding
                        text: root.selectedSavedProfile && String(root.selectedSavedProfile.exec || "").trim() !== ""
                          ? String(root.selectedSavedProfile.exec) : Strings.t("profile.commandNotSet", "Not set")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                      }
                      bordered: true
                      focusable: true
                      leftAlign: true
                      enabled: root.managedChecked && !!root.selectedSavedProfile
                        && !root.editPending && !root.previewPending && root.previewTransaction === ""
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      tooltipText: Strings.t("profile.editCommand", "Edit post-apply command")
                      onClicked: root.beginExecEdit()
                    }
                  }

                  }
                }
              }

            }
          }

          Item {
            visible: root.activePage === "workspaces"
            anchors.fill: parent
            enabled: root.managedChecked
            opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

            EditorPane {
              id: workspaceSettingsPane
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: root.panelLayout.sideWidth
              title: Strings.t("workspace.plannerTitle", "Workspace Planner")
              active: true
              foreground: root.foreground
              dim: root.dim
              accent: Commons.Color.accent
              fontFamily: root.fontFamily

              Column {
                id: workspaceSettingsColumn
                anchors.fill: parent
                spacing: Style.space(12)

                PanelDropdown {
                  id: workspaceStrategyDropdown
                  popupParent: keyCatcher
                  ownerOpen: root.opened && root.expanded
                  width: parent.width
                  label: Strings.t("workspace.strategy", "STRATEGY")
                  options: root.workspaceStrategyOptions
                  value: root.workspaceStrategyChoice
                  enabled: root.editorReady && !root.editPending
                  hasCursor: root.expanded && root.activePage === "workspaces"
                    && root.workspaceKeyboardIndex === 0
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onChanged: function(value) { root.changeWorkspaceStrategy(value) }
                }

                // Off keeps the stored plan but none of it applies, so its
                // values are shown as inert placeholders rather than controls.
                InfoRow {
                  id: workspaceCountOffRow
                  visible: root.workspacesOff
                  width: parent.width
                  label: Strings.t("workspace.rowLabel", "Workspaces")
                  value: "—"
                }

                InfoRow {
                  id: workspacePersistenceOffRow
                  visible: root.workspacesOff
                  width: parent.width
                  label: Strings.t("workspace.persistenceHeader", "Persistence")
                  value: "—"
                }

                // Per display counts each display's workspaces, 1-10, whoever
                // runs them; the blocks stay ten wide.
                Row {
                  id: workspaceCountPerDisplayRow
                  visible: root.workspacePerDisplay
                  width: parent.width
                  spacing: Style.space(10)

                  NumberStepper {
                    id: workspaceSlotsField
                    width: (parent.width - parent.spacing) / 2
                    fieldWidth: width
                    label: Strings.t("workspace.countHeader", "WORKSPACES")
                    from: 1
                    to: root.workspaceSlotsMaximum
                    value: Model.workspaceSlotsPerDisplay((root.draftProfile || {}).workspaces)
                    enabled: !root.editPending
                    hasCursor: root.expanded && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === 1
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onModified: function(value) {
                      var returnToKeyboard = workspaceSlotsField.field.activeFocus
                      if (!root.editPending) root.setWorkspaceSlots(value)
                      if (returnToKeyboard)
                        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                    }
                  }

                  Text {
                    anchors.bottom: parent.bottom
                    height: workspaceSlotsField.field.height
                    width: (parent.width - parent.spacing) / 2
                    verticalAlignment: Text.AlignVCenter
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: Strings.t("workspace.perDisplayCount", "%1 per display",
                      workspaceSlotsField.value)
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }
                }

                Row {
                  visible: !root.workspacesOff && !root.workspacePerDisplay
                  width: parent.width
                  spacing: Style.space(10)

                  NumberStepper {
                    id: workspaceCountField
                    width: root.workspaceGroupSizeApplicable
                      ? (parent.width - parent.spacing) / 2 : parent.width
                    fieldWidth: width
                    label: Strings.t("workspace.countHeader", "WORKSPACES")
                    from: 1
                    to: root.workspaceValueMaximum
                    value: String(((root.draftProfile || {}).workspaces || {}).strategy || "") === "manual"
                      ? Model.manualWorkspaceCount((root.draftProfile || {}).workspaces || {})
                      : Number(((root.draftProfile || {}).workspaces || {}).max_workspaces || 9)
                    enabled: !root.editPending
                    hasCursor: root.expanded && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === 1
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onModified: function(value) {
                      var returnToKeyboard = workspaceCountField.field.activeFocus
                      if (!root.editPending) root.setWorkspaceCount(value)
                      if (returnToKeyboard)
                        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                    }
                  }

                  NumberStepper {
                    id: workspaceGroupSizeField
                    visible: root.workspaceGroupSizeApplicable
                    width: (parent.width - parent.spacing) / 2
                    fieldWidth: width
                    label: Strings.t("workspace.groupSize", "GROUP SIZE")
                    from: 1
                    to: root.workspaceValueMaximum
                    value: Number(((root.draftProfile || {}).workspaces || {}).group_size || 3)
                    enabled: !root.editPending
                      && String(((root.draftProfile || {}).workspaces || {}).strategy || "") === "sequential"
                    hasCursor: root.expanded && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === 2
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onModified: function(value) {
                      root.editWorkspaces({ group_size: value })
                      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                    }
                  }

                }

                InfoRow {
                  id: workspacePersistenceDelegatedRow
                  visible: root.workspacePerDisplayDelegated
                  width: parent.width
                  label: Strings.t("workspace.persistenceHeader", "Persistence")
                  value: Strings.t("workspace.setByOmarchy", "Set by Omarchy")
                }

                PanelDropdown {
                  id: workspacePersistenceDropdown
                  visible: !root.workspacesOff && !root.workspacePerDisplayDelegated
                  popupParent: keyCatcher
                  ownerOpen: root.opened && root.expanded
                  width: parent.width
                  label: Strings.t("workspace.persistence", "PERSISTENCE")
                  options: root.editorDocument.workspace_persistence_supported !== true
                    ? [{ value: "unavailable", label: Strings.t("workspace.requiresNewerDaemon", "Requires newer daemon") }]
                    : root.workspaceStrategy === "manual"
                      ? [{ value: "custom", label: Strings.t("workspace.persistenceCustom", "Custom (per rule)") }]
                      : [{ value: "first", label: Strings.t("workspace.persistenceFirst", "First per display") }, { value: "all", label: Strings.t("workspace.persistenceAll", "All assigned") }]
                  value: root.editorDocument.workspace_persistence_supported !== true ? "unavailable"
                    : root.workspaceStrategy === "manual" ? "custom"
                    : (((root.draftProfile || {}).workspaces || {}).persist_all ? "all" : "first")
                  enabled: root.editorReady && !root.editPending
                    && root.editorDocument.workspace_persistence_supported === true && root.workspaceStrategy !== "manual"
                  hasCursor: root.expanded && root.activePage === "workspaces"
                    && root.workspaceKeyboardIndex === root.workspacePersistenceKeyboardIndex
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onChanged: function(value) { root.editWorkspaces({ persist_all: value === "all" }) }
                }

                PanelSeparator { visible: !root.workspacesOff; foreground: root.foreground }

                PanelSectionHeader {
                  visible: !root.workspacesOff && !root.workspacePerDisplayDelegated
                  text: String(((root.draftProfile || {}).workspaces || {}).strategy || "") === "manual"
                    ? Strings.t("workspace.assignHeader", "WORKSPACE → DISPLAY") : Strings.t("workspace.orderHeader", "MONITOR ORDER")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                }

                // Omarchy numbers its displays itself, laptop screen first, and
                // keeps each one's block wherever it is plugged in.
                Text {
                  visible: root.workspacePerDisplayDelegated
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.WordWrap
                  text: Strings.t("workspace.perDisplayOmarchy",
                    "Omarchy gives each display its own workspaces and picks its block, laptop screen first. The plan shows each display's numbers, then in parentheses the ones window rules use.")
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Repeater {
                  model: root.workspacesOff || root.workspacePerDisplayDelegated
                    || String(((root.draftProfile || {}).workspaces || {}).strategy || "") === "manual"
                    ? [] : (((root.draftProfile || {}).workspaces || {}).monitor_order || [])

                  BorderSurface {
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: Style.space(42)
                    readonly property bool hasKeyboardCursor: root.expanded
                      && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === root.workspaceListKeyboardStart + index
                    color: hasKeyboardCursor
                      ? Style.selectedFillFor(root.foreground, Commons.Color.accent)
                      : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.025)
                    borderSpec: Border.controlSpec(hasKeyboardCursor ? "focus" : "normal",
                      root.foreground, Commons.Color.accent)
                    radius: Style.cornerRadius

                    Row {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(10)
                      anchors.rightMargin: Style.space(6)
                      spacing: Style.space(6)

                      Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - orderLeft.width - orderRight.width - parent.spacing * 2
                        text: (index + 1) + ".  " + Model.outputDisplayLabel(root.draftProfile, String(modelData))
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                      }

                      Button {
                        id: orderLeft
                        visible: root.arrangeable
                        anchors.verticalCenter: parent.verticalCenter
                        text: "←"
                        bordered: true
                        enabled: index > 0 && !root.editPending
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.moveWorkspaceMonitor(String(modelData), -1)
                      }

                      Button {
                        id: orderRight
                        visible: root.arrangeable
                        anchors.verticalCenter: parent.verticalCenter
                        text: "→"
                        bordered: true
                        enabled: index < (((root.draftProfile || {}).workspaces || {}).monitor_order || []).length - 1
                          && !root.editPending
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.moveWorkspaceMonitor(String(modelData), 1)
                      }
                    }
                  }
                }

                ListView {
                  id: manualAssignmentList
                  visible: !root.workspacesOff
                    && String(((root.draftProfile || {}).workspaces || {}).strategy || "") === "manual"
                  width: parent.width
                  height: visible ? Math.max(Style.space(90), parent.height - y) : 0
                  clip: true
                  spacing: Style.space(6)
                  boundsBehavior: Flickable.StopAtBounds
                  model: visible ? root.manualWorkspaceRows : []
                  currentIndex: root.workspaceKeyboardIndex >= root.workspaceListKeyboardStart
                    ? root.workspaceKeyboardIndex - root.workspaceListKeyboardStart : -1
                  ScrollBar.vertical: ScrollBar {
                    id: manualScrollBar
                    policy: ScrollBar.AsNeeded
                  }

                  delegate: BorderSurface {
                    required property var modelData
                    required property int index
                    width: manualAssignmentList.width - (manualScrollBar.visible
                      ? manualScrollBar.width + Style.space(4) : 0)
                    height: Style.space(42)
                    readonly property bool hasKeyboardCursor: root.expanded
                      && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === root.workspaceListKeyboardStart + index
                    color: hasKeyboardCursor
                      ? Style.selectedFillFor(root.foreground, Commons.Color.accent)
                      : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.025)
                    borderSpec: Border.controlSpec(hasKeyboardCursor ? "focus" : "normal",
                      root.foreground, Commons.Color.accent)
                    radius: Style.cornerRadius

                    Row {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(10)
                      anchors.rightMargin: Style.space(6)
                      spacing: Style.space(6)

                      Text {
                        id: manualWorkspaceLabel
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(82)
                        text: Strings.t("workspace.row", "Workspace %1", String(modelData.workspace || "?"))
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        elide: Text.ElideRight
                      }

                      Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - manualWorkspaceLabel.width
                          - manualLeft.width - manualRight.width - parent.spacing * 3
                        text: String(modelData.display_name || Strings.t("common.display", "Display"))
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        font.bold: root.expanded && root.activePage === "workspaces"
                          && root.workspaceKeyboardIndex === root.workspaceListKeyboardStart + index
                        elide: Text.ElideRight
                      }

                      Button {
                        id: manualLeft
                        anchors.verticalCenter: parent.verticalCenter
                        text: "←"
                        bordered: true
                        enabled: root.manualWorkspaceTargetCount > 1 && !root.editPending
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.moveManualWorkspace(index, -1)
                      }

                      Button {
                        id: manualRight
                        anchors.verticalCenter: parent.verticalCenter
                        text: "→"
                        bordered: true
                        enabled: root.manualWorkspaceTargetCount > 1 && !root.editPending
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onClicked: root.moveManualWorkspace(index, 1)
                      }
                    }
                  }
                }
              }
            }

            Rectangle {
              anchors.left: workspaceSettingsPane.right
              anchors.leftMargin: Style.space(12)
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: 1
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.14)
            }

            Column {
              anchors.left: workspaceSettingsPane.right
              anchors.leftMargin: root.panelLayout.columnGap
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              spacing: Style.space(10)

              EditorPane {
                width: parent.width
                height: parent.height - workspacePlanPane.height - parent.spacing
                title: ""
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily

                DisplayCanvas {
                  anchors.fill: parent
                  profile: root.draftProfile
                  editorDisplays: root.editorDocument.displays
                  notes: root.displayNotes
                  workspacePlan: root.workspacesOff ? [] : root.workspacePlan
                  emphasis: "workspaces"
                  chipTravelEnabled: root.opened
                  reducedMotion: root.reducedMotion
                  resizing: root.panelResizing
                  selectedKey: root.selectedWorkspaceDisplayKey
                  interactive: false
                  detailed: true
                  framed: true
                  foreground: root.foreground
                  dim: root.dim
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                  headerHeight: root.pickerOfferVisible ? workspacePickerOffer.implicitHeight + Style.space(32) : 0
                  WorkspacePickerOffer {
                    id: workspacePickerOffer
                    x: Style.space(16); y: Style.space(16)
                    width: parent.width - Style.space(32)
                    visible: root.pickerOfferVisible
                    height: implicitHeight
                    offer: root.pickerOffer
                    blockedReason: root.pickerBlockedReason
                    previewGroups: Picker.previewGroups(root.workspacePlan, parent.displays)
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    hasCursor: root.expanded && root.activePage === "workspaces"
                      && root.workspaceKeyboardIndex === root.workspacePlanKeyboardCount()
                    onActivated: root.activateWorkspacePicker()
                  }
                }
              }
              EditorPane {
                id: workspacePlanPane
                width: parent.width
                height: Style.space(40) + Math.max(Style.space(40), workspacePlanRows.implicitHeight)
                title: Strings.t("workspace.planTitle", "Workspace Plan")
                foreground: root.foreground
                dim: root.dim
                accent: Commons.Color.accent
                fontFamily: root.fontFamily

                Column {
                  id: workspacePlanRows
                  anchors.fill: parent
                  spacing: Style.space(5)

                  Repeater {
                    model: root.workspacesOff ? [] : root.workspaceRows

                    Item {
                      required property var modelData
                      width: parent.width
                      implicitHeight: root.workspaceOnly ? switchRow.implicitHeight : planRow.implicitHeight
                      InfoRow {
                        id: planRow
                        visible: !root.workspaceOnly
                        width: parent.width
                        labelWidth: Math.min(width * 0.5, Style.space(220))
                        label: String(modelData.name || Strings.t("common.display", "Display"))
                        value: String(modelData.workspaces || "—")
                        valueAccent: true
                      }
                      WorkspacePlanRow {
                        id: switchRow
                        visible: root.workspaceOnly
                        width: parent.width
                        label: String(modelData.name || Strings.t("common.display", "Display"))
                        workspaceIds: Picker.workspaceIds(String(modelData.ids || ""))
                        slotLabels: modelData.slots === true
                        switchingEnabled: root.pickerBlockedReason === ""
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                        onChosen: function(id) { root.switchWorkspace(id) }
                      }
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    visible: root.workspacesOff || root.workspaceRows.length === 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: root.workspacesOff ? Model.workspaceOffMessage() : Strings.t("workspace.noRules", "No workspace rules configured")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }
                }
              }


            }
          }
        }

        Item {
          id: editorFooter
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          readonly property real controlHeight: Math.ceil(Math.max(
            profileNameInput.implicitHeight,
            currentProfileBadge.implicitHeight, activateFooterButton.implicitHeight,
            discardDraftButton.implicitHeight, saveDraftButton.implicitHeight,
            createFooterButton.implicitHeight, automaticFooterButton.implicitHeight))
          height: Math.max(Style.space(58), footerContent.implicitHeight + Style.space(18))
          opacity: root.managedChecked ? 1.0 : root.unmanagedOpacity

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: root.draftDirty || root.creatingProfile ? 2 : 1
            color: root.draftDirty || root.creatingProfile
              ? Commons.Color.accent
              : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.18)
          }

          Item {
            id: profileFooter
            anchors.fill: parent
            anchors.topMargin: Style.space(2)

            Column {
              id: footerContent
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(2)
              anchors.rightMargin: 0
              spacing: Style.space(9)

              Row {
                width: parent.width
                height: Math.max(expandedProfileStatus.height, cleanFooterActions.height, footerActions.height)
                spacing: Style.space(9)

                ProfileStatus {
                  id: expandedProfileStatus
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(0, parent.width
                    - (cleanFooterActions.width > 0 ? cleanFooterActions.width + parent.spacing : 0)
                    - (footerActions.visible ? footerActions.width + parent.spacing : 0))
                  title: root.lastError !== ""
                    ? root.lastError
                    : (root.creatingProfile ? Strings.t("footer.creating", "Creating a profile for this setup")
                      : (root.draftDirty ? Strings.t("footer.unsaved", "Unsaved display changes")
                      : (root.activePage === "profiles"
                        ? (root.selectedSavedProfileCurrent
                          ? Strings.t("footer.active", "This profile is active")
                          : Strings.t("footer.browsing", "Browsing %1", root.selectedSavedProfileName))
                        : root.profileStatusTitle)))
                  subtitle: root.editPending ? Strings.t("status.checkingLayout", "Checking layout…")
                    : (root.creatingProfile ? Strings.t("footer.creatingHint", "Name it, arrange the displays, then preview and save.")
                    : (root.draftDirty ? Strings.t("footer.unsavedHint", "Changes are previewed safely before they can be saved.")
                    : (root.activePage === "profiles"
                      ? Strings.t("footer.browsingHint", "Preview, then keep to use this profile until displays change.")
                      : root.profileStatusSubtitle)))
                  iconText: root.monitorCount > 1 ? "󰍺" : "󰍹"
                  foreground: root.lastError !== "" ? root.urgent : root.foreground
                  dim: root.dim
                  fontFamily: root.fontFamily
                }

                Row {
                  id: cleanFooterActions
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(9)

                  Button {
                    id: createFooterButton
                    height: editorFooter.controlHeight
                    visible: root.newSetupAvailable && !root.draftDirty
                      && !root.creatingProfile && root.activePage !== "profiles"
                    text: Strings.t("action.createProfile", "Create profile")
                    selected: true
                    bordered: true
                    enabled: root.managedChecked && root.editorReady && !root.editPending
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onClicked: root.beginCreateProfile()
                  }

                  Button {
                    id: automaticFooterButton
                    height: editorFooter.controlHeight
                    visible: !root.profileAutomatic && !root.draftDirty && !root.creatingProfile
                      && root.activePage !== "profiles" && !root.daemonPreview
                    text: root.profileModePending ? Strings.t("action.resuming", "Resuming…") : Strings.t("action.resumeMatching", "Resume automatic matching")
                    bordered: true
                    enabled: root.managedChecked && !root.profileModePending && !root.previewPending
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onClicked: root.setProfileAutomatic(true)
                  }
                }

                Row {
                id: footerActions
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(9)
                visible: root.draftDirty || root.creatingProfile || root.activePage === "profiles"

                KeyField {
                  id: profileNameInput
                  visible: root.creatingProfile || (root.draftDirty && root.sourceProfile === "")
                  height: editorFooter.controlHeight
                  width: Math.min(Style.space(190), parent.width)
                  text: root.saveName
                  placeholderText: root.creatingProfile ? Strings.t("footer.namePlaceholder", "Name this display setup") : Strings.t("footer.newNamePlaceholder", "New profile name")
                  foreground: root.foreground
                  enabled: root.managedChecked
                  onTextEdited: root.saveName = text
                  onAccepted: root.previewDraft()
                }

                BorderSurface {
                  id: currentProfileBadge
                  height: editorFooter.controlHeight
                  visible: root.activePage === "profiles"
                    && root.selectedSavedProfileCurrent
                  implicitWidth: currentProfileBadgeRow.implicitWidth + contentLeftInset + contentRightInset
                  implicitHeight: currentProfileBadgeRow.implicitHeight + contentTopInset + contentBottomInset
                  leftPadding: Style.spacing.controlPaddingX
                  rightPadding: Style.spacing.controlPaddingX
                  topPadding: Style.spacing.controlPaddingY
                  bottomPadding: Style.spacing.controlPaddingY
                  color: Style.selectedFillFor(root.foreground, Commons.Color.accent)
                  borderSpec: Border.controlSpec("selected", root.foreground, Commons.Color.accent)
                  radius: Style.cornerRadius

                  Row {
                    id: currentProfileBadgeRow
                    anchors.centerIn: parent
                    spacing: Style.spacing.controlGap

                    Text {
                      textFormat: Text.PlainText
                      text: "󰄬"
                      color: Style.selectedStateColor(root.foreground, Commons.Color.accent)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.icon
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: Strings.t("footer.currentProfile", "Current profile")
                      color: Style.selectedStateColor(root.foreground, Commons.Color.accent)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }

                Button {
                  id: activateFooterButton
                  height: editorFooter.controlHeight
                  visible: root.activePage === "profiles"
                    && !root.selectedSavedProfileCurrent
                  text: Strings.t("action.useProfile", "Use this profile")
                  selected: enabled
                  bordered: true
                  enabled: !root.draftDirty && !!root.selectedSavedProfile
                    && root.managedChecked
                    && root.previewTransaction === "" && !root.previewPending
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.activateSelectedSavedProfile()
                }

                Button {
                  id: discardDraftButton
                  height: editorFooter.controlHeight
                  visible: root.draftDirty || root.creatingProfile
                  text: Strings.t("action.discard", "Discard")
                  bordered: true
                  enabled: !root.editorLoading && !root.editPending
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.requestEditorState()
                }

                Button {
                  id: saveDraftButton
                  height: editorFooter.controlHeight
                  visible: root.draftDirty || root.creatingProfile
                  text: Strings.t("action.previewAndSave", "Preview & save")
                  selected: true
                  bordered: true
                  enabled: root.managedChecked && !root.editPending && !root.previewPending
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.previewDraft()
                }
              }
              }

            }
          }

        }
      }

      KeyboardHelp {
        anchors.fill: parent
        z: 100
        visible: root.keyboardHelpOpen
        page: root.activePage
        workspaceOnly: root.workspaceOnly
        arrangeable: root.arrangeable
        displayModeAvailable: root.displayMode.available
        foreground: root.foreground
        background: root.bar ? root.bar.background : Commons.Color.background
        accent: Commons.Color.accent
        fontFamily: root.fontFamily
        onCloseRequested: root.keyboardHelpOpen = false
      }

      Item {
        anchors.fill: parent
        z: 110
        visible: root.execEditing

        Rectangle {
          anchors.fill: parent
          color: Qt.rgba(0, 0, 0, 0.58)

          MouseArea {
            anchors.fill: parent
            onClicked: root.execEditing = false
          }
        }

        BorderSurface {
          anchors.centerIn: parent
          width: Math.min(parent.width - Style.space(48), Style.space(660))
          height: execContent.implicitHeight + Style.space(30)
          color: root.bar ? root.bar.background : Commons.Color.background
          borderSpec: Border.controlSpec("focus", root.foreground, Commons.Color.accent)
          radius: Style.cornerRadius

          Column {
            id: execContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(18)
            anchors.rightMargin: Style.space(18)
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: Strings.t("profile.commandFor", "Post-apply command for %1", root.selectedSavedProfileName)
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            KeyField {
              id: profileExecInput
              width: parent.width
              text: root.execDraft
              placeholderText: "/path/to/script.sh"
              foreground: root.foreground
              onTextEdited: root.execDraft = text
              onAccepted: root.commitExecEdit()
              Keys.onEscapePressed: function(event) {
                root.execEditing = false
                Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                event.accepted = true
              }
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: Strings.t("profile.commandHint", "Enter saves. Leave empty to clear. Esc discards.")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }

  ProfileActionsMenu {
    id: profileActions
    parent: keyCatcher
    preferredWidth: Style.space(280)
    rowHeight: Style.space(36)
    foreground: root.foreground
    backgroundColor: root.bar ? root.bar.background : Commons.Color.background
    accent: Commons.Color.accent
    fontFamily: root.fontFamily
    fontSize: Style.font.body
    readonly property var summary: Model.profileSummaryByName(root.document, targetName)
    readonly property int priority: Number(summary && summary.priority || 0)
    property bool available: !root.priorityPending && !root.draftDirty && !root.editPending && !root.previewPending && root.previewTransaction === ""
    actions: [
      { id: "use", label: Strings.t("action.useProfile", "Use this profile"), enabled: available && root.managedChecked },
      { id: "edit", label: Strings.t("action.editLayout", "Edit layout"), enabled: available },
      { id: "exec", label: Strings.t("action.editCommandMenu", "Edit post-apply command…"), enabled: available }
    ].concat(root.renameSupported ? [{ id: "rename", label: Strings.t("action.renameMenu", "Rename…"), enabled: available }] : [])
      .concat(root.prioritySupported && summary ? [
        { id: "raise", label: Strings.t("action.raisePriority", "Raise priority to %1", priority + 1), enabled: available && priority < 100 },
        { id: "lower", label: Strings.t("action.lowerPriority", "Lower priority to %1", priority - 1), enabled: available && priority > -100 }
      ] : [])
      .concat([{ id: "delete", label: Strings.t("action.deleteMenu", "Delete…"), enabled: available }])
    onVisibleChanged: if (visible) targetName = root.selectedSavedProfileName
    onClosed: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    onChosen: function(action) {
      root.selectedSavedProfileName = targetName
      if (action === "use") root.activateSelectedSavedProfile()
      else if (action === "edit") root.loadSelectedSavedProfile()
      else if (action === "exec") root.beginExecEdit()
      else if (action === "raise" || action === "lower") root.adjustPriority(targetName, action === "raise" ? 1 : -1)
      else if (action === "rename") root.beginRename()
      else if (action === "delete") root.deleteSelectedSavedProfile()
    }
  }

  ProfileActionsMenu {
    id: rotateMenu
    parent: keyCatcher
    property string targetKey: ""
    startIndex: 0
    preferredWidth: Style.space(160)
    rowHeight: Style.space(36)
    foreground: root.foreground
    backgroundColor: root.bar ? root.bar.background : Commons.Color.background
    accent: Commons.Color.accent
    fontFamily: root.fontFamily
    fontSize: Style.font.body
    actions: Model.displayMenuActions(Model.outputByKey(root.draftProfile, targetKey),
      Model.rotationAutoSupported(root.editorDocument.displays, targetKey),
      Model.enabledOutputCount(root.draftProfile))
    onClosed: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    onChosen: function(value) {
      if (value !== "power") { root.rotateOutput(targetKey, value); return }
      var output = Model.outputByKey(root.draftProfile, targetKey)
      root.setOutputEnabled(targetKey, !(output && output.enabled !== false))
    }
  }

  FocusScope {
    id: renameDialog
    parent: keyCatcher
    anchors.fill: parent
    z: 400
    visible: false
    function open() {
      visible = true
      renameInput.text = root.renameDraft
      // After the actions menu hands focus back to the panel.
      Qt.callLater(function() { renameInput.forceActiveFocus(); renameInput.selectAll() })
    }
    function close() {
      visible = false
      root.renameProfileName = ""
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
    function accept() {
      root.confirmRename()
      close()
    }
    Keys.onEscapePressed: close()
    MouseArea { anchors.fill: parent; onClicked: renameDialog.close() }
    BorderSurface {
      anchors.centerIn: parent
      width: Math.min(parent.width - Style.space(24), Style.space(440))
      height: renameContent.implicitHeight + Style.space(32)
      color: root.bar ? root.bar.background : Commons.Color.background
      borderSpec: Border.controlSpec("focus", root.foreground, Commons.Color.accent)
      radius: Style.cornerRadius
      MouseArea { anchors.fill: parent }
      Column {
        id: renameContent
        x: Style.space(16)
        y: Style.space(16)
        width: parent.width - Style.space(32)
        spacing: Style.space(14)
        Text {
          text: Strings.t("profile.renameTitle", "Rename “%1”", root.renameProfileName)
          textFormat: Text.PlainText
          width: parent.width
          elide: Text.ElideRight
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
        KeyField {
          id: renameInput
          width: parent.width
          height: Style.space(36)
          foreground: root.foreground
          placeholderText: Strings.t("footer.newNamePlaceholder", "New profile name")
          onTextEdited: root.renameDraft = text
          onAccepted: renameDialog.accept()
        }
        Row {
          anchors.right: parent.right
          spacing: Style.space(8)
          Button {
            text: Strings.t("action.cancel", "Cancel")
            bordered: true
            focusable: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: renameDialog.close()
          }
          Button {
            text: Strings.t("action.rename", "Rename")
            bordered: true
            focusable: true
            enabled: String(root.renameDraft || "").trim() !== ""
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: renameDialog.accept()
          }
        }
      }
    }
  }

  FocusScope {
    id: deleteConfirmation
    parent: keyCatcher
    anchors.fill: parent
    z: 400
    visible: false
    function open() { visible = true; cancelDeleteButton.forceActiveFocus() }
    function close() {
      visible = false
      root.deleteProfileName = ""
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
    Keys.onEscapePressed: close()
    MouseArea { anchors.fill: parent; onClicked: deleteConfirmation.close() }
    BorderSurface {
      anchors.centerIn: parent
      width: Math.min(parent.width - Style.space(24), Style.space(440))
      height: deleteContent.implicitHeight + Style.space(32)
      color: root.bar ? root.bar.background : Commons.Color.background
      borderSpec: Border.controlSpec("focus", root.foreground, Commons.Color.accent)
      radius: Style.cornerRadius
      MouseArea { anchors.fill: parent }
      Column {
        id: deleteContent
        x: Style.space(16)
        y: Style.space(16)
        width: parent.width - Style.space(32)
        spacing: Style.space(14)
        Text {
          text: Strings.t("profile.deleteTitle", "Delete profile?")
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: Strings.t("profile.deleteConfirm", "Delete “%1”? Your live layout will not change.", root.deleteProfileName)
          wrapMode: Text.Wrap
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Row {
          anchors.right: parent.right
          spacing: Style.space(8)
          Button {
            id: cancelDeleteButton
            KeyNavigation.tab: confirmDeleteButton
            KeyNavigation.backtab: confirmDeleteButton
            text: Strings.t("action.cancel", "Cancel")
            bordered: true
            focusable: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: deleteConfirmation.close()
          }
          Button {
            id: confirmDeleteButton
            KeyNavigation.tab: cancelDeleteButton
            KeyNavigation.backtab: cancelDeleteButton
            text: Strings.t("action.deleteProfile", "Delete profile")
            bordered: true
            focusable: true
            foreground: root.urgent
            fontFamily: root.fontFamily
            onClicked: {
              root.confirmProfileDelete()
              deleteConfirmation.close()
            }
          }
        }
      }
    }
  }

  Shortcut {
    sequence: "Shift+F10"
    enabled: root.opened && root.expanded && root.activePage === "profiles"
      && !keyCatcher.blocked && !!root.selectedSavedProfile
    onActivated: {
      for (var i = 0; i < profileEntries.count; i++) {
        var row = profileEntries.itemAt(i)
        if (row && row.selected) { row.openActions(); break }
      }
    }
  }

  component InfoRow: Item {
    id: infoRow
    property string label: ""
    property string value: ""
    property bool valueAccent: false
    property bool valueBold: false
    property real labelWidth: Math.min(width * 0.34, Style.space(125))

    width: parent ? parent.width : 0
    implicitHeight: Math.max(infoLabel.implicitHeight, infoValue.implicitHeight)

    Text {
      textFormat: Text.PlainText
      id: infoLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: infoRow.labelWidth
      text: infoRow.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      textFormat: Text.PlainText
      id: infoValue
      anchors.left: infoLabel.right
      anchors.leftMargin: Style.space(8)
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: infoRow.value
      horizontalAlignment: Text.AlignLeft
      color: infoRow.valueAccent ? Commons.Color.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: infoRow.valueAccent || infoRow.valueBold
      elide: Text.ElideRight
    }
  }

  component DecimalField: Column {
    id: decimalField
    property string label: ""
    property string tooltipText: ""
    property real value: 0
    property int decimals: 2
    property bool hasCursor: false
    property bool resetVisible: false
    property string resetTooltip: Strings.t("reset.default", "Reset to loaded profile value")
    property alias input: decimalInput
    signal modified(real value)
    signal resetRequested()

    spacing: Style.space(4)

    function formatted() {
      var number = Number(decimalField.value || 0)
      return isFinite(number) ? number.toFixed(decimalField.decimals) : Number(0).toFixed(decimalField.decimals)
    }

    onValueChanged: {
      if (!decimalInput.activeFocus) decimalInput.text = decimalField.formatted()
    }

    PanelSectionHeader {
      text: decimalField.label
      foreground: root.foreground
      fontFamily: root.fontFamily

      HoverHandler { id: labelHover }
      PanelToolTip {
        visible: decimalField.tooltipText !== "" && labelHover.hovered
        text: decimalField.tooltipText
        fontFamily: root.fontFamily
      }
    }

    Item {
      width: parent.width
      height: decimalInput.height

      KeyField {
        id: decimalInput
        anchors.left: parent.left
        anchors.right: resetAction.visible ? resetAction.left : parent.right
        anchors.rightMargin: resetAction.visible ? Style.spacing.xxs : 0
        text: decimalField.formatted()
        enabled: decimalField.enabled
        hasCursor: decimalField.hasCursor
        foreground: root.foreground
        inputPattern: /[-+]?\d*\.?\d*/
        onEditingFinished: {
          var returnToKeyboard = activeFocus
          var parsed = text.trim() === "" ? NaN : Number(text)
          if (!isFinite(parsed)) text = decimalField.formatted()
          else if (text !== decimalField.formatted() && parsed !== decimalField.value)
            decimalField.modified(parsed)
          if (returnToKeyboard)
            Qt.callLater(function() { keyCatcher.forceActiveFocus() })
        }
      }

      PanelActionButton {
        id: resetAction
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: decimalField.resetVisible
        enabled: decimalField.enabled
        iconText: "󰑐"
        tooltipText: decimalField.resetTooltip
        foreground: root.foreground
        fontFamily: root.fontFamily
        fontSize: Style.font.body
        size: Math.min(decimalInput.height, Style.space(24))
        focusable: true
        onClicked: decimalField.resetRequested()
      }
    }
  }

  component ActionRow: CursorSurface {
    id: actionRow
    property int rowIndex: 0
    property string icon: ""
    property string title: ""
    property string subtitle: ""
    signal activated()

    hasCursor: root.cursorActive && root.cursorIndex === rowIndex
    foreground: root.foreground
    implicitHeight: actionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: actionRow.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      enabled: actionRow.enabled
      onEntered: {
        if (root.reflowingText) return
        root.cursorActive = true
        root.cursorIndex = actionRow.rowIndex
      }
      onClicked: actionRow.activated()
    }

    Row {
      id: actionContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(12)

      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        text: actionRow.icon
        color: actionRow.enabled ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
      }

      Column {
        width: parent.width - parent.children[0].width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: actionRow.title
          color: actionRow.enabled ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: actionRow.subtitle
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
        }
      }
    }
  }

  component ProfileWorkspaceInfoRow: Item {
    id: workspaceInfoRow
    property string label: ""
    property string displayName: ""
    property string workspaces: ""

    width: parent ? parent.width : 0
    implicitHeight: Math.max(workspaceLabel.implicitHeight, workspaceDisplay.implicitHeight, workspaceValues.implicitHeight)

    Text {
      textFormat: Text.PlainText
      id: workspaceLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(parent.width * 0.34, Style.space(105))
      text: workspaceInfoRow.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      textFormat: Text.PlainText
      id: workspaceValues
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: workspaceInfoRow.workspaces
      color: Commons.Color.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      id: workspaceDisplay
      anchors.left: workspaceLabel.right
      anchors.leftMargin: Style.space(8)
      anchors.right: workspaceValues.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      text: workspaceInfoRow.displayName
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }
}
