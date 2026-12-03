import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

Ui.BarWidget {
  id: root
  moduleName: "zm.column-control"

  property bool opened: false
  property bool qNoteLoaded: false
  property bool qnowledgeLoaded: false
  property bool appGridLoaded: false
  property bool qNoteHiddenState: false
  property bool qnowledgeHiddenState: false
  readonly property var qNote: qNoteLoader.item
  readonly property var qnowledge: qnowledgeLoader.item
  property bool expanded: false
  property bool pointerVisited: false
  property bool actionTriggered: false
  property int openRetryCount: 0
  property int startupRefreshCount: 0
  property int closeFocusCheckCount: 0
  property string targetAddress: ""
  property string closingTargetAddress: ""
  property int narrowPercent: 50
  property int normalPercent: 69
  property int widePercent: 92
  property int selectedPresetPercent: -1
  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/column-width.json"
  readonly property string hotCornerConfigPath: Quickshell.env("HOME") + "/.config/omarchy/hot-corners.json"
  readonly property var appLibrary: bar && bar.shell ? bar.shell.appLibrary : null
  readonly property bool screenDimmed: !!(hotCornerService && hotCornerService.screenDimmed)
  readonly property color foreground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property color iconForeground: Commons.Color.popups.text
  property var hotCornerService: null
  readonly property bool canOpen: !screenDimmed && isNormalTarget(currentTarget(), Hyprland.focusedWorkspace)
  readonly property color indicatorForeground: canOpen
    ? (bar ? bar.barForeground : Commons.Color.bar.text)
    : Commons.Color.muted
  property int hotCornerSize: 6
  property int hotCornerDelayMs: 120
  property bool hotCornerConfigLoaded: false
  property var hotCorners: ({ "top-left": { action: "toggle-column-control" } })
  function clampPercent(value) { return Math.max(25, Math.min(100, Math.round(Number(value) || 50))) }
  function framedGlyphFor(percent) {
    if (percent >= 96) return "rect_fullscreen_framed.png"
    var presets = [30, 39, 50, 70, 90]
    var nearest = presets[0]
    for (var i = 1; i < presets.length; i++) {
      if (Math.abs(presets[i] - percent) < Math.abs(nearest - percent)) nearest = presets[i]
    }
    return "rect_" + nearest + "_framed.png"
  }
  function compactFramedGlyphFor(percent) {
    return "compact_" + framedGlyphFor(percent)
  }
  function isFloatingWindow(target) {
    if (!target) return false
    var ipc = target.lastIpcObject
    var floating = ipc ? ipc.floating : target.floating
    return floating === true || floating === 1 || floating === "1" || floating === "true"
  }
  function hasFloatingState(target) {
    var ipc = target ? target.lastIpcObject : null
    var value = ipc ? ipc.floating : undefined
    return typeof value === "boolean" || value === 0 || value === 1
      || value === "0" || value === "1" || value === "true" || value === "false"
  }
  function isNormalTarget(target, workspace) {
    if (!target || !target.address || !workspace || !target.workspace
        || String(target.workspace.id) !== String(workspace.id)
        || !hasFloatingState(target)) return false
    return !isFloatingWindow(target)
  }
  function currentTarget() {
    var waylandActive = ToplevelManager.activeToplevel
    var toplevels = Hyprland.toplevels.values
    if (waylandActive) {
      for (var i = 0; i < toplevels.length; i++) {
        if (toplevels[i].wayland === waylandActive) return toplevels[i]
      }
      return null
    }
    return Hyprland.activeToplevel
  }
  function isCurrentTargetNormal() {
    var active = currentTarget()
    return !!targetAddress && !!active && String(active.address) === targetAddress
      && isNormalTarget(active, Hyprland.focusedWorkspace)
  }
  function retryOpen() {
    if (openRetryCount >= 8) {
      close()
      return
    }
    openRetryCount++
    Hyprland.refreshToplevels()
    Hyprland.refreshWorkspaces()
    openRetry.restart()
  }
  function open() {
    var target = currentTarget()
    var workspace = Hyprland.focusedWorkspace
    if (!target || !target.address || !workspace || !target.workspace || !hasFloatingState(target)) {
      retryOpen()
      return
    }
    if (!isNormalTarget(target, workspace)) {
      close()
      return
    }
    openRetryCount = 0
    openRetry.stop()
    targetAddress = target && target.address ? String(target.address) : ""
    pointerVisited = button.tooltipHovered
    expanded = false
    actionTriggered = false
    opened = true
  }
  function openMoreOptions() {
    var target = currentTarget()
    targetAddress = isNormalTarget(target, Hyprland.focusedWorkspace) ? String(target.address) : ""
    openRetry.stop()
    openRetryCount = 0
    pointerVisited = false
    actionTriggered = false
    expanded = true
    opened = true
  }
  function openApps() {
    close()
    if (appGrid) appGrid.open()
    else appGridLoaded = true
  }
  function openQNote() {
    close()
    qNoteHiddenState = false
    if (qNote) qNote.open()
    else qNoteLoaded = true
  }
  function toggleQNote() {
    close()
    if (qNote) qNote.toggle()
    else if (qNoteHiddenState) { qNoteHiddenState = false; qNoteLoaded = true }
    else qNoteLoaded = true
  }
  function openQnowledge() {
    close()
    qnowledgeHiddenState = false
    if (qnowledge) qnowledge.open()
    else qnowledgeLoaded = true
  }
  function toggleQnowledge() {
    if (qnowledge && (qnowledge.opened || qnowledge.openPending)) qnowledge.close()
    else {
      close()
      qnowledgeHiddenState = false
      if (qnowledge) qnowledge.open()
      else qnowledgeLoaded = true
    }
  }
  function toggleOpenOverlayVisibility() {
    var toggled = false
    if (qNote && qNote.opened && !qNote.closing) {
      if (qNoteHiddenState) { qNoteHiddenState = false; qNoteLoaded = true }
      else toggled = qNote.toggleVisibilityFromHotCorner() || toggled
    } else if (!qNote && qNoteHiddenState) {
      qNoteHiddenState = false; qNoteLoaded = true; toggled = true
    }
    if (qnowledge && qnowledge.opened && !qnowledge.closing) {
      if (qnowledgeHiddenState) { qnowledgeHiddenState = false; qnowledgeLoaded = true }
      else toggled = qnowledge.toggleVisibilityFromHotCorner() || toggled
    } else if (!qnowledge && qnowledgeHiddenState) {
      qnowledgeHiddenState = false; qnowledgeLoaded = true; toggled = true
    }
    return toggled
  }
  function hideVisibleOverlaysFromHotEdge() {
    if (qNote && qNote.opened && !qNote.closing && !qNote.hiddenByHotCorner)
      qNote.toggleVisibilityFromHotCorner()
    if (qnowledge && qnowledge.opened && !qnowledge.closing && !qnowledge.hiddenByHotCorner)
      qnowledge.toggleVisibilityFromHotCorner()
  }
  function showQNoteFromHotEdge() {
    if (qNote && qNote.opened && qNote.hiddenByHotCorner) {
      qNote.toggleVisibilityFromHotCorner()
    } else if (!qNote && qNoteHiddenState) {
      qNoteHiddenState = false
      qNoteLoaded = true
    }
  }
  function showQnowledgeFromHotEdge() {
    if (qnowledge && qnowledge.opened && qnowledge.hiddenByHotCorner) {
      qnowledge.toggleVisibilityFromHotCorner()
    } else if (!qnowledge && qnowledgeHiddenState) {
      qnowledgeHiddenState = false
      qnowledgeLoaded = true
    }
  }
  function syncOpenOverlayState() {
    if (!hotCornerService) return
    hotCornerService.qNoteOpened = (!!qNote && qNote.opened) || qNoteHiddenState
    hotCornerService.qnowledgeOpened = (!!qnowledge && qnowledge.opened) || qnowledgeHiddenState
    hotCornerService.qNoteHidden = qNoteHiddenState || (!!qNote && qNote.opened && qNote.hiddenByHotCorner)
    hotCornerService.qnowledgeHidden = qnowledgeHiddenState || (!!qnowledge && qnowledge.opened && qnowledge.hiddenByHotCorner)
  }
  function scheduleQNoteUnload() {
    Qt.callLater(function() {
      if (qNote) {
        if (qNote.opened && qNote.hiddenByHotCorner) qNoteHiddenState = true
        if ((!qNote.opened && !qNote.openPending && !qNote.closing)
            || (qNote.opened && qNote.hiddenByHotCorner)) qNoteLoaded = false
      }
      root.syncOpenOverlayState()
    })
  }
  function scheduleQnowledgeUnload() {
    Qt.callLater(function() {
      if (qnowledge) {
        if (qnowledge.opened && qnowledge.hiddenByHotCorner) qnowledgeHiddenState = true
        if ((!qnowledge.opened && !qnowledge.openPending && !qnowledge.closing)
            || (qnowledge.opened && qnowledge.hiddenByHotCorner)) qnowledgeLoaded = false
      }
      root.syncOpenOverlayState()
    })
  }
  function close() {
    if (bar && typeof bar.releasePopout === "function") bar.releasePopout(root)
    openRetry.stop()
    openRetryCount = 0
    closeFocusCheck.stop()
    closeFocusCheckCount = 0
    closingTargetAddress = ""
    opened = false
    expanded = false
    pointerVisited = false
    actionTriggered = false
    targetAddress = ""
  }
  function suspendForDim() {
    close()
    if (appGrid) appGrid.close()
    if (qNote) qNote.close()
    if (qnowledge) qnowledge.close()
    appGridLoaded = false
    qNoteLoaded = false
    qnowledgeLoaded = false
    qNoteHiddenState = false
    qnowledgeHiddenState = false
  }
  onScreenDimmedChanged: if (screenDimmed) suspendForDim()
  function toggle() { opened || openRetry.running ? close() : open() }

  onOpenedChanged: {
    var submap = opened ? 'hl.dsp.submap("zm-column-control-scroll")' : 'hl.dsp.submap("reset")'
    Quickshell.execDetached(["hyprctl", "dispatch", submap])
  }

  function loadConfig(raw) {
    try {
      var data = JSON.parse(String(raw || "{}"))
      if (data && typeof data === "object") {
        if (Number.isFinite(Number(data.narrow))) narrowPercent = clampPercent(data.narrow)
        if (Number.isFinite(Number(data.normal))) normalPercent = clampPercent(data.normal)
        if (Number.isFinite(Number(data.wide))) widePercent = clampPercent(data.wide)
      }
    } catch (e) {
      console.warn("Column width settings could not be read:", e)
    }
  }
  function saveConfig() {
    configFile.setText(JSON.stringify({ narrow: narrowPercent, normal: normalPercent, wide: widePercent }, null, 2) + "\n")
  }
  function setPercent(kind, value) {
    var percent = clampPercent(value)
    if (kind === "narrow") narrowPercent = percent
    else if (kind === "normal") normalPercent = percent
    else widePercent = percent
    saveConfig()
  }
  function cyclePreset(direction) {
    var candidates = [30, narrowPercent, normalPercent, widePercent, 100]
    var presets = []
    for (var j = 0; j < candidates.length; j++) {
      if (presets.indexOf(candidates[j]) < 0) presets.push(candidates[j])
    }
    var current = -1
    for (var i = 0; i < presets.length; i++) {
      if (presets[i] === selectedPresetPercent) { current = i; break }
    }
    var next = current < 0
      ? (direction > 0 ? 0 : presets.length - 1)
      : (current + direction + presets.length) % presets.length
    applyColumn(presets[next])
  }
  function loadHotCornerConfig(raw) {
    try {
      var data = JSON.parse(String(raw || "{}"))
      if (!data || typeof data !== "object") return
      if (Number.isFinite(Number(data.size)) && Number(data.size) > 0)
        hotCornerSize = Math.max(1, Math.min(64, Math.round(Number(data.size))))
      if (Number.isFinite(Number(data.delayMs)) && Number(data.delayMs) >= 0)
        hotCornerDelayMs = Math.max(0, Math.min(5000, Math.round(Number(data.delayMs))))
      if (data.corners && typeof data.corners === "object") hotCorners = data.corners
    } catch (e) {
      console.warn("Hot corner settings could not be read:", e)
    }
  }
  function saveHotCornerConfig() {
    hotCornerFile.setText(JSON.stringify({
      size: hotCornerSize,
      delayMs: hotCornerDelayMs,
      corners: hotCorners
    }, null, 2) + "\n")
  }
  function hotCornerAction(key) {
    var entry = hotCorners ? hotCorners[key] : null
    if (typeof entry === "string") return entry
    return entry && typeof entry === "object" ? String(entry.action || "") : "disabled"
  }
  function hotCornerActionLabel(key) {
    var action = hotCornerAction(key)
    if (action === "open-column-control") return "Open"
    if (action === "toggle-column-control") return "Toggle"
    if (action === "open-column-control-menu") return "Menu"
    if (action === "show-desktop") return "Desktop"
    if (action === "focus-left") return "Left"
    if (action === "focus-right") return "Right"
    if (action === "center-focused") return "Center"
    if (action === "close-focused") return "Close app"
    if (action === "command") return "Command"
    return "Off"
  }
  function cycleHotCornerAction(key) {
    var order = ["disabled", "open-column-control", "toggle-column-control", "open-column-control-menu", "show-desktop", "focus-left", "focus-right", "center-focused", "close-focused"]
    var current = hotCornerAction(key)
    var next = order[(order.indexOf(current) + 1) % order.length]
    var updated = Object.assign({}, hotCorners || {})
    if (next === "disabled") delete updated[key]
    else updated[key] = { action: next }
    hotCorners = updated
    saveHotCornerConfig()
  }
  function setHotCornerSize(value) {
    hotCornerSize = Math.max(1, Math.min(64, Math.round(Number(value) || 1)))
    saveHotCornerConfig()
  }
  function setHotCornerDelay(value) {
    hotCornerDelayMs = Math.max(0, Math.min(5000, Math.round(Number(value) || 0)))
    saveHotCornerConfig()
  }
  function applyColumn(percent) {
    if (!isCurrentTargetNormal()) return
    actionTriggered = true
    selectedPresetPercent = clampPercent(percent)
    var ratio = (clampPercent(percent) / 100).toFixed(2)
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.layout(\"colresize " + ratio + "\")"])
  }
  function applyFullscreen() {
    if (!isCurrentTargetNormal()) return
    actionTriggered = true
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\" })"])
  }
  function applyCenterFocused() {
    if (!isCurrentTargetNormal()) return
    actionTriggered = true
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.layout(\"center\")"])
  }
  function centerFocusedWindow() {
    var target = currentTarget()
    if (!isNormalTarget(target, Hyprland.focusedWorkspace)) return
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.layout(\"center\")"])
  }
  function closeFocusedApp() {
    var target = currentTarget()
    if (!isNormalTarget(target, Hyprland.focusedWorkspace) || !target.wayland
        || typeof target.wayland.close !== "function") return
    actionTriggered = true
    closingTargetAddress = String(target.address)
    closeFocusCheckCount = 0
    target.wayland.close()
    closeFocusCheck.restart()
  }
  function checkFocusAfterClose() {
    Hyprland.refreshToplevels()
    Hyprland.refreshWorkspaces()

    var active = currentTarget()
    if (active && String(active.address) !== closingTargetAddress
        && isNormalTarget(active, Hyprland.focusedWorkspace)) {
      targetAddress = String(active.address)
      closingTargetAddress = ""
      closeFocusCheck.stop()
      return
    }

    var closingWindowStillOpen = false
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (String(toplevels[i].address) === closingTargetAddress) {
        closingWindowStillOpen = true
        break
      }
    }
    if (!closingWindowStillOpen) {
      closingTargetAddress = ""
      closeFocusCheck.stop()
      if (isNormalTarget(active, Hyprland.focusedWorkspace))
        targetAddress = String(active.address)
      else
        close()
      return
    }

    closeFocusCheckCount++
    if (closeFocusCheckCount >= 20) {
      closingTargetAddress = ""
      closeFocusCheck.stop()
    }
  }
  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onFileChanged: reload()
  }

  FileView {
    id: hotCornerFile
    path: root.hotCornerConfigPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.loadHotCornerConfig(text())
      root.hotCornerConfigLoaded = true
    }
    onLoadFailed: root.hotCornerConfigLoaded = true
    onFileChanged: reload()
  }

  Component.onCompleted: {
    Hyprland.refreshToplevels()
    Hyprland.refreshWorkspaces()
    syncOpenOverlayState()
  }

  Timer {
    id: startupRefresh
    interval: 150
    repeat: true
    running: !root.canOpen && root.startupRefreshCount < 40
    onTriggered: {
      if (root.canOpen) {
        stop()
        return
      }
      root.startupRefreshCount++
      Hyprland.refreshToplevels()
      Hyprland.refreshWorkspaces()
    }
  }

  Timer {
    interval: 100
    repeat: true
    running: root.opened
    onTriggered: {
      if (!root.actionTriggered && root.targetAddress && !root.isCurrentTargetNormal()) root.close()
    }
  }

  Timer {
    id: openRetry
    interval: 125
    repeat: false
    onTriggered: root.open()
  }

  Timer {
    id: overlayStateSync
    interval: 100
    repeat: true
    running: !root.hotCornerService || root.qNoteLoaded || root.qnowledgeLoaded
      || root.qNoteHiddenState || root.qnowledgeHiddenState
    onTriggered: {
      if (!root.hotCornerService && root.bar && root.bar.shell
          && typeof root.bar.shell.serviceFor === "function")
        root.hotCornerService = root.bar.shell.serviceFor(root.moduleName)
      root.syncOpenOverlayState()
    }
  }

  Timer {
    id: closeFocusCheck
    interval: 100
    repeat: true
    onTriggered: root.checkFocusAfterClose()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Ui.BarIconButton {
    id: button
    x: root.vertical ? (root.width - width) / 2 : 0
    y: 0
    width: implicitWidth
    height: implicitHeight
    bar: root.bar
    text: ""
    iconComponent: Image {
      width: 512
      height: 512
      source: Qt.resolvedUrl("assets/column_white.png")
      fillMode: Image.PreserveAspectFit
      smooth: true
      layer.enabled: true
      layer.effect: MultiEffect {
        colorization: 1.0
        colorizationColor: button.active && root.canOpen ? button.activeColor : root.indicatorForeground
      }
    }
    interactive: root.canOpen
    dimmed: !root.canOpen
    active: root.opened && !root.screenDimmed
    tooltipText: "Open ColumnControl · Right-click to center focused window"
    onTooltipHoveredChanged: if (tooltipHovered) root.pointerVisited = true
    onPressed: function(button) {
      if (button === Qt.LeftButton) root.open()
      else if (button === Qt.RightButton) root.centerFocusedWindow()
    }
  }


  IpcHandler {
    target: root.moduleName
    function open(): void { if (!root.screenDimmed) root.open() }
    function openMoreOptions(): void { if (!root.screenDimmed) root.openMoreOptions() }
    function openApps(): void { if (!root.screenDimmed) root.openApps() }
    function openQNote(): void { if (!root.screenDimmed) root.openQNote() }
    function toggleQNote(): string {
      if (root.screenDimmed) return "disabled"
      root.toggleQNote()
      return qNote && (qNote.opened || qNote.openPending) ? "open" : "closed"
    }
    function openQnowledge(): void { if (!root.screenDimmed) root.openQnowledge() }
    function toggleQnowledge(): string {
      if (root.screenDimmed) return "disabled"
      root.toggleQnowledge()
      return qnowledge && (qnowledge.opened || qnowledge.openPending) ? "open" : "closed"
    }
    function toggleOpenOverlayVisibility(): string {
      if (root.screenDimmed) return "disabled"
      return root.toggleOpenOverlayVisibility() ? "toggled" : "none-open"
    }
    function hideVisibleOverlaysFromHotEdge(): void { if (!root.screenDimmed) root.hideVisibleOverlaysFromHotEdge() }
    function showQNoteFromHotEdge(): void { if (!root.screenDimmed) root.showQNoteFromHotEdge() }
    function showQnowledgeFromHotEdge(): void { if (!root.screenDimmed) root.showQnowledgeFromHotEdge() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function stepPreset(direction: int): void {
      if (!root.opened || !root.isCurrentTargetNormal()) return
      root.cyclePreset(direction < 0 ? -1 : 1)
    }
  }

  Component { id: appGridComponent; AppGrid { appLibrary: root.appLibrary } }
  Loader {
    id: appGridLoader
    active: root.appGridLoaded && !root.screenDimmed
    sourceComponent: appGridComponent
    onLoaded: item.open()
  }
  readonly property var appGrid: appGridLoader.item
  Connections {
    target: appGrid
    function onOpenedChanged() { if (appGrid && !appGrid.opened) root.appGridLoaded = false }
  }

  QtObject {
    id: overlayStackService
    property string raisedModule: ""
  }
  Component { id: qNoteComponent; QNote { stackService: overlayStackService } }
  Loader {
    id: qNoteLoader
    active: root.qNoteLoaded && !root.screenDimmed
    sourceComponent: qNoteComponent
    onLoaded: item.open()
  }
  Connections {
    target: qNote
    function onOpenedChanged() { root.syncOpenOverlayState(); root.scheduleQNoteUnload() }
    function onOpenPendingChanged() { root.scheduleQNoteUnload() }
    function onHiddenByHotCornerChanged() { root.syncOpenOverlayState(); root.scheduleQNoteUnload() }
  }

  Component { id: qnowledgeComponent; Qnowledge { stackService: overlayStackService } }
  Loader {
    id: qnowledgeLoader
    active: root.qnowledgeLoaded && !root.screenDimmed
    sourceComponent: qnowledgeComponent
    onLoaded: item.open()
  }
  Connections {
    target: qnowledge
    function onOpenedChanged() { root.syncOpenOverlayState(); root.scheduleQnowledgeUnload() }
    function onOpenPendingChanged() { root.scheduleQnowledgeUnload() }
    function onHiddenByHotCornerChanged() { root.syncOpenOverlayState(); root.scheduleQnowledgeUnload() }
  }

  HyprlandFocusGrab {
    active: root.opened
    windows: (popupLoader.item ? [popupLoader.item] : [])
      .concat(root.hotCornerService && root.hotCornerService.hotzoneWindows
        ? root.hotCornerService.hotzoneWindows : [])
    onCleared: root.close()
  }

  Loader { id: popupLoader; active: root.opened && !root.screenDimmed; sourceComponent: popupComponent }
  Component {
    id: popupComponent
    Ui.PopupCard {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    triggerMode: "hover"
    centerOnBar: false
    padding: root.expanded ? Style.spacing.popupPadding : 0
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    contentWidth: popup.fittedContentWidth(root.expanded ? Style.space(280) : Style.space(312))
    contentHeight: popup.fittedContentHeight(content.implicitHeight)
    onContainsMouseChanged: if (containsMouse) root.pointerVisited = true

    Column {
      id: content
      width: parent.width
      spacing: Style.space(12)

      Item {
        visible: !root.expanded
        width: parent.width
        implicitHeight: compactActions.height

        Grid {
          id: compactActions
          property real slotSize: Style.space(29)
          property real slotGap: Style.space(2)
          anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
          }
          width: slotSize * 9 + slotGap * 8
          height: slotSize
          columns: 9
          flow: Grid.LeftToRight
          columnSpacing: slotGap
          rowSpacing: slotGap

          Repeater {
          model: [
            { label: "Close app", kind: "close", icon: "close" },
            { label: "30%", kind: "preset", percent: 30, glyph: root.compactFramedGlyphFor(30) },
            { label: "Narrow " + root.narrowPercent + "%", kind: "narrow", percent: root.narrowPercent, glyph: root.compactFramedGlyphFor(root.narrowPercent) },
            { label: "Normal " + root.normalPercent + "%", kind: "normal", percent: root.normalPercent, glyph: root.compactFramedGlyphFor(root.normalPercent) },
            { label: "Wide " + root.widePercent + "%", kind: "wide", percent: root.widePercent, glyph: root.compactFramedGlyphFor(root.widePercent) },
            { label: "Full width", kind: "fullwidth", percent: 100, icon: "fullwidth" },
            { label: "Fullscreen", kind: "fullscreen", fullscreen: true, glyph: "compact_rect_fullscreen_framed.png" },
            { label: "Center focused", kind: "center", icon: "center" },
            { label: "Settings", kind: "settings", icon: "settings" },
          ]

          delegate: Rectangle {
            id: actionButton
            required property var modelData
            readonly property bool selectedPreset: modelData.percent !== undefined && !modelData.fullscreen
              && root.selectedPresetPercent === Number(modelData.percent)
            width: compactActions.slotSize
            height: compactActions.slotSize
            visible: modelData.kind !== "close" || root.canOpen
            opacity: modelData.kind === "spacer" ? 0 : 1
            readonly property real glyphExtent: modelData.kind === "close" ? Style.space(20) : (modelData.kind === "settings" ? Style.space(16) : Style.space(25))
            radius: Style.cornerRadius
            color: selectedPreset ? Commons.Color.accent
              : (actionMouse.containsMouse ? Style.hoverFillFor(root.iconForeground, Commons.Color.accent) : "transparent")
            border.width: selectedPreset ? Style.normalBorderWidth : 0
            border.color: Commons.Color.accent
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            Text {
              anchors.centerIn: parent
              visible: modelData.kind === "settings"
              text: "󰒓"
              color: root.iconForeground
              font.family: Style.font.family
              font.pixelSize: actionButton.glyphExtent
            }

            Image {
              anchors.centerIn: parent
              width: actionButton.glyphExtent
              height: actionButton.glyphExtent
              visible: modelData.kind === "center"
              source: Qt.resolvedUrl("assets/compact_column_control_frame.png")
              fillMode: Image.Stretch
              smooth: true
              layer.enabled: true
              layer.effect: MultiEffect {
                colorization: 1.0
                colorizationColor: root.iconForeground
              }
            }

            Canvas {
              id: actionCanvas
              anchors.centerIn: parent
              width: actionButton.glyphExtent
              height: actionButton.glyphExtent
              visible: modelData.kind !== "spacer" && modelData.kind !== "settings"
                && !modelData.glyph
              property var action: modelData
              onActionChanged: requestPaint()
              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                if (!action || action.kind === "spacer") return
                ctx.scale(width / 24, height / 24)
                ctx.strokeStyle = actionButton.selectedPreset ? Commons.Color.popups.background.toString() : root.iconForeground.toString()
                ctx.lineWidth = action.icon === "close" ? 1.8 : 1.7
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                if (action.icon === "fullwidth") ctx.strokeRect(1.5, 1.5, 21, 21)
                else if (action.icon !== "expand" && action.icon !== "close" && action.icon !== "center" && action.icon !== "apps" && action.icon !== "settings") ctx.strokeRect(1.5, 1.5, 21, 21)

                if (action.icon === "fullscreen") {
                  ctx.beginPath()
                  ctx.moveTo(8, 1.5); ctx.lineTo(1.5, 1.5); ctx.lineTo(1.5, 8)
                  ctx.moveTo(16, 1.5); ctx.lineTo(22.5, 1.5); ctx.lineTo(22.5, 8)
                  ctx.moveTo(1.5, 16); ctx.lineTo(1.5, 22.5); ctx.lineTo(8, 22.5)
                  ctx.moveTo(22.5, 16); ctx.lineTo(22.5, 22.5); ctx.lineTo(16, 22.5)
                  ctx.stroke()
                } else if (action.icon === "expand") {
                  ctx.beginPath()
                  ctx.moveTo(10, 10); ctx.lineTo(3.5, 3.5)
                  ctx.moveTo(3.5, 3.5); ctx.lineTo(8, 3.5)
                  ctx.moveTo(3.5, 3.5); ctx.lineTo(3.5, 8)
                  ctx.moveTo(14, 10); ctx.lineTo(20.5, 3.5)
                  ctx.moveTo(20.5, 3.5); ctx.lineTo(16, 3.5)
                  ctx.moveTo(20.5, 3.5); ctx.lineTo(20.5, 8)
                  ctx.moveTo(10, 14); ctx.lineTo(3.5, 20.5)
                  ctx.moveTo(3.5, 20.5); ctx.lineTo(8, 20.5)
                  ctx.moveTo(3.5, 20.5); ctx.lineTo(3.5, 16)
                  ctx.moveTo(14, 14); ctx.lineTo(20.5, 20.5)
                  ctx.moveTo(20.5, 20.5); ctx.lineTo(16, 20.5)
                  ctx.moveTo(20.5, 20.5); ctx.lineTo(20.5, 16)
                  ctx.stroke()
                } else if (action.icon === "close") {
                  ctx.beginPath()
                  ctx.arc(12, 12, 9, 0, Math.PI * 2)
                  ctx.stroke()
                  ctx.beginPath()
                  ctx.moveTo(8, 8); ctx.lineTo(16, 16)
                  ctx.moveTo(16, 8); ctx.lineTo(8, 16)
                  ctx.stroke()
                } else if (action.icon === "fullwidth" || action.icon === "center") {
                  ctx.lineWidth = 1.7
                  ctx.beginPath()
                  if (action.icon === "fullwidth") {
                    // ⮜-⮞: arrows point outward, with a short center dash.
                    ctx.moveTo(1, 12); ctx.lineTo(10, 12)
                    ctx.moveTo(5, 7); ctx.lineTo(1, 12); ctx.lineTo(5, 17)
                    ctx.moveTo(14, 12); ctx.lineTo(23, 12)
                    ctx.moveTo(19, 7); ctx.lineTo(23, 12); ctx.lineTo(19, 17)
                    ctx.moveTo(10.8, 15); ctx.lineTo(13.2, 15)
                  } else {
                    // ⮞_⮜: arrows point inward, with a short center underscore.
                    ctx.moveTo(1, 12); ctx.lineTo(10, 12)
                    ctx.moveTo(7, 9); ctx.lineTo(10, 12); ctx.lineTo(7, 15)
                    ctx.moveTo(23, 12); ctx.lineTo(14, 12)
                    ctx.moveTo(17, 9); ctx.lineTo(14, 12); ctx.lineTo(17, 15)
                    ctx.moveTo(10.8, 15); ctx.lineTo(13.2, 15)
                  }
                  ctx.stroke()
                } else if (action.icon === "apps") {
                  // The Apps glyph is rendered below.
                } else {
                  var ratio = action.kind === "fullwidth" ? 1 : Number(action.percent) / 100
                  if (action.kind === "fullwidth") {
                    ctx.strokeRect(2, 7, 20, 10)
                  } else {
                    var windowWidth = 18 * ratio
                    var x = 3 + (18 - windowWidth) / 2
                    ctx.strokeRect(x, 5, windowWidth, 9)
                    ctx.font = "bold 5px sans-serif"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillStyle = actionButton.selectedPreset ? Commons.Color.popups.background.toString() : root.iconForeground.toString()
                    ctx.fillText(Math.round(Number(action.percent)) + "%", 12, 19.5)
                  }
                }
              }
            }

            Image {
              anchors.centerIn: parent
              width: actionButton.glyphExtent
              height: actionButton.glyphExtent
              visible: !!modelData.glyph
              source: modelData.glyph ? Qt.resolvedUrl("assets/" + modelData.glyph) : ""
              fillMode: Image.Stretch
              smooth: true
              layer.enabled: true
              layer.effect: MultiEffect {
                colorization: 1.0
                colorizationColor: actionButton.selectedPreset ? Commons.Color.popups.background : root.iconForeground
              }
            }

            Text {
              anchors.centerIn: parent
              visible: false
              text: "󰀻"
              color: root.iconForeground
              font.family: Style.font.family
              font.pixelSize: Style.space(28)
            }

            MouseArea {
              id: actionMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              enabled: modelData.kind !== "spacer"
              onClicked: {
                if (modelData.kind === "spacer") return
                if (modelData.kind === "settings") root.openMoreOptions()
                else if (modelData.kind === "close") root.closeFocusedApp()
                else if (modelData.fullscreen) root.applyFullscreen()
                else if (modelData.kind === "center") root.applyCenterFocused()
                else root.applyColumn(modelData.percent)
              }
            }

          }
        }

        }

      }

      Text {
        visible: root.expanded
        text: "Hot corners"
        textFormat: Text.PlainText
        color: root.foreground
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Row {
        visible: root.expanded
        enabled: root.hotCornerConfigLoaded
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: Style.space(112)
          height: Style.space(36)
          text: "Size  " + root.hotCornerSize + "px"
          color: root.foreground
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
          verticalAlignment: Text.AlignVCenter
        }

        Ui.PanelSlider {
          width: parent.width - Style.space(120)
          bar: root.bar
          minimum: 1
          maximum: 32
          step: 1
          integer: true
          value: root.hotCornerSize
          onMoved: function(nextValue) { root.setHotCornerSize(nextValue) }
        }
      }

      Row {
        visible: root.expanded
        enabled: root.hotCornerConfigLoaded
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: Style.space(112)
          height: Style.space(36)
          text: "Delay  " + root.hotCornerDelayMs + "ms"
          color: root.foreground
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
          verticalAlignment: Text.AlignVCenter
        }

        Ui.PanelSlider {
          width: parent.width - Style.space(120)
          bar: root.bar
          minimum: 0
          maximum: 1000
          step: 10
          integer: true
          value: root.hotCornerDelayMs
          onMoved: function(nextValue) { root.setHotCornerDelay(nextValue) }
        }
      }

      Repeater {
        visible: root.expanded
        enabled: root.hotCornerConfigLoaded
        model: ["top-left", "top-right", "bottom-left", "bottom-right"]

        delegate: Row {
          required property string modelData
          visible: root.expanded
          width: content.width
          spacing: Style.space(8)

          Text {
            width: Style.space(112)
            height: Style.space(36)
            text: modelData.replace("-", " ").replace(/^./, function(c) { return c.toUpperCase() })
            color: root.foreground
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.caption
            verticalAlignment: Text.AlignVCenter
          }

          Ui.Button {
            width: parent.width - Style.space(120)
            text: root.hotCornerActionLabel(modelData)
            foreground: root.foreground
            onClicked: root.cycleHotCornerAction(modelData)
          }
        }
      }

      Row {
        visible: root.expanded
        width: parent.width
        spacing: Style.space(8)

        Repeater {
          model: 3

          delegate: Ui.BorderSurface {
            required property int index
            readonly property string key: ["narrow", "normal", "wide"][index]
            readonly property string label: ["Narrow", "Normal", "Wide"][index]
            readonly property int percent: index === 0 ? root.narrowPercent
              : (index === 1 ? root.normalPercent : root.widePercent)
            width: (content.width - Style.space(16)) / 3
            height: Style.space(112)
            radius: Style.cornerRadius
            color: Commons.Color.popups.background
            borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)

            Column {
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(4)

              Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Style.space(38)
                height: Style.space(38)
                source: Qt.resolvedUrl("assets/" + root.framedGlyphFor(parent.parent.percent))
                fillMode: Image.PreserveAspectFit
                smooth: true
              }

              Ui.Button {
                width: parent.width
                text: parent.parent.label + "  " + parent.parent.percent + "%"
                foreground: root.foreground
                onClicked: root.applyColumn(parent.parent.percent)
              }

              Ui.PanelSlider {
                width: parent.width
                bar: root.bar
                minimum: 25
                maximum: 100
                step: 1
                integer: true
                value: parent.parent.percent
                onMoved: function(nextValue) { root.setPercent(parent.parent.key, nextValue) }
              }
            }
          }
        }
      }

    }
  }
  }


  Timer {
    interval: 3000
    running: root.opened && !root.expanded && root.pointerVisited
      && !button.tooltipHovered && !(popupLoader.item && popupLoader.item.containsMouse)
    onTriggered: {
      if (root.opened && !root.expanded && root.pointerVisited
          && !button.tooltipHovered && !(popupLoader.item && popupLoader.item.containsMouse)) root.close()
    }
  }

}
