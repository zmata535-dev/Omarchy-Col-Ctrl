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
  moduleName: "io.github.zmata535-dev.column-control"

  property bool opened: false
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
  readonly property real contentInset: root.expanded ? Style.spacing.popupPadding : 0
  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/column-width.json"
  readonly property string hotCornerConfigPath: Quickshell.env("HOME") + "/.config/omarchy/hot-corners.json"
  property bool screenDimmed: false
  property bool barGrayActive: false
  readonly property color foreground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property color iconForeground: Commons.Color.popups.text
  property var hotCornerService: null
  readonly property bool canOpen: !screenDimmed && !barGrayActive
    && isNormalTarget(currentTarget(), Hyprland.focusedWorkspace)
  readonly property color indicatorForeground: canOpen
    ? (bar ? bar.barForeground : Commons.Color.bar.text)
    : Commons.Color.muted
  property int hotCornerSize: 6
  property int hotCornerDelayMs: 120
  property bool hotCornerConfigLoaded: false
  property var hotCorners: ({ "top-left": { action: "toggle-column-control" } })
  function clampPercent(value) { return Math.max(25, Math.min(100, Math.round(Number(value) || 50))) }
  function drawActionGlyph(ctx, action, width, height, selected, colorOverride) {
    if (!ctx || !action) return
    ctx.clearRect(0, 0, width, height)
    ctx.save()
    ctx.scale(width / 24, height / 24)
    var primary = selected ? Commons.Color.popups.background.toString()
      : String(colorOverride || root.iconForeground)
    var muted = selected ? primary : Style.hoverFillFor(primary, Commons.Color.accent)
    ctx.lineWidth = 1.7
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.strokeStyle = primary
    ctx.fillStyle = primary

    if (action.kind === "close") {
      ctx.beginPath()
      ctx.moveTo(7, 7); ctx.lineTo(17, 17)
      ctx.moveTo(17, 7); ctx.lineTo(7, 17)
      ctx.stroke()
    } else if (action.kind === "preset") {
      var ratio = Math.max(0.25, Math.min(1, Number(action.percent) / 100))
      ctx.strokeStyle = muted
      ctx.lineWidth = 1.35
      ctx.strokeRect(2.5, 3.5, 19, 17)
      ctx.strokeStyle = primary
      ctx.lineWidth = 1.8
      var windowWidth = 16 * ratio
      ctx.strokeRect(4 + (16 - windowWidth) / 2, 6, windowWidth, 12)
    } else if (action.kind === "fullwidth") {
      ctx.strokeRect(4, 5, 16, 14)
      ctx.beginPath()
      ctx.moveTo(4, 12); ctx.lineTo(1.5, 12)
      ctx.lineTo(4, 9.5); ctx.moveTo(1.5, 12); ctx.lineTo(4, 14.5)
      ctx.moveTo(20, 12); ctx.lineTo(22.5, 12)
      ctx.lineTo(20, 9.5); ctx.moveTo(22.5, 12); ctx.lineTo(20, 14.5)
      ctx.stroke()
    } else if (action.kind === "fullscreen") {
      ctx.beginPath()
      ctx.moveTo(9, 3); ctx.lineTo(3, 3); ctx.lineTo(3, 9)
      ctx.moveTo(15, 3); ctx.lineTo(21, 3); ctx.lineTo(21, 9)
      ctx.moveTo(3, 15); ctx.lineTo(3, 21); ctx.lineTo(9, 21)
      ctx.moveTo(21, 15); ctx.lineTo(21, 21); ctx.lineTo(15, 21)
      ctx.stroke()
    } else if (action.kind === "center") {
      ctx.strokeStyle = muted
      ctx.lineWidth = 1.35
      ctx.strokeRect(2.5, 4, 19, 16)
      ctx.strokeStyle = primary
      ctx.lineWidth = 1.8
      ctx.strokeRect(8, 6.5, 8, 11)
      ctx.beginPath()
      ctx.moveTo(4, 12); ctx.lineTo(7, 12); ctx.lineTo(5.5, 10.5)
      ctx.moveTo(7, 12); ctx.lineTo(5.5, 13.5)
      ctx.moveTo(20, 12); ctx.lineTo(17, 12); ctx.lineTo(18.5, 10.5)
      ctx.moveTo(17, 12); ctx.lineTo(18.5, 13.5)
      ctx.stroke()
    }
    ctx.restore()
  }
  function isFloatingWindow(target) {
    if (!target) return false
    var ipc = target.lastIpcObject
    var floating = ipc && ipc.floating !== undefined ? ipc.floating : target.floating
    return floating === true || floating === 1 || floating === "1" || floating === "true"
  }
  function hasFloatingState(target) {
    var ipc = target ? target.lastIpcObject : null
    var value = ipc && ipc.floating !== undefined ? ipc.floating : (target ? target.floating : undefined)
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
      // During shell startup the Wayland active surface can be available
      // before its Hyprland toplevel mapping. Use Hyprland's active client
      // until the mapping catches up so the indicator can become ready.
      return Hyprland.activeToplevel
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
    if (screenDimmed || barGrayActive) return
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
    if (screenDimmed || barGrayActive) return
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
    if (screenDimmed || barGrayActive) return
    close()
    Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "openApps"])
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
  function suspendForDim() { close() }
  onScreenDimmedChanged: if (screenDimmed) suspendForDim()
  onBarGrayActiveChanged: if (barGrayActive) suspendForDim()
  function toggle() {
    if (screenDimmed || barGrayActive) return
    if (opened || openRetry.running) close()
    else open()
  }
  function openCompact() {
    if (screenDimmed || barGrayActive) return
    if (opened) {
      if (expanded) {
        expanded = false
        pointerVisited = false
        actionTriggered = false
      }
      return
    }
    if (!openRetry.running) open()
  }
  function toggleCompact() {
    if (screenDimmed || barGrayActive) return
    if (opened && expanded) {
      expanded = false
      pointerVisited = false
      actionTriggered = false
    } else if (opened || openRetry.running) {
      close()
    } else {
      open()
    }
  }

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
    if (action === "open-qmenu") return "Menu"
    if (action === "show-desktop") return "Desktop"
    if (action === "focus-left") return "Left"
    if (action === "focus-right") return "Right"
    if (action === "center-focused") return "Center"
    if (action === "close-focused") return "Close app"
    if (action === "command") return "Command"
    return "Off"
  }
  function cycleHotCornerAction(key) {
    var order = ["disabled", "open-column-control", "toggle-column-control", "open-qmenu", "show-desktop", "focus-left", "focus-right", "center-focused", "close-focused"]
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
  }

  Timer {
    id: startupRefresh
    interval: 150
    repeat: true
    running: !root.screenDimmed && !root.barGrayActive
      && !root.canOpen && root.startupRefreshCount < 40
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
      var target = root.currentTarget()
      if (root.isNormalTarget(target, Hyprland.focusedWorkspace)) {
        root.targetAddress = String(target.address)
      } else if (!root.actionTriggered && root.targetAddress) {
        root.close()
      }
    }
  }

  Timer {
    id: openRetry
    interval: 125
    repeat: false
    onTriggered: root.open()
  }

  Timer {
    id: closeFocusCheck
    interval: 100
    repeat: true
    onTriggered: root.checkFocusAfterClose()
  }

  visible: !root.barGrayActive
  implicitWidth: root.barGrayActive ? 0 : button.implicitWidth
  implicitHeight: root.barGrayActive ? 0 : button.implicitHeight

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
    active: root.opened && !root.screenDimmed && !root.barGrayActive
    tooltipText: "Open ColumnControl · Right-click to center focused window"
    onTooltipHoveredChanged: if (tooltipHovered) root.pointerVisited = true
    onPressed: function(button) {
      if (button === Qt.LeftButton) root.open()
      else if (button === Qt.RightButton) root.centerFocusedWindow()
    }
  }


  IpcHandler {
    target: root.moduleName
    function setBarGrayActive(value: string): void { root.barGrayActive = value === "true" }
    function setScreenDimmed(value: string): void { root.screenDimmed = value === "true" }
    function open(): void { if (!root.screenDimmed && !root.barGrayActive) root.open() }
    function openMoreOptions(): void { if (!root.screenDimmed && !root.barGrayActive) root.openMoreOptions() }
    function openApps(): void { if (!root.screenDimmed && !root.barGrayActive) root.openApps() }
    function openQNote(): void { if (!root.screenDimmed && !root.barGrayActive) Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "openQNote"]) }
    function toggleQNote(): string {
      if (root.screenDimmed || root.barGrayActive) return "disabled"
      Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "toggleQNote"])
      return "requested"
    }
    function openQnowledge(): void { if (!root.screenDimmed && !root.barGrayActive) Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "openQnowledge"]) }
    function toggleQnowledge(): string {
      if (root.screenDimmed || root.barGrayActive) return "disabled"
      Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "toggleQnowledge"])
      return "requested"
    }
    function toggleOpenOverlayVisibility(): string {
      if (root.screenDimmed || root.barGrayActive) return "disabled"
      Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "toggleOpenOverlayVisibility"])
      return "requested"
    }
    function hideVisibleOverlaysFromHotEdge(): void { if (!root.screenDimmed && !root.barGrayActive) Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "hideVisibleOverlaysFromHotEdge"]) }
    function showQNoteFromHotEdge(): void { if (!root.screenDimmed && !root.barGrayActive) Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "showQNoteFromHotEdge"]) }
    function showQnowledgeFromHotEdge(): void { if (!root.screenDimmed && !root.barGrayActive) Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "showQnowledgeFromHotEdge"]) }
    function close(): void { root.close() }
    function closeForExternalAction(): void { if (root.opened) root.close() }
    function toggle(): void { root.toggle() }
    function openCompact(): void { if (!root.screenDimmed && !root.barGrayActive) root.openCompact() }
    function toggleCompact(): void { if (!root.screenDimmed && !root.barGrayActive) root.toggleCompact() }
    function stepPreset(direction: int): void {
      var target = root.currentTarget()
      if (root.barGrayActive || root.screenDimmed || !root.opened
          || !root.isNormalTarget(target, Hyprland.focusedWorkspace)) return
      root.targetAddress = String(target.address)
      root.cyclePreset(direction < 0 ? -1 : 1)
    }
  }

  // Dim-It addresses service plugins with the `.service` suffix. Keep that
  // endpoint alongside the bar-widget IPC target so the indicator's disabled
  // state is synchronized during dim and bar-gray transitions.
  IpcHandler {
    target: "io.github.zmata535-dev.column-control.service"
    function setBarGrayActive(value: string): void { root.barGrayActive = value === "true" }
    function setScreenDimmed(value: string): void { root.screenDimmed = value === "true" }
  }

  HyprlandFocusGrab {
    active: root.opened
    windows: (popupLoader.item ? [popupLoader.item] : [])
      .concat(root.hotCornerService && root.hotCornerService.hotzoneWindows
        ? root.hotCornerService.hotzoneWindows : [])
    onCleared: Qt.callLater(function() {
      if (root.opened) root.close()
    })
  }

  Loader {
    id: popupLoader
    active: root.opened && !root.screenDimmed && !root.barGrayActive
    sourceComponent: popupComponent
  }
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
    padding: 0
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    contentWidth: popup.fittedContentWidth(root.expanded ? Style.space(280) : Style.space(312))
    contentHeight: popup.fittedContentHeight(content.implicitHeight + root.contentInset * 2)
    onContainsMouseChanged: if (containsMouse) root.pointerVisited = true

    Rectangle {
      anchors.fill: parent
      z: -1
      color: root.bar ? root.bar.background : Commons.Color.bar.background
      radius: Math.max(0, Style.cornerRadius - Style.normalBorderWidth)
    }

    Column {
      id: content
      x: root.contentInset
      y: root.contentInset
      width: parent.width - root.contentInset * 2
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
            { label: "Close app", kind: "close" },
            { label: "30%", kind: "preset", percent: 30 },
            { label: "Narrow " + root.narrowPercent + "%", kind: "preset", percent: root.narrowPercent },
            { label: "Normal " + root.normalPercent + "%", kind: "preset", percent: root.normalPercent },
            { label: "Wide " + root.widePercent + "%", kind: "preset", percent: root.widePercent },
            { label: "Full width", kind: "fullwidth", percent: 100 },
            { label: "Fullscreen", kind: "fullscreen", fullscreen: true },
            { label: "Center focused", kind: "center" },
            { label: "Settings", kind: "settings" },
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
            readonly property real glyphExtent: modelData.kind === "close" ? Style.space(20) : Style.space(23)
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
              font.pixelSize: Style.space(16)
            }

            Canvas {
              id: actionCanvas
              anchors.centerIn: parent
              width: actionButton.glyphExtent
              height: actionButton.glyphExtent
              visible: modelData.kind !== "settings"
              property var action: modelData
              property bool selected: actionButton.selectedPreset
              property color glyphColor: root.iconForeground
              onActionChanged: requestPaint()
              onSelectedChanged: requestPaint()
              onGlyphColorChanged: requestPaint()
              onPaint: root.drawActionGlyph(getContext("2d"), action, width, height, selected, glyphColor)
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()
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

              Canvas {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Style.space(38)
                height: Style.space(38)
                property int percentValue: parent.parent.percent
                property bool selected: root.selectedPresetPercent === percentValue
                property color glyphColor: root.iconForeground
                onPercentValueChanged: requestPaint()
                onSelectedChanged: requestPaint()
                onGlyphColorChanged: requestPaint()
                onPaint: root.drawActionGlyph(getContext("2d"),
                  { kind: "preset", percent: percentValue }, width, height, selected, glyphColor)
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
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
