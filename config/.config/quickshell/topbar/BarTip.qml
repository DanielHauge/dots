pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "Style.js" as S

// Transient, non-grabbing hover detail; no extra persistent shell surface.
Item {
    id: root
    required property string text
    property bool suppressed: false
    property bool ready: false

    anchors.fill: parent

    HoverHandler {
        id: hover
        onHoveredChanged: if (!hovered) root.ready = false
    }

    Timer {
        interval: 475
        running: hover.hovered && !root.suppressed && root.text !== ""
        onTriggered: root.ready = true
    }

    PopupWindow {
        anchor.item: root
        anchor.edges: Edges.Bottom | Edges.Left
        anchor.gravity: Edges.Bottom | Edges.Right
        anchor.margins.bottom: 7
        visible: root.ready && hover.hovered && !root.suppressed && root.visible && root.text !== ""
        implicitWidth: Math.min(340, label.implicitWidth + 26)
        implicitHeight: label.implicitHeight + 20
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: S.panel
            border.color: S.edge
            radius: 8
        }

        Text {
            id: label
            anchors.fill: parent
            anchors.leftMargin: 13
            anchors.rightMargin: 13
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            text: root.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: S.sans
            font.pixelSize: 12
            color: S.text
        }
    }
}
