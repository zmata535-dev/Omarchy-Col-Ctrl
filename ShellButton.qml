import QtQuick
import QtQuick.Controls

Button {
    id: root

    font.family: "JetBrainsMono Nerd Font Mono"
    font.weight: Font.Light
    property bool selected: false
    property bool accent: false
    property bool danger: false
    property bool darkBorder: false
    readonly property bool isHighlighted: accent || selected
    readonly property bool isPressedOrHovered: hovered || down

    implicitHeight: 30
    font.pixelSize: 12

    background: Rectangle {
        radius: 6
        color: !root.enabled ? "#161d2a"
            : (root.danger && root.isPressedOrHovered ? "#3b1e28"
            : (root.down ? "#1d2a3e"
            : (root.hovered ? "#273650"
            : (root.isHighlighted ? "#22334f" : "#161d2a"))))
        border.width: 1
        border.color: !root.enabled ? "#222936"
            : (root.darkBorder ? "#111722"
            : ((root.isPressedOrHovered || root.activeFocus) ? (root.danger ? "#ff6b81" : "#abc7ff")
            : (root.isHighlighted ? "#5476a4" : "#2b364a")))
    }

    contentItem: Text {
        text: root.text
        color: !root.enabled ? "#657188"
            : (root.danger && root.isPressedOrHovered ? "#ffb3ba"
            : ((root.isHighlighted || root.hovered) ? "#abc7ff" : "#dce5f2"))
        font: root.font
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
