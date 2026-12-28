pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import "Style.js" as S

Rectangle {
    id: chip

    property HyprlandWorkspace workspace: null
    readonly property string name: workspace ? "Workspace " + workspace.name : "No workspace"

    width: Math.min(60, Math.max(28, Math.ceil(labelMetrics.advanceWidth) + 12))
    height: 26
    radius: 6
    color: pointer.containsMouse ? "#392f4b" : "#302941"
    border.color: workspace?.focused ? "#5d4c7a" : "#493c5c"

    TextMetrics {
        id: labelMetrics
        text: label.text
        font: label.font
    }

    Text {
        id: label
        anchors.fill: parent
        anchors.leftMargin: 5
        anchors.rightMargin: 5
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: chip.workspace?.name ?? "—"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: chip.workspace?.urgent ? S.coral : chip.workspace ? S.lavender : S.dim
        font.family: S.mono
        font.pixelSize: 11
        font.weight: Font.DemiBold
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: chip.workspace ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: chip.workspace?.activate()
    }

    BarTip { text: chip.workspace ? chip.name : "" }

    Accessible.role: Accessible.Button
    Accessible.name: chip.name
    Accessible.onPressAction: chip.workspace?.activate()
}
