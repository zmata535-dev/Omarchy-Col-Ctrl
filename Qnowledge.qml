import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "QnowledgeCalc.js" as Scientific

Item {
    id: root

    property bool opened: false
    property var stackService: null
    property bool cardFocused: false
    property bool panelMapped: true
    property bool stackRemapping: false
    property bool hiddenByHotCorner: false
    property bool openPending: false
    property int searchGeneration: 0
    property var targetScreen: null
    property string expression: ""
    property bool stateLoaded: false
    property real cardX: 0
    property real openTargetX: 0
    property real exitX: 0
    property bool closing: false
    property bool positioned: false
    property var focusedInput: null
    property real widthScale: 0.84
    width: targetScreen ? targetScreen.width : 0
    height: targetScreen ? targetScreen.height : 0
    onComboPopupOpenChanged: {
        if (!comboPopupOpen && !cardHover.hovered)
            releaseKeyboardFocus()
    }
    readonly property string localWeatherLocation: "Jakarta"
    readonly property string statePath: Quickshell.env("HOME") + "/.config/omarchy/qnowledge.json"
    readonly property bool comboPopupOpen:
        languageFrom.popup.visible || languageSelect.popup.visible ||
        convertCategory.popup.visible || targetSelect.popup.visible

    onExpressionChanged: {
        if (stateLoaded)
            stateFile.setText(JSON.stringify({ expression: expression }) + "\n")
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                var raw = text()
                var state = raw.length <= 8192 ? JSON.parse(raw) : null
                if (state && typeof state.expression === "string")
                    root.expression = state.expression.slice(0, 4096)
            } catch (e) {
                console.warn("Qnowledge state could not be read:", e)
            }
            root.stateLoaded = true
        }
        onLoadFailed: root.stateLoaded = true
    }

    Process {
        id: pointerPositionProcess
        command: ["hyprctl", "cursorpos"]
        running: false
        stdout: StdioCollector { id: pointerPositionOutput }
        onExited: function(exitCode) {
            if (!root.openPending) return
            var wasVisible = panel.visible
            root.openPending = false
            root.targetScreen = exitCode === 0 ? root.screenAtPointer(pointerPositionOutput.text) : null
            if (!root.targetScreen) root.targetScreen = root.focusedScreen()
            if (!root.targetScreen) return
            root.opened = true
            if (wasVisible) root.openFromRight()
        }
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
            var candidate = Quickshell.screens[i]
            if (x >= candidate.x && x < candidate.x + candidate.width
                && y >= candidate.y && y < candidate.y + candidate.height) return candidate
        }
        return null
    }

    function open() {
        if (stackService) stackService.raisedModule = "qnowledge"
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
        if (!hiddenByHotCorner) openFromRight()
        return true
    }

    function raiseToFront() {
        if (!opened || closing || hiddenByHotCorner || !panel.visible) return
        if (stackService) stackService.raisedModule = "qnowledge"
    }

    function raisePanel() {
        cardFocused = true
        raiseToFront()
        Quickshell.execDetached(["omarchy-shell", "zm.column-control", "close"])
    }

    function openFromRight() {
        Qt.callLater(function() {
            if (!panel.visible || !card.width || !root.width) return
            root.openTargetX = Math.max(0, root.width - card.width - 2)
            root.cardX = root.width + 12
            root.positioned = false
            slideIn.to = root.openTargetX
            slideIn.restart()
        })
    }

    function alignCardToRight() {
        if (!panel.visible || !targetScreen || closing || card.width <= 0 || root.width <= 0) return
        var nextX = Math.max(0, root.width - card.width - 2)
        if (nextX === openTargetX && !slideIn.running) return
        openTargetX = nextX
        if (slideIn.running) {
            slideIn.stop()
            slideIn.from = cardX
            slideIn.to = nextX
            slideIn.start()
        } else {
            cardX = nextX
        }
    }

    function openExternalUrl(url) {
        var safeUrl = String(url || "")
        if (!/^https:\/\/[A-Za-z0-9.-]+(?::[0-9]+)?(?:[/?#]|$)/.test(safeUrl)) return false
        Quickshell.execDetached(["xdg-open", safeUrl])
        return true
    }

    NumberAnimation {
        id: slideIn
        target: root
        property: "cardX"
        to: root.openTargetX
        duration: Style.duration(300)
        easing.type: Easing.OutCubic
        onFinished: {
            root.positioned = true
            root.focusSearchBox()
        }
    }

    NumberAnimation {
        id: slideOut
        target: root
        property: "cardX"
        from: root.cardX
        to: root.exitX
        duration: Style.duration(240)
        easing.type: Easing.InCubic
        onFinished: {
            root.closing = false
            root.opened = false
            root.positioned = false
            root.targetScreen = null
        }
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: panel.visible
        onActivated: root.close()
    }

    function close() {
        openPending = false
        cardFocused = false
        hiddenByHotCorner = false
        if (!opened || closing) return
        closing = true
        searchGeneration++
        searching = false
        slideIn.stop()
        exitX = root.width + 12
        slideOut.to = exitX
        slideOut.start()
        releaseKeyboardFocus()
        positioned = false
    }

    property bool dictionaryMode: false
    property bool definitionRequested: false
    property bool translationRequested: false
    property string statusText: ""
    property string lastGoogleUrl: ""
    property string googleResultTitle: ""
    property string googleResultText: ""
    property string dictionaryPhonetic: ""
    property var dictionaryMeanings: []
    property bool definitionSecondLanguageTried: false
    property bool weatherResult: false
    property bool colorResult: false
    property string detectedColor: ""
    property bool dictionaryApiResult: false
    property string dictionarySourceUrl: ""
    property bool searching: false
    readonly property var universalUnitRegex: /(^|[^A-Za-z])(?:USD|US dollars?|dollars?|EUR|euros?|GBP|pound sterling|JPY|yen|IDR|rupiah|CNY|yuan|RMB|AUD|CAD|CHF|INR|rupees?|meters?|metres?|kilometers?|kilometres?|miles?|feet|foot|inch|inches|kilograms?|grams?|pounds?|lbs?|ounces?|tons?|tonnes?|bytes?|kilobytes?|megabytes?|gigabytes?|terabytes?|bits?|kilobits?|megabits?|gigabits?|terabits?|[KMG]?B|[KMGT]?bit|[mk]m?|mi|ft|in|kg|g|oz)(?=$|[^A-Za-z])/i
    readonly property string weatherUrl: "https://wttr.in/" +
        encodeURIComponent(weatherProcess.location).replace(/%20/g, "+")
    readonly property string weatherImageUrl: weatherProcess.imageLocation.length
        ? "https://wttr.in/" + encodeURIComponent(weatherProcess.imageLocation).replace(/%20/g, "+") + ".png?F2"
        : ""
    readonly property string calculationResult: {
        var result = Scientific.evaluate(expression)
        return result ? result.value : ""
    }
    readonly property var languageCodes: ({
        "Bahasa Indonesia": "id", "English": "en", "Spanish": "es",
        "French": "fr", "German": "de", "Italian": "it", "Portuguese": "pt-BR",
        "Japanese": "ja", "Korean": "ko", "Chinese (Simplified)": "zh-CN",
        "Arabic": "ar", "Russian": "ru", "Hindi": "hi", "Dutch": "nl",
        "Turkish": "tr", "Vietnamese": "vi", "Thai": "th", "Polish": "pl",
        "Swedish": "sv", "Greek": "el", "Hebrew": "he", "Ukrainian": "uk",
        "Bengali": "bn", "Malay": "ms", "Filipino": "tl"
    })
    readonly property var languages: Object.keys(languageCodes)
    function dictionaryLanguageCode(language) {
        return languageCodes[language] || "en"
    }
    function hasUniversalUnit(value) {
        return universalUnitRegex.test(String(value || ""))
    }
    readonly property var targetOptions: {
        switch (convertCategory.currentIndex) {
        case 1: return ["meters", "kilometers", "miles", "feet", "inches"]
        case 2: return ["kilograms", "grams", "pounds", "ounces", "tons"]
        case 3: return ["bytes", "kilobytes", "megabytes", "gigabytes", "terabytes", "bits", "kilobits", "megabits", "gigabits", "terabits"]
        case 4: return []
        default: return ["USD", "EUR", "JPY", "GBP", "CNY", "AUD", "CAD", "CHF", "INR", "IDR"]
        }
    }

    Process {
        id: weatherProcess
        property string location: ""
        property string imageLocation: ""
        property bool localLookup: false
        property int requestGeneration: 0
        command: ["curl", "--fail", "--silent", "--show-error", "--max-time", "15", "--max-filesize", "1048576",
            root.weatherUrl + "?format=j1"]
        running: false
        stdout: StdioCollector { id: weatherOutput }
        stderr: StdioCollector { id: weatherError }

        onExited: function(exitCode, exitStatus) {
            if (requestGeneration !== root.searchGeneration) return
            root.searching = false
            if (exitCode !== 0) {
                root.statusText = "Weather service request failed."
                root.googleResultText = weatherError.text.trim() || "Check your network connection and try again."
                return
            }
            var resolvedLocation = location
            var resolvedAreaName = ""
            try {
                var data = JSON.parse(String(weatherOutput.text || "").trim())
                var area = data.nearest_area && data.nearest_area.length ? data.nearest_area[0] : null
                if (area) {
                    resolvedAreaName = area.areaName && area.areaName.length
                        ? String(area.areaName[0].value || "").trim() : ""
                    var locationParts = [area.areaName, area.region, area.country].map(function(value) {
                        return value && value.length ? String(value[0].value || "").trim() : ""
                    }).filter(function(value, index, values) {
                        return value && values.indexOf(value) === index
                    })
                    if (locationParts.length) resolvedLocation = locationParts.join(", ")
                }
            } catch (e) {}
            weatherProcess.imageLocation = location || resolvedAreaName
            root.statusText = ""
            root.googleResultTitle = weatherProcess.localLookup
                ? "Local weather: " + (resolvedLocation || "near you")
                : "Weather report: " + location + " ~ " + resolvedLocation
            root.googleResultText = ""
        }
    }

    Process {
        id: dictionaryProcess
        property string word: ""
        property string languageCode: "en"
        property string resultLanguage: "English"
        property int requestGeneration: 0
        command: ["curl", "--fail", "--silent", "--show-error", "--max-time", "12", "--max-filesize", "524288",
            "https://api.dictionaryapi.dev/api/v2/entries/" + languageCode + "/" + encodeURIComponent(word)]
        running: false
        stdout: StdioCollector { id: dictionaryOutput }
        stderr: StdioCollector { id: dictionaryError }

        onExited: function(exitCode, exitStatus) {
            if (requestGeneration !== root.searchGeneration) return
            root.searching = false
            if (exitCode !== 0) {
                root.trySecondDefinitionLanguage()
                return
            }
            try {
                var entries = JSON.parse(dictionaryOutput.text.trim())
                var entry = entries && entries.length ? entries[0] : null
                if (!entry || !entry.meanings || !entry.meanings.length) {
                    root.trySecondDefinitionLanguage()
                    return
                }
                var phonetic = String(entry.phonetic || "")
                if (!phonetic && entry.phonetics) {
                    for (var phoneticIndex = 0; phoneticIndex < entry.phonetics.length; phoneticIndex++) {
                        if (entry.phonetics[phoneticIndex].text) {
                            phonetic = String(entry.phonetics[phoneticIndex].text)
                            break
                        }
                    }
                }
                var meanings = []
                for (var meaningIndex = 0; meaningIndex < Math.min(entry.meanings.length, 20); meaningIndex++) {
                    var sourceMeaning = entry.meanings[meaningIndex]
                    var definitions = []
                    var sourceDefinitions = sourceMeaning.definitions || []
                    for (var definitionIndex = 0; definitionIndex < Math.min(sourceDefinitions.length, 12); definitionIndex++) {
                        var sourceDefinition = sourceDefinitions[definitionIndex]
                        if (!sourceDefinition.definition) continue
                        definitions.push({
                            definition: String(sourceDefinition.definition),
                            example: String(sourceDefinition.example || "")
                        })
                    }
                    if (definitions.length) meanings.push({
                        partOfSpeech: String(sourceMeaning.partOfSpeech || "Definition"),
                        definitions: definitions
                    })
                }
                if (!meanings.length) {
                    root.trySecondDefinitionLanguage()
                    return
                }
                root.dictionaryApiResult = true
                root.weatherResult = false
                root.definitionRequested = true
                root.translationRequested = false
                root.dictionaryPhonetic = phonetic
                root.dictionaryMeanings = meanings
                root.statusText = ""
                root.googleResultTitle = String(entry.word || dictionaryProcess.word)
                root.googleResultText = root.formatDefinitions(root.googleResultTitle, phonetic, meanings)
                var sourceUrl = ""
                if (entry.sourceUrls && entry.sourceUrls.length) {
                    var candidateSource = String(entry.sourceUrls[0])
                    if (/^https:\/\/[A-Za-z0-9.-]+(?::[0-9]+)?(?:[/?#]|$)/.test(candidateSource))
                        sourceUrl = candidateSource
                }
                root.dictionarySourceUrl = sourceUrl
                if (sourceUrl) root.lastGoogleUrl = sourceUrl
                if (root.definitionSecondLanguageTried)
                    root.statusText = "Definition found in " + dictionaryProcess.resultLanguage + "."
                root.dictionaryMode = true
                root.searching = false
            } catch (e) {
                root.trySecondDefinitionLanguage()
            }
        }
    }

    function setInputFocus(field, focused) {
        if (focused) {
            focusedInput = field
            return
        }
        Qt.callLater(function() {
            if (!root || !field) return
            if (root.focusedInput === field && !field.activeFocus)
                root.focusedInput = null
        })
    }

    function focusSearchBox() {
        if (!panel.visible || root.dictionaryMode) return
        Qt.callLater(function() {
            if (!root || !panel.visible || root.dictionaryMode) return
            if (!calcField || !calcField.visible || !calcField.enabled) return
            root.focusedInput = calcField
            calcField.forceActiveFocus()
            calcField.cursorPosition = calcField.text.length
        })
    }

    function releaseKeyboardFocus() {
        var field = focusedInput
        focusedInput = null
        if (field) field.focus = false
    }

    function handleShortcut(event) {
        if (event.key === Qt.Key_Escape) {
            root.close()
            event.accepted = true
        }
    }

    function insertToken(token) {
        var start = calcField.selectionStart
        var end = calcField.selectionEnd
        if (start < 0 || end < 0) start = end = calcField.cursorPosition
        expression = expression.slice(0, start) + token + expression.slice(end)
        Qt.callLater(function() {
            calcField.forceActiveFocus()
            calcField.cursorPosition = start + token.length
        })
    }

    function copyCalculation() {
        if (!calculationResult) return
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "qnowledge-copy", calculationResult])
    }

    function copyResult() {
        if (!googleResultText) return
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "qnowledge-copy-result", googleResultText])
    }

    function findColorInText(value) {
        var matches = String(value || "").match(/#[0-9a-fA-F]{3,8}(?![0-9a-fA-F])|[a-zA-Z]+/g) || []
        for (var i = 0; i < matches.length; i++) {
            var candidate = matches[i]
            if (candidate.charAt(0) === "#" && !/^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(candidate))
                continue
            var parsed = Qt.color(candidate)
            if (parsed && parsed.valid) return candidate
        }
        return ""
    }

    function showDetectedColor() {
        if (weatherProcess.running || dictionaryProcess.running) {
            statusText = "Wait for the current search to finish."
            return
        }
        var searchText = String(expression || "").trim()
        var found = findColorInText(searchText)
        if (!found && searchText && searchText.charAt(0) !== "#")
            found = findColorInText("#" + searchText)
        if (!found) {
            colorResult = false
            weatherResult = false
            dictionaryApiResult = false
            dictionarySourceUrl = ""
            dictionaryMode = true
            googleResultTitle = "Color"
            googleResultText = ""
            statusText = "No color found. Try a color name or hex value, such as blue or #89a9ff."
            return
        }
        detectedColor = found
        colorResult = true
        weatherResult = false
        dictionaryApiResult = false
        dictionarySourceUrl = ""
        definitionRequested = false
        translationRequested = false
        dictionaryMode = true
        statusText = ""
        googleResultTitle = "Color detected from your text"
        googleResultText = ""
    }

    function formatDefinitions(word, phonetic, meanings) {
        var lines = [String(word || "") + (phonetic ? "  " + phonetic : "")]
        for (var i = 0; i < meanings.length; i++) {
            var meaning = meanings[i]
            lines.push(String(meaning.partOfSpeech || "Definition").toUpperCase())
            for (var j = 0; j < meaning.definitions.length; j++) {
                var item = meaning.definitions[j]
                lines.push("• " + item.definition)
                if (item.example) lines.push("  Example: “" + item.example + "”")
            }
        }
        return lines.join("\n")
    }

    function calculate() {
        if (!calculationResult) return
        expression = calculationResult
        Qt.callLater(function() {
            calcField.forceActiveFocus()
            calcField.cursorPosition = calcField.text.length
        })
    }

    function searchWeather() {
        if (weatherProcess.running || dictionaryProcess.running) {
            statusText = "Wait for the current search to finish."
            return
        }
        var requestedPlace = expression.trim()
        var place = requestedPlace || root.localWeatherLocation
        weatherResult = true
        colorResult = false
        dictionaryApiResult = false
        dictionarySourceUrl = ""
        definitionRequested = false
        translationRequested = false
        weatherProcess.location = place
        weatherProcess.imageLocation = place
        weatherProcess.localLookup = !requestedPlace
        dictionaryMode = true
        googleResultTitle = ""
        googleResultText = ""
        statusText = "Fetching today's weather…"
        lastGoogleUrl = weatherImageUrl
        searching = true
        searchGeneration++
        weatherProcess.requestGeneration = searchGeneration
        weatherProcess.running = true
    }

    function openGoogleQuery(query) {
        root.openExternalUrl("https://www.google.com/search?q=" + encodeURIComponent(query).replace(/%20/g, "+"))
        root.close()
    }

    function openWebSearch(suffix) {
        var query = expression.trim()
        if (!query) {
            statusText = "Enter text to search."
            return
        }
        if (suffix) query = query + " " + suffix
        openGoogleQuery(query)
    }

    function openWebConversion() {
        var value = expression.trim()
        if (!value) {
            statusText = "Enter a word or value to search."
            return
        }
        var target = convertCategory.currentIndex === 4
            ? customTarget.text.trim() : targetSelect.currentText
        if (!target) {
            statusText = "Enter a custom unit, currency, or target."
            return
        }
        openGoogleQuery("convert " + value + " to " + target)
    }

    function searchDefinition() {
        if (dictionaryProcess.running || weatherProcess.running) {
            statusText = "Wait for the current search to finish."
            return
        }
        var value = expression.trim()
        if (!value) {
            statusText = "Enter a word to define."
            return
        }

        colorResult = false
        weatherResult = false
        dictionaryApiResult = false
        dictionarySourceUrl = ""
        dictionaryMeanings = []
        dictionaryPhonetic = ""
        definitionRequested = true
        translationRequested = false
        dictionaryMode = true
        definitionSecondLanguageTried = false
        lastGoogleUrl = ""
        googleResultTitle = ""
        googleResultText = ""
        statusText = "Looking up the definition…"
        searching = true
        searchGeneration++
        dictionaryProcess.requestGeneration = searchGeneration
        dictionaryProcess.word = value
        dictionaryProcess.resultLanguage = languageFrom.currentText
        dictionaryProcess.languageCode = dictionaryLanguageCode(languageFrom.currentText)
        dictionaryProcess.running = true
    }

    function trySecondDefinitionLanguage() {
        if (!panel.visible || !root.definitionRequested) return
        if (!definitionSecondLanguageTried && languageSelect.currentText !== languageFrom.currentText) {
            definitionSecondLanguageTried = true
            dictionaryProcess.resultLanguage = languageSelect.currentText
            dictionaryProcess.languageCode = dictionaryLanguageCode(languageSelect.currentText)
            statusText = "No entry in " + languageFrom.currentText + "; trying " + languageSelect.currentText + "…"
            searching = true
            dictionaryProcess.running = true
            return
        }
        showDefinitionFallback()
    }

    function showDefinitionFallback() {
        if (!panel.visible || !root.definitionRequested) return
        dictionaryApiResult = false
        dictionarySourceUrl = ""
        dictionaryMeanings = []
        dictionaryPhonetic = ""
        googleResultTitle = expression.trim()
        googleResultText = ""
        statusText = definitionSecondLanguageTried
            ? "No dictionary entry was found in " + languageFrom.currentText + " or " + languageSelect.currentText + "."
            : "No dictionary entry was found for this word in " + languageFrom.currentText + "."
        searching = false
    }

    function openGoogleTranslation() {
        var value = expression.trim()
        if (!value) return
        var sourceCode = dictionaryLanguageCode(languageFrom.currentText)
        var targetCode = dictionaryLanguageCode(languageSelect.currentText)
        var url = "https://translate.google.com/?sl=" + encodeURIComponent(sourceCode) +
            "&tl=" + encodeURIComponent(targetCode) + "&text=" +
            encodeURIComponent(value) + "&op=translate"
        root.openExternalUrl(url)
        root.close()
    }

    onWidthChanged: {
        if (opened && targetScreen && !closing && !slideIn.running && cardX !== openTargetX)
            openFromRight()
    }

    PanelWindow {
        id: panel
        screen: root.targetScreen || (Quickshell.screens.length ? Quickshell.screens[0] : null)
        visible: root.opened && !!root.targetScreen && !root.hiddenByHotCorner && root.panelMapped
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: root.stackService && root.stackService.raisedModule === "qnowledge"
            ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.namespace: "quickshell-qnowledge"
        WlrLayershell.keyboardFocus: visible && (root.focusedInput || root.comboPopupOpen || root.cardFocused)
            ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { Region { item: card } }

        onVisibleChanged: {
            if (root.stackRemapping) return
            if (visible) {
                root.openFromRight()
                root.focusSearchBox()
            } else {
                root.cardFocused = false
                slideIn.stop()
                slideOut.stop()
                root.releaseKeyboardFocus()
            }
        }

        Item {
            anchors.fill: parent

        Ui.BorderSurface {
            id: card
            readonly property real baseWidth: Math.max(0, Math.min(480, root.width - 24) * root.widthScale)
            readonly property real horizontalChrome: 40 * root.widthScale
            width: root.weatherResult && root.googleResultTitle.length > 0 &&
                weatherImage.status === Image.Ready && weatherImage.sourceSize.width > 0
                ? Math.min(root.width - 24, Math.max(baseWidth, weatherImage.sourceSize.width + horizontalChrome))
                : baseWidth
            height: Math.min(content.implicitHeight + 30, root.height - 48)
            x: root.cardX
            y: (parent.height - height) / 2
            onWidthChanged: root.alignCardToRight()
            radius: Style.cornerRadius
            color: Commons.Color.menu.background
            borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Style.normalBorderWidth)

            TapHandler {
                acceptedButtons: Qt.LeftButton
                // Observe presses from every child without taking the click away
                // from text fields, buttons, or controls.
                grabPermissions: PointerHandler.CanTakeOverFromAnything
                onPressedChanged: if (pressed) root.raisePanel()
            }

            HoverHandler {
                id: cardHover
                onHoveredChanged: {
                    if (!hovered && !root.comboPopupOpen) {
                        root.cardFocused = false
                        root.releaseKeyboardFocus()
                    }
                }
            }

            ColumnLayout {
                z: 1
                id: content
                anchors.fill: parent
                anchors.topMargin: 12
                anchors.bottomMargin: 12
                anchors.leftMargin: 12 * root.widthScale
                anchors.rightMargin: 12 * root.widthScale
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: root.dictionaryMode
                            ? (root.definitionRequested ? "Definition"
                                : (root.translationRequested ? "Translation" : "Result"))
                            : "Question"
                        color: "#abc7ff"
                        font.family: "JetBrainsMono Nerd Font Mono"
                        font.pixelSize: 12
                    }

                    Item { Layout.fillWidth: true }

                    ShellButton {
                        font.pixelSize: 10
                        focusPolicy: Qt.NoFocus
                        visible: root.dictionaryMode
                        text: "<< Question"
                        onClicked: {
                            root.dictionaryMode = false
                            root.definitionRequested = false
                            root.translationRequested = false
                            root.statusText = ""
                            root.lastGoogleUrl = ""
                            root.googleResultTitle = ""
                            root.googleResultText = ""
                            root.dictionarySourceUrl = ""
                            root.colorResult = false
                            Qt.callLater(function() {
                                root.focusSearchBox()
                            })
                        }
                    }

                    ShellButton {
                        font.pixelSize: 10
                        focusPolicy: Qt.NoFocus
                        visible: root.dictionaryMode && root.googleResultText.length > 0
                        text: "Copy"
                        onClicked: root.copyResult()
                    }

                    ShellButton {
                        font.pixelSize: 12
                        focusPolicy: Qt.NoFocus
                        text: "⥓"
                        onClicked: root.toggleVisibilityFromHotCorner()
                    }

                    ShellButton {
                        font.pixelSize: 10
                        focusPolicy: Qt.NoFocus
                        text: "×"
                        onClicked: root.close()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    ShellTextField {
                        id: calcField
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        placeholderText: "Search · blank = local weather"
                        text: root.expression
                        rightPadding: 38 * root.widthScale
                        selectByMouse: true
                        onTextEdited: root.expression = text
                        onAccepted: root.calculate()
                        onActiveFocusChanged: {
                            if (activeFocus) root.raisePanel()
                            root.setInputFocus(calcField, activeFocus)
                        }
                        Keys.onPressed: function(event) { root.handleShortcut(event) }

                        ShellButton {
                            id: searchClearButton
                            font.pixelSize: 13
                            focusPolicy: Qt.NoFocus
                            anchors.right: parent.right
                            anchors.rightMargin: 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 22
                            leftPadding: 0
                            rightPadding: 0
                            visible: calcField.text.length > 0
                            text: "󰃢"
                            onClicked: {
                                root.expression = ""
                                calcField.forceActiveFocus()
                            }
                            ShellToolTip {
                                parent: searchClearButton
                                visible: searchClearButton.hovered
                                text: "Clear search text"
                            }
                        }
                    }

                    RowLayout {
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        spacing: 5 * root.widthScale
                        Text { text: "From"; color: "#94a3b8"; font.pixelSize: 11 }
                        ShellComboBox {
                            id: languageFrom
                            Layout.fillWidth: true
                            font.pixelSize: 10
                            model: root.languages
                            currentIndex: 0
                            onActiveFocusChanged: {
                                if (activeFocus) root.raisePanel()
                                root.setInputFocus(languageFrom, activeFocus)
                            }
                        }
                        Text { text: "To"; color: "#94a3b8"; font.pixelSize: 11 }
                        ShellComboBox {
                            id: languageSelect
                            Layout.fillWidth: true
                            font.pixelSize: 10
                            model: root.languages
                            currentIndex: 1
                            onActiveFocusChanged: {
                                if (activeFocus) root.raisePanel()
                                root.setInputFocus(languageSelect, activeFocus)
                            }
                        }
                        ShellButton {
                            id: swapLanguagesButton
                            focusPolicy: Qt.NoFocus
                            Layout.preferredWidth: 28
                            implicitHeight: 22
                            font.pixelSize: 12
                            text: "⇄"
                            onClicked: {
                                var sourceIndex = languageFrom.currentIndex
                                languageFrom.currentIndex = languageSelect.currentIndex
                                languageSelect.currentIndex = sourceIndex
                            }
                            ShellToolTip {
                                parent: swapLanguagesButton
                                visible: swapLanguagesButton.hovered
                                text: "Swap source and target languages"
                            }
                        }
                    }

                    RowLayout {
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        spacing: 5 * root.widthScale
                        Text { text: "Convert"; color: "#94a3b8"; font.pixelSize: 11 }
                        ShellComboBox {
                            id: convertCategory
                            Layout.fillWidth: true
                            Layout.preferredWidth: 125 * root.widthScale
                            Layout.minimumWidth: 0
                            font.pixelSize: 10
                            model: ["Currencies", "Length", "Weight", "Tech units", "Custom"]
                            onActivated: targetSelect.currentIndex = 0
                            onActiveFocusChanged: {
                                if (activeFocus) root.raisePanel()
                                root.setInputFocus(convertCategory, activeFocus)
                            }
                        }
                        ShellComboBox {
                            id: targetSelect
                            Layout.fillWidth: true
                            Layout.preferredWidth: 125 * root.widthScale
                            Layout.minimumWidth: 0
                            font.pixelSize: 10
                            visible: convertCategory.currentIndex !== 4
                            model: root.targetOptions
                            currentIndex: 0
                            onActiveFocusChanged: {
                                if (activeFocus) root.raisePanel()
                                root.setInputFocus(targetSelect, activeFocus)
                            }
                        }
                        ShellTextField {
                            id: customTarget
                            Layout.fillWidth: true
                            visible: convertCategory.currentIndex === 4
                            placeholderText: "Enter target unit or currency"
                            onAccepted: root.openWebConversion()
                            onActiveFocusChanged: root.setInputFocus(customTarget, activeFocus)
                        }
                    }

                    RowLayout {
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "search", text: "S̲earch", tip: "Open a Google search in the browser (Ctrl+S)." },
                                { id: "define", text: "D̲efine", tip: "Define the text in the selected source language (Ctrl+D)." },
                                { id: "translate", text: "T̲ranslate", tip: "Open this translation in Google Translate (Ctrl+T)." },
                                { id: "convert", text: "Co̲nvert", tip: "Open this conversion in the browser (Ctrl+O)." },
                                { id: "price", text: "P̲rice", tip: "Open the current price search in the browser (Ctrl+P)." },
                                { id: "weather", text: "W̲eather", tip: "Show weather (Ctrl+W)." },
                                { id: "color", text: "Col̲or", tip: "Show detected color (Ctrl+L)." }
                            ]

                            delegate: ShellButton {
                                id: actionBtn
                                required property var modelData
                                focusPolicy: Qt.NoFocus
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                implicitHeight: 25
                                font.pixelSize: 9
                                text: modelData.text
                                leftPadding: modelData.id === "color" ? 6 : 3
                                rightPadding: modelData.id === "color" ? 6 : 3
                                enabled: {
                                    switch (modelData.id) {
                                    case "translate": return root.expression.trim().length > 0 && languageFrom.currentText !== languageSelect.currentText
                                    case "convert": return root.hasUniversalUnit(root.expression)
                                    case "weather": return true
                                    default: return root.expression.trim().length > 0
                                    }
                                }
                                accent: true
                                darkBorder: true
                                onClicked: {
                                    switch (modelData.id) {
                                    case "search": root.openWebSearch(); break
                                    case "define": root.searchDefinition(); break
                                    case "translate": root.openGoogleTranslation(); break
                                    case "convert": root.openWebConversion(); break
                                    case "price": root.openWebSearch("current price"); break
                                    case "weather": root.searchWeather(); break
                                    case "color": root.showDetectedColor(); break
                                    }
                                }
                                ShellToolTip {
                                    parent: actionBtn
                                    visible: actionBtn.hovered
                                    text: modelData.tip
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.dictionaryMode
                            ? ((root.weatherResult || root.dictionaryApiResult)
                                ? Math.min(Math.max(260, root.height - 220), resultColumn.implicitHeight + 16)
                                : Math.min(220, resultColumn.implicitHeight + 16))
                            : 42
                        radius: 7
                        color: "#161d2a"
                        border.color: "#2b364a"

                        RowLayout {
                            anchors.fill: parent
                            anchors.topMargin: 6
                            anchors.bottomMargin: 6
                            anchors.leftMargin: 6 * root.widthScale
                            anchors.rightMargin: 6 * root.widthScale
                            visible: !root.dictionaryMode
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: calcResultText.implicitHeight
                                clip: true

                                Text {
                                    id: calcResultText
                                    width: parent.width
                                    text: root.calculationResult || (root.expression.length ? "Invalid expression" : "Enter an expression")
                                    color: root.calculationResult ? "#abc7ff" : "#8092ab"
                                    font.family: "JetBrainsMono Nerd Font Mono"
                                    font.pixelSize: 14
                                }

                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.right: parent.right
                                    width: 24
                                    visible: calcResultText.implicitWidth > calcResultText.width
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: "transparent" }
                                        GradientStop { position: 1.0; color: "#161d2a" }
                                    }
                                }
                            }
                            ShellButton {
                                font.pixelSize: 10
                                focusPolicy: Qt.NoFocus
                                text: "Copy"
                                enabled: !!root.calculationResult
                                onClicked: root.copyCalculation()
                            }
                        }

                        ColumnLayout {
                            id: resultColumn
                            anchors.fill: parent
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            anchors.leftMargin: 8 * root.widthScale
                            anchors.rightMargin: 8 * root.widthScale
                            spacing: 4
                            visible: root.dictionaryMode

                            Text {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: root.statusText
                                visible: text.length > 0
                                color: "#c4ccda"
                                font.family: "JetBrainsMono Nerd Font Mono"
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }
                            Text {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: root.googleResultTitle +
                                    (root.dictionaryApiResult && root.dictionaryPhonetic
                                        ? "  " + root.dictionaryPhonetic : "")
                                visible: text.length > 0
                                color: "#abc7ff"
                                font.family: "JetBrainsMono Nerd Font Mono"
                                font.pixelSize: 12
                                font.bold: true
                                wrapMode: Text.Wrap
                            }
                            Rectangle {
                                visible: root.colorResult
                                Layout.fillWidth: true
                                Layout.preferredHeight: 76
                                radius: 8
                                color: root.colorResult && root.detectedColor ? Qt.color(root.detectedColor) : "transparent"
                                border.color: "#607089"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: root.detectedColor.toUpperCase()
                                    color: {
                                        if (!root.colorResult || !root.detectedColor) return "#f5f7fb"
                                        var color = Qt.color(root.detectedColor)
                                        return color && color.valid &&
                                            (color.r * 0.299 + color.g * 0.587 + color.b * 0.114) > 0.55
                                            ? "#172033" : "#f5f7fb"
                                    }
                                    font.family: "JetBrainsMono Nerd Font Mono"
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                            }
                            Item {
                                visible: root.dictionaryApiResult
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(definitionColumn.implicitHeight, Math.max(180, root.height - 260))

                                ScrollView {
                                    id: definitionScrollView
                                    anchors.fill: parent
                                    clip: true
                                    ScrollBar.vertical.policy: ScrollBar.AsNeeded

                                    ColumnLayout {
                                        id: definitionColumn
                                        width: definitionScrollView.availableWidth
                                        spacing: 7

                                        Repeater {
                                            model: root.dictionaryMeanings

                                            delegate: ColumnLayout {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                spacing: 3

                                                Text {
                                                    textFormat: Text.PlainText
                                                    Layout.fillWidth: true
                                                    text: modelData.partOfSpeech
                                                    color: "#abc7ff"
                                                    font.family: "JetBrainsMono Nerd Font Mono"
                                                    font.pixelSize: 10
                                                    font.bold: true
                                                }

                                                Repeater {
                                                    model: modelData.definitions

                                                    delegate: ColumnLayout {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        spacing: 1

                                                        Text {
                                                            textFormat: Text.PlainText
                                                            Layout.fillWidth: true
                                                            text: "• " + modelData.definition
                                                            color: "#e2e8f0"
                                                            font.family: "JetBrainsMono Nerd Font Mono"
                                                            font.pixelSize: 11
                                                            wrapMode: Text.Wrap
                                                        }

                                                        Text {
                                                            textFormat: Text.PlainText
                                                            Layout.fillWidth: true
                                                            visible: modelData.example.length > 0
                                                            text: "  Example: “" + modelData.example + "”"
                                                            color: "#94a3b8"
                                                            font.family: "JetBrainsMono Nerd Font Mono"
                                                            font.pixelSize: 10
                                                            wrapMode: Text.Wrap
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                VerticalOverflowFade {
                                    target: definitionScrollView.contentItem
                                }
                            }
                            ShellButton {
                                font.pixelSize: 10
                                focusPolicy: Qt.NoFocus
                                visible: root.dictionaryApiResult && root.dictionarySourceUrl.length > 0
                                Layout.alignment: Qt.AlignRight
                                implicitHeight: 24
                                text: "Source"
                                onClicked: root.openExternalUrl(root.dictionarySourceUrl)
                                ShellToolTip {
                                    parent: parent
                                    visible: parent.hovered
                                    text: "Open dictionary source"
                                }
                            }

                            Item {
                                visible: root.googleResultText.length > 0 && !root.weatherResult && !root.dictionaryApiResult
                                Layout.fillWidth: true
                                Layout.preferredHeight: 180

                                Flickable {
                                    id: googleAnswerFlickable
                                    anchors.fill: parent
                                    contentWidth: width
                                    contentHeight: Math.max(height, googleAnswerText.implicitHeight)
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    Text {
                                        id: googleAnswerText
                                        width: googleAnswerFlickable.width
                                        text: root.googleResultText
                                        color: "#e2e8f0"
                                        font.family: "JetBrainsMono Nerd Font Mono"
                                        font.pixelSize: 11
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                    }

                                    ScrollBar.vertical: ScrollBar { }
                                }

                                VerticalOverflowFade {
                                    target: googleAnswerFlickable
                                }
                            }
                            Flickable {
                                id: weatherImageFlickable
                                visible: root.weatherResult && root.googleResultTitle.length > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: weatherImage.status === Image.Ready && weatherImage.sourceSize.height > 0
                                    ? weatherImage.height : 190
                                contentWidth: Math.max(width, weatherImage.width)
                                contentHeight: Math.max(height, weatherImage.height)
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds

                                Image {
                                    id: weatherImage
                                    width: sourceSize.width > 0 ? sourceSize.width : weatherImageFlickable.width
                                    height: sourceSize.height > 0 ? sourceSize.height : 190
                                    source: weatherImageFlickable.visible ? root.weatherImageUrl : ""
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    cache: false
                                }

                                ScrollBar.vertical: ScrollBar { }
                                ScrollBar.horizontal: ScrollBar { }
                            }
                            ShellButton {
                                font.pixelSize: 10
                                visible: root.weatherResult && root.googleResultTitle.length > 0 &&
                                    weatherProcess.imageLocation.length > 0
                                Layout.alignment: Qt.AlignRight
                                implicitHeight: 24
                                text: "Show map"
                                onClicked: root.openExternalUrl(
                                    "https://www.google.com/maps/search/?api=1&query=" +
                                    encodeURIComponent(weatherProcess.imageLocation).replace(/%20/g, "+"))
                            }
                        }
                    }

                    GridLayout {
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        columns: 4
                        rowSpacing: 4
                        columnSpacing: 6 * root.widthScale

                        Repeater {
                            model: [
                                "sin(", "cos(", "tan(", "sqrt(",
                                "ln(", "log(", "asin(", "acos(",
                                "7", "8", "9", "/",
                                "4", "5", "6", "*",
                                "1", "2", "3", "-",
                                "0", ".", "pi", "+",
                                "(", ")", "!", "^",
                                "C", "⌫", "e", "="
                            ]

                            delegate: ShellButton {
                                required property string modelData
                                readonly property bool numberKey:
                                    /^[0-9.]$/.test(modelData) || modelData === "pi" || modelData === "e"
                                readonly property bool functionKey:
                                    ["sin(", "cos(", "tan(", "sqrt(", "ln(", "log(", "asin(", "acos("]
                                        .indexOf(modelData) >= 0
                                readonly property bool operatorKey:
                                    ["+", "-", "*", "/", "^", "!", "(", ")", "="]
                                        .indexOf(modelData) >= 0
                                focusPolicy: Qt.NoFocus
                                Layout.fillWidth: true
                                implicitHeight: 25
                                font.pixelSize: 10
                                text: modelData
                                enabled: modelData !== "=" || root.expression.trim().length > 0
                                accent: modelData === "="
                                contentItem: Text {
                                    text: parent.text
                                    color: !parent.enabled ? "#657188"
                                        : (parent.functionKey ? "#75baff"
                                            : (parent.operatorKey ? "#69db9a"
                                                : (parent.accent || parent.selected || parent.hovered
                                                    ? "#abc7ff" : "#dce5f2")))
                                    font: parent.font
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                }
                                background: Rectangle {
                                    radius: 6
                                    color: !parent.enabled ? "#161d2a"
                                        : (parent.down ? (parent.danger ? "#3b1e28" : "#1d2a3e")
                                        : (parent.hovered ? (parent.danger ? "#3b1e28" : "#273650")
                                        : (parent.accent || parent.selected ? "#22334f" : "#161d2a")))
                                    border.width: 1
                                    border.color: parent.numberKey ? "#111722"
                                        : (parent.functionKey
                                            ? "#000000"
                                            : (!parent.enabled ? "#222936"
                                                : ((parent.hovered || parent.down)
                                                    ? (parent.danger ? "#ff6b81" : "#abc7ff")
                                                    : (parent.accent || parent.selected ? "#5476a4" : "#2b364a"))))
                                }
                                onClicked: {
                                    if (modelData === "C") root.expression = ""
                                    else if (modelData === "⌫") root.expression = root.expression.slice(0, -1)
                                    else if (modelData === "=") root.calculate()
                                    else root.insertToken(modelData)
                                }
                            }
                        }
                    }

                    Text {
                        visible: !root.dictionaryMode
                        Layout.fillWidth: true
                        text: "Trig functions use degrees · ^ for powers · ! for factorial"
                        color: "#8290a7"
                        font.family: "JetBrainsMono Nerd Font Mono"
                        font.pixelSize: 10
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }

            }
        }
        }
    }
}
