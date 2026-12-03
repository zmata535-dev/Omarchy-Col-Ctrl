import QtQuick
import Quickshell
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
  property bool qNoteOpened: false
  property bool qnowledgeOpened: false
  property bool qNoteHidden: false
  property bool qnowledgeHidden: false
  property double rightEdgeLastTriggeredAt: 0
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
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "columncontrol"])
    } else if (e.action === "toggle-column-control") {
      Quickshell.execDetached(["omarchy-shell", "columncontrol", "toggle"])
    } else if (e.action === "open-column-control-menu") {
      Quickshell.execDetached(["omarchy-shell", "omarchy-qmenu", "toggle"])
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

  Variants {
    model: Quickshell.screens

    Scope {
      id: screenScope
      required property var modelData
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
          Quickshell.execDetached(["omarchy-shell", "columncontrol", "toggleOpenOverlayVisibility"])
        else if (target === "hide-visible")
          Quickshell.execDetached(["omarchy-shell", "columncontrol", "hideVisibleOverlaysFromHotEdge"])
        else
          Quickshell.execDetached([
            "omarchy-shell", "columncontrol",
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

    }
  }
}
