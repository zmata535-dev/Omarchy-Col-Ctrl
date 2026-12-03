import QtQuick

Item {
    property var target: null
    property color fadeColor: "#161d2a"
    property int fadeHeight: 18

    anchors.fill: parent
    z: 2

    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.fadeHeight
        visible: parent.target !== null && parent.target.contentHeight > parent.target.height + 1 &&
            parent.target.contentY > 1
        gradient: Gradient {
            GradientStop { position: 0.0; color: fadeColor }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.fadeHeight
        visible: parent.target !== null && parent.target.contentHeight > parent.target.height + 1 &&
            parent.target.contentY + parent.target.height < parent.target.contentHeight - 1
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: fadeColor }
        }
    }
}
