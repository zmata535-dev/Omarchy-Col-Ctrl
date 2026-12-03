import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

Item {
    id: root

    property bool opened: false
    property var stackService: null
    property bool cardFocused: false
    property bool panelMapped: true
    property bool stackRemapping: false
    property bool hiddenByHotCorner: false
    property bool notesLoaded: false
    property bool openPending: false
    property var targetScreen: null
    property int currentIndex: 0
    property var noteItems: []
    readonly property string storagePath: Quickshell.env("HOME") + "/.config/omarchy/column-control-notes.json"
    width: targetScreen ? targetScreen.width : 0
    height: targetScreen ? targetScreen.height : 0

    function generatedTitle(text, index) {
        var words = String(text || "").trim().split(/\s+/).filter(function(word) { return word.length > 0 })
        return words.length ? words.slice(0, 3).join(" ") : "Note " + (index + 1)
    }

    function restoreNotes(raw) {
        var saved = []
        try {
            var parsed = JSON.parse(String(raw || "[]"))
            if (Array.isArray(parsed)) saved = parsed
        } catch (e) {
            console.warn("QNote could not read saved notes:", e)
        }
        service.qNoteNotes = saved
        ensureNotes()
        notesLoaded = true
        if (opened && noteItems.length === 0) addNote()
    }

    QtObject {
        id: service
        property alias qNoteOpen: root.opened
        property alias qNoteNotes: root.noteItems
        property alias qNoteCurrentIndex: root.currentIndex
        property alias qNoteInitialized: root.notesLoaded
        property string qNoteLegacyText: ""
        property string pendingClipboardNoteText: ""
        property bool open: false
        property bool appSwitcherHovered: false
        property bool forceCardsRight: false
        property string activeWindowId: ""
        property var workspaces: []
        property string raisedCardModule: "qnote"
        function flushQNoteSave() { root.saveNotes() }
        function closeQNote() { root.opened = false; root.hiddenByHotCorner = false; root.targetScreen = null }
        function raiseCardModule(module) { raisedCardModule = module }
    }

    function focusedScreen() {
        var monitor = Hyprland.focusedMonitor
        var name = monitor ? String(monitor.name || "") : ""
        for (var i = 0; i < Quickshell.screens.length; i++)
            if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
        return Quickshell.screens.length ? Quickshell.screens[0] : null
    }

    function screenAtPointer(rawPosition) {
        var match = String(rawPosition || "").match(/(-?\d+)\s*,\s*(-?\d+)/)
        if (!match) return null
        var x = Number(match[1])
        var y = Number(match[2])
        for (var i = 0; i < Quickshell.screens.length; i++) {
            var screen = Quickshell.screens[i]
            if (x >= screen.x && x < screen.x + screen.width
                && y >= screen.y && y < screen.y + screen.height) return screen
        }
        return null
    }

    function open() {
        if (stackService) stackService.raisedModule = "qnote"
        cardFocused = false
        hiddenByHotCorner = false
        if (closing) {
            slideOut.stop()
            closing = false
        }
        openPending = true
        pointerPositionProcess.running = true
    }

    function toggle() {
        if (closing) open()
        else if (opened || openPending) close()
        else open()
    }

    function toggleVisibilityFromHotCorner() {
        if (!opened || closing) return false
        hiddenByHotCorner = !hiddenByHotCorner
        if (!hiddenByHotCorner) openFromOppositeSide()
        return true
    }

    function focusPanel() {
        cardFocused = true
        if (stackService && stackService.raisedModule !== "qnote") {
            stackService.raisedModule = "qnote"
            raiseToFront()
        }
        service.raiseCardModule("qnote")
    }

    function raiseToFront() {
        if (!opened || closing || hiddenByHotCorner || !panel.visible) return
        if (stackService) stackService.raisedModule = "qnote"
    }

    function raisePanel() {
        focusPanel()
        raiseToFront()
        Quickshell.execDetached(["omarchy-shell", "zm.column-control", "close"])
    }

    function saveNotes() {
        notesFile.setText(JSON.stringify(noteItems, null, 2) + "\n")
    }

    function copyNote(text) {
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "qnote-copy", String(text || "")])
    }

    FileView {
        id: notesFile
        path: root.storagePath
        watchChanges: false
        printErrors: false
        onLoaded: root.restoreNotes(text())
        onLoadFailed: root.restoreNotes("[]")
    }

    Process {
        id: pointerPositionProcess
        command: ["hyprctl", "cursorpos"]
        running: false
        stdout: StdioCollector { id: pointerPositionOutput }
        onExited: function(exitCode) {
            if (!root.openPending) return
            root.openPending = false
            root.targetScreen = exitCode === 0
                ? root.screenAtPointer(pointerPositionOutput.text) : null
            if (!root.targetScreen) root.targetScreen = root.focusedScreen()
            root.opened = !!root.targetScreen
            if (root.opened) {
                if (root.notesLoaded && root.noteItems.length === 0) root.addNote()
                root.openFromOppositeSide()
            }
        }
    }

    property real cardX: 0
    property real openTargetX: 0
    property real exitX: 0
    property bool closing: false
    property int openPresetMenuIndex: -1
    property var focusedNoteField: null
    readonly property int cornerRadius: 8
    readonly property string clipboardNoteColor: "#CEC8A3"
    readonly property real clipboardNoteOpacity: 0.69
    readonly property var pastelPalette: [
        { name: "Blue", color: "#3F536B" },
        { name: "Lavender", color: "#554B68" },
        { name: "Pink", color: "#6A4855" },
        { name: "Peach", color: "#70533F" },
        { name: "Yellow", color: "#696139" },
        { name: "Mint", color: "#3F6253" },
        { name: "Gray", color: "#555B63" },
        { name: "Black", color: "#24272D" }
    ]

    function noteBackground(color) {
        var value = String(color || pastelPalette[1].color).replace("#", "")
        return Qt.rgba(parseInt(value.slice(0, 2), 16) / 255,
                       parseInt(value.slice(2, 4), 16) / 255,
                       parseInt(value.slice(4, 6), 16) / 255,
                       0.92)
    }

    function noteCardBackground(color) {
        if (color === clipboardNoteColor) {
            var pastel = Qt.darker(color, 1.0)
            return Qt.rgba(pastel.r, pastel.g, pastel.b, clipboardNoteOpacity)
        }
        return Qt.darker(color, 1.35)
    }

    function noteFieldBackground(color) {
        return color === clipboardNoteColor ? "transparent" : Qt.darker(color, 1.35)
    }

    function noteTextColorMode(note, colorOverride) {
        var mode = Number(note.textColorMode)
        if (mode === 0 || mode === 1 || mode === 2) return mode
        // Migrate the former inverse toggle without changing existing notes' text color.
        var normallyDark = String(colorOverride || note.color || "") === clipboardNoteColor
        return normallyDark !== (note.inverseTextColor === true) ? 0 : 1
    }

    function noteTextColor(note) {
        return ["#000000", "#7fc8c2", "#d3d3d3"][noteTextColorMode(note)]
    }

    function noteTextColorName(note) {
        return ["Black", "Light teal", "Light gray"][noteTextColorMode(note)]
    }

    function noteControlBackground(color, controlsVisible, hovered, idle) {
        if (!controlsVisible && color === clipboardNoteColor) return "transparent"
        return Qt.darker(color, idle || !controlsVisible ? 1.35 : (hovered ? 1.9 : 1.6))
    }

    function setNoteFieldFocus(field, focused) {
        if (focused) {
            focusedNoteField = field
            return
        }
        // Let focus move between the title and body without briefly dropping
        // keyboard focus from the layer surface.
        Qt.callLater(function() {
            if (root.focusedNoteField === field && !field.activeFocus)
                root.focusedNoteField = null
        })
    }

    function releaseNoteKeyboardFocus() {
        var field = focusedNoteField
        focusedNoteField = null
        if (field) field.focus = false
    }

    function ensureNotes() {
        // Only write during startup when migrating older storage. A normal
        // reload should read the saved list without rewriting it.
        var needsMigration = !service.qNoteInitialized
        var storedNotes = service.qNoteNotes
        var saved = []
        if (storedNotes && typeof storedNotes.length === "number") {
            for (var savedIndex = 0; savedIndex < storedNotes.length; savedIndex++)
                saved.push(storedNotes[savedIndex])
        }
        if (needsMigration && saved.length === 0 && service.qNoteLegacyText)
            saved = [{ text: service.qNoteLegacyText, color: pastelPalette[1].color }]
        var previousPalette = ["#293d59", "#403552", "#543742", "#594333", "#514a2b", "#2d493f"]
        var legacyLightPalette = ["#dceafa", "#e8e0f5", "#f5dfe6", "#f5e2d2", "#f4edc9", "#d9eee5"]
        noteItems = saved.map(function(note, index) {
            var color = String(note.color || pastelPalette[1].color)
            var colorIndex = -1
            for (var i = 0; i < pastelPalette.length; i++)
                if (pastelPalette[i].color === color) colorIndex = i
            if (colorIndex < 0) colorIndex = previousPalette.indexOf(color)
            if (colorIndex < 0) colorIndex = legacyLightPalette.indexOf(color)
            if (colorIndex >= 0) color = pastelPalette[colorIndex].color
            else if (!/^#[0-9a-fA-F]{6}$/.test(color)) color = pastelPalette[0].color
            var text = String(note.text || "")
            var title = String(note.title || "")
            var titleAuto = note.titleAuto === true || !title
            if (!title || titleAuto) title = generatedTitle(text, index)
            return {
                title: title,
                titleAuto: titleAuto,
                text: text,
                color: color,
                textColorMode: noteTextColorMode(note, color)
            }
        })
        service.qNoteCurrentIndex = noteItems.length
            ? Math.max(0, Math.min(service.qNoteCurrentIndex, noteItems.length - 1)) : 0
        service.qNoteInitialized = true
        if (needsMigration) saveNotes()
        console.log("[QNote] Restored", noteItems.length, "notes")
    }

    function replaceNotesPreservingScroll(updated) {
        var previousContentY = noteList.contentY
        noteItems = updated
        Qt.callLater(function() {
            var maxContentY = Math.max(0, noteList.contentHeight - noteList.height)
            noteList.contentY = Math.max(0, Math.min(previousContentY, maxContentY))
        })
    }

    function updateNoteField(index, field, value) {
        if (index < 0 || index >= noteItems.length) return
        var note = noteItems[index]
        note[field] = String(value)
        if (field === "title") {
            note.titleAuto = !note.title.trim() || note.title === generatedTitle(note.text, index)
            if (note.titleAuto) note.title = generatedTitle(note.text, index)
        }
        else if (field === "text" && note.titleAuto) note.title = generatedTitle(note.text, index)
        service.qNoteCurrentIndex = index
        saveNotes()
    }

    function updateNoteColor(index, colorIndex) {
        if (index < 0 || index >= noteItems.length || colorIndex < 0 || colorIndex >= pastelPalette.length) return
        var updated = noteItems.slice(0)
        updated[index] = {
            title: updated[index].title,
            titleAuto: updated[index].titleAuto,
            text: updated[index].text,
            color: pastelPalette[colorIndex].color,
            textColorMode: noteTextColorMode(updated[index])
        }
        replaceNotesPreservingScroll(updated)
        service.qNoteCurrentIndex = index
        saveNotes()
        service.flushQNoteSave()
    }

    function toggleNoteTextColor(index) {
        if (index < 0 || index >= noteItems.length) return
        var updated = noteItems.slice(0)
        updated[index] = {
            title: updated[index].title,
            titleAuto: updated[index].titleAuto,
            text: updated[index].text,
            color: updated[index].color,
            textColorMode: (noteTextColorMode(updated[index]) + 1) % 3
        }
        replaceNotesPreservingScroll(updated)
        service.qNoteCurrentIndex = index
        saveNotes()
        service.flushQNoteSave()
    }

    function addNote() {
        var updated = noteItems.slice(0)
        updated.push({ title: generatedTitle("", updated.length), titleAuto: true, text: "",
            color: pastelPalette[1].color, textColorMode: 1 })
        noteItems = updated
        service.qNoteCurrentIndex = updated.length - 1
        saveNotes()
        service.flushQNoteSave()
        var newIndex = updated.length - 1
        Qt.callLater(function() {
            noteList.positionViewAtEnd()
            Qt.callLater(function() {
                var newCard = noteList.itemAtIndex(newIndex)
                if (newCard) newCard.focusText()
            })
        })
    }

    function addClipboardNote(text) {
        var updated = noteItems.slice(0)
        updated.push({
            title: generatedTitle(text, updated.length),
            titleAuto: true,
            text: String(text || ""),
            color: clipboardNoteColor,
            textColorMode: 0
        })
        noteItems = updated
        service.qNoteCurrentIndex = updated.length - 1
        openPresetMenuIndex = -1
        saveNotes()
        service.flushQNoteSave()
        var newIndex = updated.length - 1
        Qt.callLater(function() {
            noteList.positionViewAtEnd()
            Qt.callLater(function() {
                var newCard = noteList.itemAtIndex(newIndex)
                if (newCard) newCard.focusText()
            })
        })
    }

    function consumePendingClipboardNote() {
        if (!service.qNoteInitialized || !service.pendingClipboardNoteText.length) return
        var text = service.pendingClipboardNoteText
        service.pendingClipboardNoteText = ""
        addClipboardNote(text)
    }

    function deleteNote(index) {
        if (index < 0 || index >= noteItems.length) return
        var updated = noteItems.slice(0)
        updated.splice(index, 1)
        noteItems = updated
        service.qNoteCurrentIndex = updated.length ? Math.min(index, updated.length - 1) : 0
        saveNotes()
        service.flushQNoteSave()
    }

    function close() {
        openPending = false
        cardFocused = false
        hiddenByHotCorner = false
        if (!opened || closing) return
        closing = true
        exitX = root.width + 12
        slideOut.to = exitX
        slideOut.start()
    }

    function positionOppositeFocusedWindow() {
        openTargetX = Math.max(0, root.width - noteCard.width - 2)
    }

    function openFromOppositeSide() {
        Qt.callLater(function() {
            if (!root.opened || !root.targetScreen || root.closing || root.width <= 0 || noteCard.width <= 0) return
            root.positionOppositeFocusedWindow()
            root.cardX = root.width + 12
            slideIn.to = root.openTargetX
            slideIn.restart()
        })
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: root.opened
        onActivated: root.close()
    }

    NumberAnimation {
        id: slideIn
        target: root
        property: "cardX"
        to: root.openTargetX
        duration: 300
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: slideOut
        target: root
        property: "cardX"
        from: root.cardX
        to: root.exitX
        duration: 240
        easing.type: Easing.InCubic
        onFinished: {
            root.closing = false
            service.closeQNote()
        }
    }

    Component.onCompleted: {
        if (notesFile.loaded) restoreNotes(notesFile.text())
    }

    onWidthChanged: {
        if (opened && targetScreen && !closing && !slideIn.running && cardX !== openTargetX)
            openFromOppositeSide()
    }

    PanelWindow {
        id: panel
        screen: root.targetScreen
        visible: root.opened && !!root.targetScreen && !root.hiddenByHotCorner && root.panelMapped
        onVisibleChanged: if (!visible && !root.stackRemapping) root.cardFocused = false
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: root.stackService && root.stackService.raisedModule === "qnote"
            ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.namespace: "column-control-qnote"
        WlrLayershell.keyboardFocus: root.opened && root.focusedNoteField && notePanelHover.hovered
            ? WlrKeyboardFocus.Exclusive
            : (root.opened && root.cardFocused ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
        mask: Region { Region { item: noteCard } }

    Ui.BorderSurface {
        id: noteCard
        width: Math.min(270, root.width)
        height: Math.min(680, root.height - 32)
        // Positive offsets move the card beyond the panel's right edge.
        x: root.cardX
        y: Math.max(16, Math.round((root.height - height) / 2))
        radius: Style.cornerRadius
        opacity: root.focusedNoteField ? 1 : 0.92
        color: Commons.Color.menu.background
        borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Style.normalBorderWidth)

        TapHandler {
            acceptedButtons: Qt.LeftButton
            // Observe presses from every child without taking the click away
            // from text fields, buttons, or the note editor.
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onPressedChanged: if (pressed) root.raisePanel()
        }

        HoverHandler {
            id: notePanelHover
            onHoveredChanged: {
                if (!hovered) {
                    root.releaseNoteKeyboardFocus()
                    root.cardFocused = false
                    root.openPresetMenuIndex = -1
                }
            }
        }

        Keys.onEscapePressed: root.close()
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                root.close()
                event.accepted = true
            }
        }

        MouseArea {
            anchors.fill: parent
            onPressed: root.raisePanel()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 3

            RowLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: "QNote"
                    color: "#abc7ff"
                    font.family: "JetBrainsMono Nerd Font Mono"
                    font.pixelSize: 12
                }

                Item { Layout.fillWidth: true }

                ShellButton {
                    Layout.preferredWidth: 24
                    implicitWidth: 24
                    implicitHeight: 23
                    font.pixelSize: 15
                    text: "+"
                    background: Rectangle {
                        radius: root.cornerRadius
                        color: parent.hovered ? "#273650" : "#161d2a"
                        border.width: 1
                        border.color: parent.hovered ? "#abc7ff" : "#2b364a"
                    }
                    onClicked: {
                        root.openPresetMenuIndex = -1
                        root.addNote()
                    }
                }

                ShellButton {
                    Layout.preferredWidth: 24
                    implicitWidth: 24
                    implicitHeight: 23
                    font.pixelSize: 12
                    text: "⥓"
                    background: Rectangle {
                        radius: root.cornerRadius
                        color: parent.hovered ? "#273650" : "#161d2a"
                        border.width: 1
                        border.color: parent.hovered ? "#abc7ff" : "#2b364a"
                    }
                    onClicked: root.toggleVisibilityFromHotCorner()
                }

                ShellButton {
                    Layout.preferredWidth: 24
                    implicitWidth: 24
                    implicitHeight: 23
                    font.pixelSize: 12
                    text: "×"
                    background: Rectangle {
                        radius: root.cornerRadius
                        color: parent.hovered ? "#273650" : "#161d2a"
                        border.width: 1
                        border.color: parent.hovered ? "#abc7ff" : "#2b364a"
                    }
                    onClicked: {
                        root.openPresetMenuIndex = -1
                        root.close()
                    }
                }
            }

            Item {
                id: noteListContainer
                Layout.fillWidth: true
                Layout.fillHeight: true

                ListView {
                id: noteList
                anchors.fill: parent
                clip: true
                spacing: 8
                leftMargin: 12
                model: root.noteItems
                boundsBehavior: Flickable.StopAtBounds

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    grabPermissions: PointerHandler.CanTakeOverFromAnything
                    onPressedChanged: if (pressed) root.raisePanel()
                }

                delegate: Rectangle {
                    id: noteItemCard
                    required property int index
                    required property var modelData
                    property string initialText: ""
                    function focusText() {
                        root.focusedNoteField = noteEditor
                        noteEditor.forceActiveFocus()
                    }
                    function choosePreset(colorIndex) {
                        root.updateNoteColor(noteItemCard.index, colorIndex)
                        root.openPresetMenuIndex = -1
                    }
                    function insertSymbol(symbol) {
                        var start = noteEditor.activeFocus ? noteEditor.cursorPosition : noteEditor.text.length
                        var end = start
                        if (noteEditor.activeFocus && noteEditor.selectedText.length > 0) {
                            start = noteEditor.selectionStart
                            end = noteEditor.selectionEnd
                        }
                        noteEditor.forceActiveFocus()
                        if (end > start) noteEditor.remove(start, end)
                        noteEditor.insert(start, symbol)
                        noteEditor.cursorPosition = start + symbol.length
                    }
                    readonly property bool presetMenuOpen: root.openPresetMenuIndex === index
                    readonly property real minimumBodyHeight: noteEditor.font.pixelSize * 1.4 * 3
                    width: noteList.width - noteList.leftMargin
                    height: 26 + Math.max(minimumBodyHeight, noteEditor.contentHeight)
                    radius: root.cornerRadius
                    z: presetMenuOpen ? 10 : 0
                    color: root.noteCardBackground(modelData.color)
                    border.color: root.noteCardBackground(modelData.color)
                    border.width: 1
                    readonly property bool noteControlsVisible:
                        noteCardHover.hovered || presetMenuOpen

                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        onPressedChanged: {
                            if (pressed) root.focusPanel()
                        }
                    }

                    HoverHandler {
                        id: noteCardHover
                    }

                    Component.onCompleted: initialText = noteEditor.text

                    Rectangle {
                        id: presetMenu
                        x: noteItemCard.width - width - 27
                        y: {
                            var cardTop = noteItemCard.y - noteList.contentY
                            var belowY = 26
                            var aboveY = -height - 4
                            if (cardTop + belowY + height + 4 <= noteList.height)
                                return belowY
                            if (cardTop + aboveY >= 4)
                                return aboveY
                            return Math.max(4 - cardTop,
                                Math.min(belowY, noteList.height - cardTop - height - 4))
                        }
                        width: 158
                        height: 102
                        radius: root.cornerRadius
                        visible: noteItemCard.presetMenuOpen
                        z: 20
                        color: "#111722"
                        border.color: "#3b4a63"
                        border.width: 1

                        Grid {
                            id: presetList
                            anchors.fill: parent
                            anchors.margins: 4
                            columns: 2
                            columnSpacing: 2
                            rowSpacing: 2

                            Repeater {
                                model: root.pastelPalette
                                delegate: ShellButton {
                                    required property var modelData
                                    required property int index
                                    width: (presetList.width - presetList.columnSpacing) / 2
                                    height: 22
                                    font.pixelSize: 9
                                    text: modelData.name
                                    background: Rectangle { radius: root.cornerRadius; color: root.noteBackground(modelData.color); border.width: 0 }
                                    onClicked: noteItemCard.choosePreset(index)
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 24

                            ShellTextField {
                                id: noteTitle
                                anchors.fill: parent
                                z: 0
                                TapHandler {
                                    acceptedButtons: Qt.LeftButton
                                    onPressedChanged: {
                                        if (pressed) root.focusPanel()
                                    }
                                }
                                implicitHeight: 23
                                leftPadding: 4
                                rightPadding: 4
                                horizontalAlignment: Text.AlignLeft
                                font.pixelSize: 10
                                placeholderText: "Note title"
                                text: noteItemCard.modelData.title || ""
                                color: root.noteTextColor(noteItemCard.modelData)
                                background: Rectangle {
                                    color: root.noteFieldBackground(noteItemCard.modelData.color)
                                    radius: root.cornerRadius
                                    bottomLeftRadius: 0
                                    bottomRightRadius: 0
                                    border.width: 0
                                }
                                onActiveFocusChanged: {
                                    root.setNoteFieldFocus(noteTitle, activeFocus)
                                    if (activeFocus) {
                                        root.focusPanel()
                                        root.openPresetMenuIndex = -1
                                    }
                                    else Qt.callLater(function() { service.flushQNoteSave() })
                                }
                                onTextChanged: if (activeFocus) {
                                    root.updateNoteField(noteItemCard.index, "title", text)
                                    if (noteItemCard.modelData.titleAuto)
                                        noteTitle.text = noteItemCard.modelData.title
                                }
                            }

                            RowLayout {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                spacing: 0
                                z: 1
                                visible: noteItemCard.noteControlsVisible

                                ShellButton {
                                id: noteColorButton
                                Layout.preferredWidth: 22
                                implicitWidth: 22
                                implicitHeight: 23
                                font.pixelSize: 9
                                text: {
                                    for (var i = 0; i < root.pastelPalette.length; i++)
                                        if (root.pastelPalette[i].color === noteItemCard.modelData.color)
                                            return root.pastelPalette[i].name
                                    return noteItemCard.modelData.color === root.clipboardNoteColor
                                        ? "Clipboard" : "Custom"
                                }
                                opacity: 1
                                enabled: true
                                background: Rectangle {
                                    radius: root.cornerRadius
                                    color: root.noteControlBackground(noteItemCard.modelData.color,
                                        noteItemCard.noteControlsVisible, noteColorButton.hovered, false)
                                    border.width: 0
                                }
                                contentItem: Item {
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 13
                                        height: 9
                                        radius: 1
                                        color: noteItemCard.modelData.color
                                        border.width: 1
                                        border.color: Qt.lighter(noteItemCard.modelData.color, 1.35)
                                    }
                                }
                                ShellToolTip {
                                    parent: noteColorButton
                                    visible: noteColorButton.hovered
                                    text: "Note color: " + noteColorButton.text + " · click to change"
                                }
                                onClicked: {
                                    root.openPresetMenuIndex = noteItemCard.presetMenuOpen
                                        ? -1 : noteItemCard.index
                                }
                            }

                            ShellButton {
                                id: textColorButton
                                Layout.preferredWidth: 22
                                implicitWidth: 22
                                implicitHeight: 23
                                font.pixelSize: 10
                                focusPolicy: Qt.NoFocus
                                text: "A"
                                background: Rectangle {
                                    radius: root.cornerRadius
                                    color: root.noteControlBackground(noteItemCard.modelData.color,
                                        noteItemCard.noteControlsVisible, textColorButton.hovered, false)
                                    border.width: 0
                                }
                                contentItem: Text {
                                    text: textColorButton.text
                                    color: noteItemCard.noteControlsVisible
                                        ? root.noteTextColor(noteItemCard.modelData) : "transparent"
                                    font: textColorButton.font
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: root.toggleNoteTextColor(noteItemCard.index)
                                ShellToolTip {
                                    parent: textColorButton
                                    visible: textColorButton.hovered
                                    text: "Text color: " + root.noteTextColorName(noteItemCard.modelData) + " · click to cycle"
                                }
                            }

                            Repeater {
                                model: ["✓", "✕", "○"]
                                delegate: ShellButton {
                                    required property var modelData
                                    Layout.preferredWidth: 22
                                    implicitWidth: 22
                                    implicitHeight: 23
                                    font.pixelSize: 12
                                    focusPolicy: Qt.NoFocus
                                    text: modelData
                                    opacity: 1
                                    enabled: noteItemCard.noteControlsVisible && noteEditor.activeFocus
                                    background: Rectangle {
                                        radius: root.cornerRadius
                                        color: root.noteControlBackground(noteItemCard.modelData.color,
                                            noteItemCard.noteControlsVisible, parent.hovered, false)
                                        border.width: 0
                                    }
                                    contentItem: Text {
                                        text: parent.text
                                        color: parent.enabled
                                            ? Qt.lighter(noteItemCard.modelData.color, 1.7)
                                            : (noteItemCard.noteControlsVisible ? "#657188" : "transparent")
                                        font: parent.font
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    onClicked: noteItemCard.insertSymbol(modelData)
                                }
                            }

                            ShellButton {
                                id: noteUndoButton
                                Layout.preferredWidth: 22
                                implicitWidth: 22
                                implicitHeight: 23
                                font.pixelSize: 14
                                focusPolicy: Qt.NoFocus
                                text: "↶"
                                opacity: 1
                                enabled: noteItemCard.noteControlsVisible && noteEditor.activeFocus &&
                                    noteEditor.text !== noteItemCard.initialText
                                background: Rectangle {
                                    radius: root.cornerRadius
                                    color: root.noteControlBackground(noteItemCard.modelData.color,
                                        noteItemCard.noteControlsVisible, noteUndoButton.hovered,
                                        noteEditor.text === noteItemCard.initialText)
                                    border.width: 0
                                }
                                contentItem: Text {
                                    text: noteUndoButton.text
                                    color: !noteItemCard.noteControlsVisible ||
                                        noteEditor.text === noteItemCard.initialText ? "transparent" :
                                        (noteUndoButton.enabled
                                            ? Qt.lighter(noteItemCard.modelData.color, 1.7) : "#657188")
                                    font: noteUndoButton.font
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: {
                                    noteEditor.forceActiveFocus()
                                    if (noteEditor.canUndo) noteEditor.undo()
                                    else noteEditor.text = noteItemCard.initialText
                                }
                            }

                            ShellButton {
                                id: noteCopyButton
                                Layout.preferredWidth: 22
                                implicitWidth: 22
                                implicitHeight: 23
                                font.pixelSize: 12
                                focusPolicy: Qt.NoFocus
                                text: "󰆏"
                                opacity: 1
                                enabled: noteItemCard.noteControlsVisible
                                background: Rectangle {
                                    radius: root.cornerRadius
                                    color: root.noteControlBackground(noteItemCard.modelData.color,
                                        noteItemCard.noteControlsVisible, noteCopyButton.hovered, false)
                                    border.width: 0
                                }
                                contentItem: Text {
                                    text: noteCopyButton.text
                                    color: noteItemCard.noteControlsVisible
                                        ? Qt.lighter(noteItemCard.modelData.color, 1.7) : "transparent"
                                    font: noteCopyButton.font
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: root.copyNote(noteEditor.text)
                                ShellToolTip {
                                    parent: noteCopyButton
                                    visible: noteCopyButton.hovered
                                    text: "Copy note text"
                                }
                            }

                            ShellButton {
                                id: noteDeleteButton
                                Layout.preferredWidth: 22
                                implicitWidth: 22
                                implicitHeight: 23
                                font.pixelSize: 12
                                text: "󰆴"
                                opacity: 1
                                enabled: noteItemCard.noteControlsVisible
                                background: Rectangle {
                                    radius: root.cornerRadius
                                    color: root.noteControlBackground(noteItemCard.modelData.color,
                                        noteItemCard.noteControlsVisible, noteDeleteButton.hovered, false)
                                    border.width: 0
                                }
                                contentItem: Text {
                                    text: noteDeleteButton.text
                                    color: noteItemCard.noteControlsVisible
                                        ? Qt.lighter(noteItemCard.modelData.color, 1.7) : "transparent"
                                    font: noteDeleteButton.font
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                onClicked: {
                                    root.openPresetMenuIndex = -1
                                    root.deleteNote(noteItemCard.index)
                                }
                            }
                            }
                        }

                        TextArea {
                            id: noteEditor
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            TapHandler {
                                acceptedButtons: Qt.LeftButton
                                onPressedChanged: {
                                    if (pressed) root.focusPanel()
                                }
                            }
                            text: noteItemCard.modelData.text || ""
                            placeholderText: "Write a note…"
                            color: root.noteTextColor(noteItemCard.modelData)
                            selectionColor: "#809ac0"
                            selectedTextColor: "#ffffff"
                            wrapMode: TextEdit.Wrap
                            font.family: "JetBrainsMono Nerd Font Mono"
                            font.pixelSize: 11
                            padding: 0
                            background: Rectangle {
                                color: root.noteFieldBackground(noteItemCard.modelData.color)
                                radius: root.cornerRadius
                                border.width: 0
                            }
                            onActiveFocusChanged: {
                                root.setNoteFieldFocus(noteEditor, activeFocus)
                                if (activeFocus) {
                                    root.focusPanel()
                                    root.openPresetMenuIndex = -1
                                    service.qNoteCurrentIndex = noteItemCard.index
                                }
                                else Qt.callLater(function() { service.flushQNoteSave() })
                            }
                            onTextChanged: if (activeFocus) {
                                root.updateNoteField(noteItemCard.index, "text", text)
                                if (noteItemCard.modelData.titleAuto)
                                    noteTitle.text = noteItemCard.modelData.title
                            }
                        }
                    }
                }

                VerticalOverflowFade {
                    target: noteList
                    fadeColor: "#ee111722"
                    fadeHeight: 14
                }

                ScrollBar.vertical: ScrollBar {
                    parent: noteListContainer
                    anchors.top: noteList.top
                    anchors.left: noteList.left
                    anchors.bottom: noteList.bottom
                    onPressedChanged: if (pressed) root.raisePanel()
                }

                MouseArea {
                    anchors.fill: noteList
                    visible: root.noteItems.length === 0
                    onPressed: root.raisePanel()
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.noteItems.length === 0
                    text: "No notes yet · press + to create one"
                    color: "#8092ab"
                    font.family: "JetBrainsMono Nerd Font Mono"
                    font.pixelSize: 10
                }
            }
            }
        }
    }
}

}
