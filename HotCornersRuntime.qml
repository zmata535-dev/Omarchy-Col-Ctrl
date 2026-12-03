import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Hot corners for the Omarchy shell. Pushing the pointer into a configured
// screen corner runs an action — showing the desktop, or any command you like.
//
// The trigger is an invisible layer-shell window a few pixels square, pinned to
// each corner of each screen, with a HoverHandler on it. The compositor tells us
// when the pointer arrives, so nothing polls the cursor position and nothing
// runs between visits to a corner.
//
// Settings live in ~/.config/omarchy/hot-corners.json so they survive
// `omarchy plugin update`, and are re-read the moment that file changes.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null
  property bool barGrayActive: false

  // The helper ships alongside this file, so it resolves wherever the plugin is
  // installed. Qt.resolvedUrl gives a file:// URL; exec needs a plain path.
  readonly property string showDesktopScript: {
    var u = Qt.resolvedUrl("show-desktop").toString()
    return u.indexOf("file://") === 0 ? u.substring(7) : u
  }

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/hot-corners.json"
  readonly property var cornerKeys: ["top-left", "top-right", "bottom-left", "bottom-right"]

  readonly property int defaultSize: 8
  readonly property int defaultDelayMs: 120
  property bool cornerMenuOpen: false
  property bool qNoteOpened: false
  property bool qnowledgeOpened: false
  property bool qNoteHidden: false
  property bool qnowledgeHidden: false
  property double rightEdgeLastTriggeredAt: 0
  property bool cornerMenuPointerInside: false
  property string cornerMenuFocusAddress: ""
  function defaultCorners() {
    return {
      "top-left": { action: "toggle-column-control" },
      "top-right": { action: "open-column-control-menu" },
      "bottom-left": { action: "focus-left" },
      "bottom-right": { action: "focus-right" }
    }
  }

  property int cornerSize: defaultSize
  property int triggerDelayMs: defaultDelayMs
  property var corners: defaultCorners()
  property var hotzoneWindows: []
  readonly property string focusedWindowAddress: {
    var active = ToplevelManager.activeToplevel
    if (!active) return ""
    var windows = Hyprland.toplevels.values
    for (var i = 0; i < windows.length; i++)
      if (windows[i].wayland === active) return String(windows[i].address || "")
    return ""
  }
  readonly property var workspaceGroupColors: [
    "#F2A6A6", "#F3C18A", "#E9D77B", "#A9D4A5",
    "#91D7D9", "#A9B9F0", "#C4A7E8", "#E6A9D2"
  ]

  function workspaceGroupColor(workspaceId, groupIndex) {
    var baseIndex = Math.abs(Number(workspaceId) * 17 + 3) % workspaceGroupColors.length
    var contrastingStep = 3
    var index = (baseIndex + Number(groupIndex) * contrastingStep) % workspaceGroupColors.length
    return workspaceGroupColors[index]
  }

  function runningAppsForScreen(screen) {
    var monitor = Hyprland.monitorFor(screen)
    var windows = Hyprland.toplevels.values
    var groupsByWorkspace = ({})
    var groups = []
    for (var i = 0; i < windows.length; i++) {
      var window = windows[i]
      var wayland = window.wayland
      if (!wayland || wayland.parent || !wayland.appId) continue
      var workspace = window.workspace
      var windowMonitor = workspace && workspace.monitor ? workspace.monitor : window.monitor
      if (monitor && windowMonitor && windowMonitor.name !== monitor.name) continue

      var workspaceId = workspace ? Number(workspace.id) : -1
      var workspaceKey = String(workspaceId)
      var group = groupsByWorkspace[workspaceKey]
      if (!group) {
        group = {
          id: workspaceId,
          name: workspace ? String(workspace.name || workspace.id) : "Other",
          apps: [],
          appById: ({})
        }
        groupsByWorkspace[workspaceKey] = group
        groups.push(group)
      }

      var appId = String(wayland.appId)
      var ipc = window.lastIpcObject
      var floatingValue = ipc ? ipc.floating : window.floating
      var isFloating = floatingValue === true || floatingValue === 1
        || floatingValue === "1" || floatingValue === "true"
      if (group.appById[appId]) {
        var duplicate = group.appById[appId]
        if (isFloating) duplicate.floating = true
        var duplicateAddress = String(window.address || "")
        if (duplicateAddress && duplicate.windowAddresses.indexOf(duplicateAddress) < 0)
          duplicate.windowAddresses.push(duplicateAddress)
        continue
      }
      var entry = DesktopEntries.heuristicLookup(appId)
      var iconName = entry && entry.icon ? entry.icon : appId
      var at = window.lastIpcObject && window.lastIpcObject.at ? window.lastIpcObject.at : [0, 0]
      var app = {
        key: appId,
        workspaceId: workspaceId,
        windowAddresses: [String(window.address || "")],
        floating: isFloating,
        icon: Quickshell.iconPath(iconName, true),
        title: String(wayland.title || appId),
        screenX: Number(at[0]) || 0
      }
      group.apps.push(app)
      group.appById[appId] = app
    }

    groups.sort(function(a, b) {
      var aNumeric = /^-?\d+$/.test(a.name)
      var bNumeric = /^-?\d+$/.test(b.name)
      if (aNumeric !== bNumeric) return aNumeric ? 1 : -1
      if (!aNumeric && a.name !== b.name) return a.name < b.name ? -1 : 1
      return a.id - b.id
    })
    var result = []
    for (var g = 0; g < groups.length; g++) {
      var current = groups[g]
      current.apps.sort(function(a, b) {
        if (a.floating !== b.floating) return a.floating ? -1 : 1
        return a.screenX - b.screenX
      })
      if (g > 0) result.push({ workspaceGap: true })
      var groupColor = root.workspaceGroupColor(current.id, g)
      var groupWidth = current.apps.length * 30 + Math.max(0, current.apps.length - 1) * 6
      for (var a = 0; a < current.apps.length; a++) {
        current.apps[a].workspaceGroupStart = a === 0
        current.apps[a].workspaceGroupWidth = groupWidth
        current.apps[a].workspaceGroupColor = groupColor
        result.push(current.apps[a])
      }
    }
    return result
  }

  function focusApp(appId, workspaceId) {
    var windows = Hyprland.toplevels.values
    for (var i = 0; i < windows.length; i++) {
      var toplevel = windows[i]
      var wayland = toplevel.wayland
      if (wayland && !wayland.parent && String(wayland.appId || "") === appId
          && Number(toplevel.workspace ? toplevel.workspace.id : -1) === Number(workspaceId)) {
        var workspace = toplevel.workspace
        if (workspace && !workspace.active) workspace.activate()
        wayland.activate()
        return
      }
    }
  }

  function launchApp(appId) {
    var entry = DesktopEntries.heuristicLookup(String(appId || ""))
    if (!entry || entry.noDisplay || !entry.id || !entry.command || entry.command.length === 0) return
    var appLibrary = root.shell && root.shell.appLibrary ? root.shell.appLibrary : null
    if (appLibrary && typeof appLibrary.launch === "function")
      appLibrary.launch(entry.id, String(entry.name || entry.id))
    else if (typeof entry.execute === "function")
      entry.execute()
  }

  function closeAppWindow(appId, workspaceId) {
    var windows = Hyprland.toplevels.values
    for (var i = 0; i < windows.length; i++) {
      var toplevel = windows[i]
      var wayland = toplevel.wayland
      if (wayland && !wayland.parent && String(wayland.appId || "") === String(appId)
          && Number(toplevel.workspace ? toplevel.workspace.id : -1) === Number(workspaceId)) {
        wayland.close()
        return
      }
    }
  }

  function registerHotzone(window) {
    if (!window || hotzoneWindows.indexOf(window) >= 0) return
    hotzoneWindows = hotzoneWindows.concat([window])
  }
  function unregisterHotzone(window) {
    hotzoneWindows = hotzoneWindows.filter(function(candidate) { return candidate !== window })
  }

  function applyConfig(raw) {
    var parsed = null
    if (raw && String(raw).trim() !== "") {
      try { parsed = JSON.parse(raw) } catch (e) { parsed = null }
    }
    if (!parsed || typeof parsed !== "object") {
      root.cornerSize = root.defaultSize
      root.triggerDelayMs = root.defaultDelayMs
      root.corners = root.defaultCorners()
      return
    }
    root.cornerSize = (typeof parsed.size === "number" && parsed.size > 0)
      ? Math.round(parsed.size) : root.defaultSize
    root.triggerDelayMs = (typeof parsed.delayMs === "number" && parsed.delayMs >= 0)
      ? Math.round(parsed.delayMs) : root.defaultDelayMs
    root.corners = (parsed.corners && typeof parsed.corners === "object")
      ? parsed.corners : {}
  }

  // A corner may be given as a bare action string or as an object.
  function entryFor(key) {
    var e = root.corners ? root.corners[key] : null
    if (!e) return null
    if (typeof e === "string") return { action: e }
    if (typeof e === "object") return e
    return null
  }

  function trigger(key) {
    var e = root.entryFor(key)
    if (!e) return
    if (e.action === "open-column-control") {
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "zm.column-control"])
    } else if (e.action === "toggle-column-control") {
      Quickshell.execDetached(["omarchy-shell", "zm.column-control", "toggle"])
    } else if (e.action === "open-column-control-menu") {
      root.cornerMenuOpen = !root.cornerMenuOpen
      if (root.cornerMenuOpen) {
        var focused = root.currentTarget()
        root.cornerMenuFocusAddress = focused && focused.address ? String(focused.address) : ""
      } else {
        root.cornerMenuFocusAddress = ""
        root.cornerMenuPointerInside = false
        cornerMenuAutohide.stop()
      }
    } else if (e.action === "focus-left") {
      Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ direction = 'l' })"])
    } else if (e.action === "focus-right") {
      Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ direction = 'r' })"])
    } else if (e.action === "center-focused") {
      Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.layout('center')"])
    } else if (e.action === "close-focused") {
      if (Hyprland.activeToplevel)
        Quickshell.execDetached(["hyprctl", "dispatch", "closewindow", "active"])
    } else if (e.action === "show-desktop") {
      Quickshell.execDetached([root.showDesktopScript])
    } else if (e.action === "command" && Array.isArray(e.command) && e.command.length > 0) {
      // An argument list, never a shell string: nothing is word-split or globbed.
      Quickshell.execDetached(e.command)
    }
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

  function focusedNormalTarget() {
    var target = currentTarget()
    var workspace = Hyprland.focusedWorkspace
    if (!target || !target.address || !workspace || !target.workspace
        || String(target.workspace.id) !== String(workspace.id)) return null
    var ipc = target.lastIpcObject
    var floating = ipc ? ipc.floating : undefined
    if (!(floating === false || floating === 0 || floating === "0" || floating === "false")) return null
    return target
  }

  function closeFocusedApp() {
    var target = focusedNormalTarget()
    if (!target || !target.wayland || typeof target.wayland.close !== "function") return
    target.wayland.close()
    root.cornerMenuOpen = false
    root.cornerMenuPointerInside = false
    cornerMenuAutohide.stop()
  }

  function runCornerMenuAction(action) {
    if (action === "close") closeFocusedApp()
    else if (action === "apps") {
      Quickshell.execDetached(["omarchy-shell", "zm.column-control", "openApps"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    } else if (action === "more") {
      Quickshell.execDetached(["omarchy-shell", "zm.column-control", "openMoreOptions"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    } else if (action === "qnote") {
      Quickshell.execDetached(["omarchy-shell", "zm.column-control", "openQNote"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    } else if (action === "qnowledge") {
      Quickshell.execDetached(["omarchy-shell", "zm.column-control", "openQnowledge"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    } else if (action === "omarchy-menu") {
      Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "omarchy.menu", "{\"menu\":\"root\"}"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    } else if (action === "power") {
      Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "omarchy.menu", "{\"menu\":\"system\"}"])
      root.cornerMenuOpen = false
      root.cornerMenuPointerInside = false
      cornerMenuAutohide.stop()
    }
  }

  property FileView configFile: FileView {
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyConfig(text())
    onLoadFailed: root.applyConfig("")
  }

  // The first read can race shell startup, leaving defaults in place until the
  // next write. One delayed reload self-corrects and is a no-op if it was fine.
  Timer {
    interval: 1500
    running: true
    onTriggered: root.configFile.reload()
  }

  Timer {
    id: cornerMenuAutohide
    interval: 3000
    onTriggered: {
      if (root.cornerMenuOpen && !root.cornerMenuPointerInside) root.cornerMenuOpen = false
    }
  }

  Timer {
    interval: 100
    repeat: true
    running: root.cornerMenuOpen && !!root.cornerMenuFocusAddress
    onTriggered: {
      if (root.cornerMenuPointerInside) return
      var focused = root.currentTarget()
      var address = focused && focused.address ? String(focused.address) : ""
      if (address && address !== root.cornerMenuFocusAddress) {
        root.cornerMenuOpen = false
        root.cornerMenuFocusAddress = ""
        root.cornerMenuPointerInside = false
        cornerMenuAutohide.stop()
      }
    }
  }

  Variants {
    model: Quickshell.screens

    Scope {
      id: screenScope
      required property var modelData
      property var appEntries: []

      function refreshAppEntries() {
        if (root.barGrayActive) {
          appEntries = []
          return
        }
        appEntries = root.runningAppsForScreen(modelData)
      }

      Component.onCompleted: refreshAppEntries()

      Timer {
        interval: 350
        repeat: false
        running: !root.barGrayActive
        onTriggered: screenScope.refreshAppEntries()
      }

      Timer {
        id: appEntriesRefresh
        interval: 80
        repeat: false
        running: !root.barGrayActive
        onTriggered: screenScope.refreshAppEntries()
      }

      Connections {
        target: Hyprland
        function onRawEvent(event) {
          var name = event ? String(event.name) : ""
          if (!root.barGrayActive && ["openwindow", "closewindow", "movewindow", "movewindowv2",
               "moveworkspace", "moveworkspacev2", "changefloatingmode",
               "windowtitle", "renameworkspace"].indexOf(name) >= 0)
            appEntriesRefresh.restart()
        }
      }

      Connections {
        target: root
        function onBarGrayActiveChanged() {
          appEntriesRefresh.stop()
          screenScope.refreshAppEntries()
        }
      }

      Instantiator {
        model: root.cornerKeys

        delegate: Scope {
          id: cornerScope
          required property var modelData

          readonly property string key: cornerScope.modelData
          readonly property bool enabled: !!root.entryFor(cornerScope.key)

          Timer {
            id: armTimer
            interval: root.triggerDelayMs
            onTriggered: root.trigger(cornerScope.key)
          }

          PanelWindow {
            id: cornerSensorWindow
            screen: screenScope.modelData
            visible: cornerScope.enabled
            color: "transparent"
            implicitWidth: root.cornerSize
            implicitHeight: root.cornerSize
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            // Keep the tiny trigger surfaces above open popup surfaces so a
            // card cannot consume pointer entry before the corner sees it.
            WlrLayershell.aboveWindows: true
            WlrLayershell.namespace: "omarchy-hot-corner"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            Component.onCompleted: root.registerHotzone(cornerSensorWindow)
            Component.onDestruction: root.unregisterHotzone(cornerSensorWindow)

            anchors {
              left: cornerScope.key.indexOf("left") >= 0
              right: cornerScope.key.indexOf("right") >= 0
              top: cornerScope.key.indexOf("top") >= 0
              bottom: cornerScope.key.indexOf("bottom") >= 0
            }

            Item {
              anchors.fill: parent

              HoverHandler {
                // Arm on arrival, disarm on leave: one fire per visit to the
                // corner, and nothing at all while the pointer is elsewhere.
                onHoveredChanged: {
                  if (cornerScope.key === "top-right") {
                    root.cornerMenuPointerInside = hovered
                    if (hovered) cornerMenuAutohide.stop()
                    else if (root.cornerMenuOpen) cornerMenuAutohide.restart()
                  }
                  if (hovered) armTimer.restart()
                  else armTimer.stop()
                }
              }
            }
          }
        }
      }

      // Only the painted stripe zones respond. The pastel group belongs to QNote;
      // the gray segment belongs to Qnowledge.
      function triggerRightEdgeAction(target) {
        if (!target) return
        if (target === "toggle")
          Quickshell.execDetached(["omarchy-shell", "zm.column-control", "toggleOpenOverlayVisibility"])
        else if (target === "hide-visible")
          Quickshell.execDetached(["omarchy-shell", "zm.column-control", "hideVisibleOverlaysFromHotEdge"])
        else
          Quickshell.execDetached([
            "omarchy-shell", "zm.column-control",
            target === "qnote" ? "showQNoteFromHotEdge" : "showQnowledgeFromHotEdge"
          ])
      }

      PanelWindow {
        id: rightEdgeSensor
        screen: screenScope.modelData
        visible: root.qNoteOpened || root.qnowledgeOpened
        property string target: ""
        function targetForY(y) {
          var qNoteHidden = root.qNoteOpened && root.qNoteHidden
          var qnowledgeHidden = root.qnowledgeOpened && root.qnowledgeHidden
          // If any open module is hidden, only its painted stripe area responds.
          if (!qNoteHidden && !qnowledgeHidden) {
            return (root.qNoteOpened || root.qnowledgeOpened) ? "toggle" : ""
          }
          var count = (qNoteHidden ? 1 : 0) + (qnowledgeHidden ? 1 : 0)
          var startY = (height - count * 120) / 2
          var cursor = startY
          if (qNoteHidden) {
            if (y >= cursor && y < cursor + 120) return "qnote"
            cursor += 120
          }
          if (qnowledgeHidden && y >= cursor && y < cursor + 120) return "qnowledge"
          return (root.qNoteOpened && !root.qNoteHidden)
              || (root.qnowledgeOpened && !root.qnowledgeHidden) ? "hide-visible" : ""
        }
        onVisibleChanged: target = ""
        Component.onCompleted: root.registerHotzone(rightEdgeSensor)
        Component.onDestruction: root.unregisterHotzone(rightEdgeSensor)
        color: "transparent"
        implicitWidth: 2
        width: 2
        implicitHeight: screenScope.modelData.height
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.aboveWindows: true
        WlrLayershell.namespace: "omarchy-hot-right-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { right: true; top: true; bottom: true }
        margins { top: root.cornerSize; bottom: root.cornerSize }

        Column {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 0
          Repeater {
            model: {
              var marks = []
              if (root.qNoteOpened && root.qNoteHidden) {
                marks.push({ color: "#866473", module: "qnote", height: 40 })
                marks.push({ color: "#6F648C", module: "qnote", height: 40 })
                marks.push({ color: "#657D6D", module: "qnote", height: 40 })
              }
              if (root.qnowledgeOpened && root.qnowledgeHidden)
                marks.push({ color: "#5C5C5C", module: "qnowledge", height: 120 })
              return marks
            }
            delegate: Rectangle {
              required property var modelData
              width: 2
              height: modelData.height
              color: modelData.color
            }
          }
        }

        HoverHandler {
          id: rightEdgeHover
          cursorShape: rightEdgeSensor.target ? Qt.CrossCursor : Qt.ArrowCursor
          onHoveredChanged: {
            if (hovered) {
              rightEdgeSensor.target = rightEdgeSensor.targetForY(point.position.y)
            } else {
              rightEdgeSensor.target = ""
            }
          }
          onPointChanged: {
            if (!hovered) return
            rightEdgeSensor.target = rightEdgeSensor.targetForY(point.position.y)
          }
        }

        TapHandler {
          acceptedButtons: Qt.LeftButton
          onTapped: {
            var target = rightEdgeSensor.targetForY(point.position.y)
            screenScope.triggerRightEdgeAction(target)
          }
        }
      }

      PanelWindow {
        id: appEdgeIndicator
        screen: screenScope.modelData
        Component.onCompleted: root.registerHotzone(appEdgeIndicator)
        Component.onDestruction: root.unregisterHotzone(appEdgeIndicator)
        visible: !root.barGrayActive && screenScope.appEntries.length > 0
        color: "transparent"
        implicitWidth: screenScope.modelData.width
        implicitHeight: 40
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.aboveWindows: true
        WlrLayershell.namespace: "omarchy-open-app-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { left: true; right: true; bottom: true }
        mask: Region {
          Region { item: appEdgeHotArea }
          Region { item: appIndicatorLoader.item }
        }

        Item {
          id: appEdgeHotArea
          anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
          height: 1
          HoverHandler {
            id: appEdgeHover
          }
        }

        Loader {
          id: appIndicatorLoader
          active: !root.barGrayActive
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          sourceComponent: Component {
            Row {
              id: appIndicatorRow
              spacing: 6
          Repeater {
            id: appRepeater
            model: screenScope.appEntries
            delegate: Item {
              id: appMark
              required property var modelData
              property color dominantColor: "#9aa0a6"
              readonly property bool workspaceGap: !!appMark.modelData.workspaceGap
              readonly property bool focused: !workspaceGap
                && appMark.modelData.windowAddresses.indexOf(root.focusedWindowAddress) >= 0
              property bool appHovered: false
              property bool menuOpen: false
              property bool expanded: !workspaceGap && (appHovered || (focused && appEdgeHover.hovered))
              width: workspaceGap ? Style.space(10) : 30
              height: 38

              Image {
                id: appIcon
                z: 1
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                width: 20
                height: 20
                source: appMark.modelData.icon
                sourceSize: Qt.size(64, 64)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                opacity: appMark.expanded ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                visible: !appMark.workspaceGap
                onStatusChanged: if (status === Image.Ready) colorSampler.requestPaint()
              }

              Canvas {
                id: colorSampler
                width: 8
                height: 8
                visible: false
                onPaint: {
                  if (appMark.workspaceGap || appIcon.status !== Image.Ready) return
                  var ctx = getContext("2d")
                  ctx.clearRect(0, 0, width, height)
                  ctx.drawImage(appIcon, 0, 0, width, height)
                  var pixels = ctx.getImageData(0, 0, width, height).data
                  var r = 0, g = 0, b = 0, count = 0
                  for (var i = 0; i < pixels.length; i += 4) {
                    if (pixels[i + 3] < 48) continue
                    r += pixels[i]; g += pixels[i + 1]; b += pixels[i + 2]; count++
                  }
                  if (count) appMark.dominantColor = Qt.rgba(r / count / 255, g / count / 255, b / count / 255, 1)
                }
              }

              Rectangle {
                parent: appEdgeIndicator.contentItem
                visible: !appMark.workspaceGap && appMark.modelData.workspaceGroupStart
                x: appIndicatorLoader.x + appIndicatorRow.x + appMark.x
                y: appIndicatorLoader.y + appIndicatorRow.y + appIndicatorRow.height - 1
                width: appMark.modelData.workspaceGroupWidth
                height: 1
                color: appMark.modelData.workspaceGroupColor
              }

              Rectangle {
                id: appStrip
                z: 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 3
                width: appMark.expanded ? 22 : 18
                height: appMark.expanded ? 22 : 3
                radius: appMark.expanded ? 4 : 1.5
                visible: !appMark.workspaceGap
                color: appMark.dominantColor
                opacity: 0.95
                layer.enabled: true
                Behavior on width { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                Behavior on radius { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                layer.effect: MultiEffect {
                  shadowEnabled: true
                  shadowColor: Commons.Color.accent
                  shadowBlur: appMark.expanded ? 1.0 : 2.5
                  shadowOpacity: appMark.focused ? (appMark.expanded ? 0.9 : 1.0) : 0
                  Behavior on shadowOpacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                  shadowHorizontalOffset: 0
                  shadowVerticalOffset: 0
                }
              }

              HoverHandler {
                cursorShape: Qt.PointingHandCursor
                enabled: !appMark.workspaceGap
                onHoveredChanged: appMark.appHovered = hovered
              }

              PopupWindow {
                id: appTooltipWindow
                visible: !appMark.workspaceGap && appMark.appHovered
                color: "transparent"
                implicitWidth: appTooltipBubble.implicitWidth
                implicitHeight: appTooltipBubble.implicitHeight
                anchor {
                  id: appTooltipAnchor
                  window: appEdgeIndicator
                  adjustment: PopupAdjustment.Slide
                  edges: Edges.Top | Edges.Left
                  gravity: Edges.Bottom | Edges.Right
                  rect.width: 1
                  rect.height: 1
                  onAnchoring: {
                    var point = appEdgeIndicator.contentItem.mapFromItem(appMark, 0, 0)
                    appTooltipAnchor.rect.x = Math.round(point.x + appMark.width / 2 - appTooltipWindow.implicitWidth / 2)
                    appTooltipAnchor.rect.y = Math.round(point.y - appTooltipWindow.implicitHeight - Style.space(8) + Style.space(17))
                  }
                }

                Ui.BorderSurface {
                  id: appTooltipBubble
                  anchors.fill: parent
                  implicitWidth: appTooltipText.implicitWidth + Style.space(16)
                  implicitHeight: appTooltipText.implicitHeight + Style.space(10)
                  color: Commons.Color.tooltip.background
                  borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
                    Commons.Color.tooltip.border, Style.normalBorderWidth)
                  radius: Style.cornerRadius

                  Text {
                    id: appTooltipText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: appMark.modelData.title || appMark.modelData.key
                    color: Commons.Color.tooltip.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }

              PopupWindow {
                id: appContextMenu
                visible: appMark.menuOpen
                onVisibleChanged: {
                  if (visible) root.registerHotzone(appContextMenu)
                  else root.unregisterHotzone(appContextMenu)
                }
                color: "transparent"
                implicitWidth: appContextCard.implicitWidth
                implicitHeight: appContextCard.implicitHeight
                anchor {
                  id: appContextAnchor
                  window: appEdgeIndicator
                  adjustment: PopupAdjustment.Slide
                  edges: Edges.Top | Edges.Left
                  gravity: Edges.Bottom | Edges.Right
                  rect.width: 1
                  rect.height: 1
                  onAnchoring: {
                    var point = appEdgeIndicator.contentItem.mapFromItem(appMark, 0, 0)
                    appContextAnchor.rect.x = Math.round(point.x + appMark.width / 2 - appContextMenu.implicitWidth / 2)
                    appContextAnchor.rect.y = Math.round(point.y - appContextMenu.implicitHeight - Style.space(8))
                  }
                }

                Ui.BorderSurface {
                  id: appContextCard
                  anchors.fill: parent
                  implicitWidth: Style.space(132)
                  implicitHeight: Style.space(76)
                  padding: Style.space(6)
                  radius: Style.cornerRadius
                  color: Commons.Color.popups.background
                  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)

                  Column {
                    anchors.fill: parent
                    anchors.margins: appContextCard.padding
                    spacing: Style.space(4)

                    Ui.Button {
                      width: parent.width
                      height: Style.space(30)
                      text: "Focus"
                      foreground: Commons.Color.popups.text
                      onClicked: {
                        root.focusApp(appMark.modelData.key, appMark.modelData.workspaceId)
                        appMark.menuOpen = false
                      }
                    }

                    Ui.Button {
                      width: parent.width
                      height: Style.space(30)
                      text: "Close window"
                      foreground: Commons.Color.popups.text
                      onClicked: {
                        root.closeAppWindow(appMark.modelData.key, appMark.modelData.workspaceId)
                        appMark.menuOpen = false
                      }
                    }
                  }
                }
              }

              HyprlandFocusGrab {
                active: appMark.menuOpen
                windows: [appContextMenu]
                onCleared: appMark.menuOpen = false
              }

              TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                enabled: !appMark.workspaceGap
                onTapped: function(eventPoint, button) {
                  if (button === Qt.RightButton) {
                    appMark.menuOpen = true
                    return
                  }
                  root.focusApp(appMark.modelData.key, appMark.modelData.workspaceId)
                }
                onDoubleTapped: function(eventPoint, button) {
                  if (button === Qt.LeftButton) root.launchApp(appMark.modelData.key)
                }
              }
            }
              }
            }
          }
        }
      }

      Loader {
        id: cornerMenuLoader
        active: root.cornerMenuOpen
        sourceComponent: cornerMenuComponent
      }

      Component {
        id: cornerMenuComponent
        Item {
          HyprlandFocusGrab {
            active: root.cornerMenuOpen
              && Hyprland.monitorFor(screenScope.modelData) === Hyprland.focusedMonitor
            windows: [cornerMenuWindow].concat(root.hotzoneWindows)
            onCleared: {
              root.cornerMenuOpen = false
              root.cornerMenuFocusAddress = ""
              root.cornerMenuPointerInside = false
              cornerMenuAutohide.stop()
            }
          }

          PanelWindow {
            id: cornerMenuWindow
        screen: screenScope.modelData
        visible: root.cornerMenuOpen
          && Hyprland.monitorFor(screenScope.modelData) === Hyprland.focusedMonitor
        color: "transparent"
        implicitWidth: Style.space(72)
        implicitHeight: Style.space(320)
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.aboveWindows: true
        WlrLayershell.namespace: "column-control-corner-menu"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { top: true; right: true }
        margins { top: root.cornerSize + Style.space(10); right: Style.space(10) }

        Ui.BorderSurface {
          id: cornerMenuCard
          anchors.fill: parent
          radius: Style.cornerRadius
          color: Commons.Color.popups.background
          borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)

          Column {
            anchors.fill: parent
            anchors.margins: Style.space(8)
            spacing: Style.space(6)

            HoverHandler {
              onHoveredChanged: {
                root.cornerMenuPointerInside = hovered
                if (hovered) cornerMenuAutohide.stop()
                else if (root.cornerMenuOpen)
                  cornerMenuAutohide.restart()
              }
            }

            Ui.Button {
              id: appsButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              iconText: "󰀻"
              iconSize: Style.space(26)
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("apps")

              HoverHandler { id: appsHover }
            }
            Ui.Button {
              id: omarchyMenuButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              iconText: "\ue900"
              fontFamily: "omarchy"
              iconSize: Style.space(26)
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("omarchy-menu")

              HoverHandler { id: omarchyMenuHover }
            }
            Ui.Button {
              id: moreButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              iconText: "󰒓"
              iconSize: Style.space(26)
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("more")

              HoverHandler { id: moreHover }
            }
            Ui.Button {
              id: qnoteButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              iconText: "󰈙"
              iconSize: Style.space(26)
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("qnote")

              HoverHandler { id: qnoteHover }
            }
            Ui.Button {
              id: qnowledgeButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("qnowledge")

              Image {
                anchors.centerIn: parent
                width: Style.space(26)
                height: Style.space(26)
                source: Qt.resolvedUrl("assets/knowledge_line.svg")
                fillMode: Image.PreserveAspectFit
                smooth: true
                layer.enabled: true
                layer.effect: MultiEffect {
                  colorization: 1.0
                  colorizationColor: Commons.Color.popups.text
                }
              }

              HoverHandler { id: qnowledgeHover }
            }
            Ui.Button {
              id: powerButton
              width: parent.width
              height: Style.space(44)
              scale: 0.7
              iconText: ""
              iconSize: Style.space(26)
              foreground: Commons.Color.popups.text
              bordered: true
              onClicked: root.runCornerMenuAction("power")

              HoverHandler { id: powerHover }
            }
          }
        }

        PopupWindow {
          id: appsTooltipWindow
          visible: cornerMenuWindow.visible && appsHover.hovered
          color: "transparent"
          implicitWidth: appsTooltipBubble.implicitWidth
          implicitHeight: appsTooltipBubble.implicitHeight
          anchor {
            id: appsTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(appsButton, 0, 0)
              appsTooltipAnchor.rect.x = Math.round(point.x - appsTooltipWindow.implicitWidth - Style.space(12))
              appsTooltipAnchor.rect.y = Math.round(point.y + (appsButton.height - appsTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: appsTooltipBubble
            anchors.fill: parent
            implicitWidth: appsTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: appsTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: appsTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "App menu"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        PopupWindow {
          id: moreTooltipWindow
          visible: cornerMenuWindow.visible && moreHover.hovered
          color: "transparent"
          implicitWidth: moreTooltipBubble.implicitWidth
          implicitHeight: moreTooltipBubble.implicitHeight
          anchor {
            id: moreTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(moreButton, 0, 0)
              moreTooltipAnchor.rect.x = Math.round(point.x - moreTooltipWindow.implicitWidth - Style.space(12))
              moreTooltipAnchor.rect.y = Math.round(point.y + (moreButton.height - moreTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: moreTooltipBubble
            anchors.fill: parent
            implicitWidth: moreTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: moreTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: moreTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "More options"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        PopupWindow {
          id: qnoteTooltipWindow
          visible: cornerMenuWindow.visible && qnoteHover.hovered
          color: "transparent"
          implicitWidth: qnoteTooltipBubble.implicitWidth
          implicitHeight: qnoteTooltipBubble.implicitHeight
          anchor {
            id: qnoteTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(qnoteButton, 0, 0)
              qnoteTooltipAnchor.rect.x = Math.round(point.x - qnoteTooltipWindow.implicitWidth - Style.space(12))
              qnoteTooltipAnchor.rect.y = Math.round(point.y + (qnoteButton.height - qnoteTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: qnoteTooltipBubble
            anchors.fill: parent
            implicitWidth: qnoteTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: qnoteTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: qnoteTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "QNote"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        PopupWindow {
          id: qnowledgeTooltipWindow
          visible: cornerMenuWindow.visible && qnowledgeHover.hovered
          color: "transparent"
          implicitWidth: qnowledgeTooltipBubble.implicitWidth
          implicitHeight: qnowledgeTooltipBubble.implicitHeight
          anchor {
            id: qnowledgeTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(qnowledgeButton, 0, 0)
              qnowledgeTooltipAnchor.rect.x = Math.round(point.x - qnowledgeTooltipWindow.implicitWidth - Style.space(12))
              qnowledgeTooltipAnchor.rect.y = Math.round(point.y + (qnowledgeButton.height - qnowledgeTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: qnowledgeTooltipBubble
            anchors.fill: parent
            implicitWidth: qnowledgeTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: qnowledgeTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: qnowledgeTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "To Know"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        PopupWindow {
          id: omarchyMenuTooltipWindow
          visible: cornerMenuWindow.visible && omarchyMenuHover.hovered
          color: "transparent"
          implicitWidth: omarchyMenuTooltipBubble.implicitWidth
          implicitHeight: omarchyMenuTooltipBubble.implicitHeight
          anchor {
            id: omarchyMenuTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(omarchyMenuButton, 0, 0)
              omarchyMenuTooltipAnchor.rect.x = Math.round(point.x - omarchyMenuTooltipWindow.implicitWidth - Style.space(12))
              omarchyMenuTooltipAnchor.rect.y = Math.round(point.y + (omarchyMenuButton.height - omarchyMenuTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: omarchyMenuTooltipBubble
            anchors.fill: parent
            implicitWidth: omarchyMenuTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: omarchyMenuTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: omarchyMenuTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Omarchy menu"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        PopupWindow {
          id: powerTooltipWindow
          visible: cornerMenuWindow.visible && powerHover.hovered
          color: "transparent"
          implicitWidth: powerTooltipBubble.implicitWidth
          implicitHeight: powerTooltipBubble.implicitHeight
          anchor {
            id: powerTooltipAnchor
            window: cornerMenuWindow
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            rect.width: 1
            rect.height: 1
            onAnchoring: {
              var point = cornerMenuWindow.contentItem.mapFromItem(powerButton, 0, 0)
              powerTooltipAnchor.rect.x = Math.round(point.x - powerTooltipWindow.implicitWidth - Style.space(12))
              powerTooltipAnchor.rect.y = Math.round(point.y + (powerButton.height - powerTooltipWindow.implicitHeight) / 2)
            }
          }
          Ui.BorderSurface {
            id: powerTooltipBubble
            anchors.fill: parent
            implicitWidth: powerTooltipLabel.implicitWidth + Style.space(16)
            implicitHeight: powerTooltipLabel.implicitHeight + Style.space(10)
            color: Commons.Color.tooltip.background
            borderSpec: Border.localOrSurfaceSpec("tooltip", "border", Commons.Color.tooltip.border,
              Commons.Color.tooltip.border, Style.normalBorderWidth)
            radius: Style.cornerRadius
            Text {
              id: powerTooltipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Power / session"
              color: Commons.Color.tooltip.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }
        }
      }

    }
  }
}
