pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import "Style.js" as S

Item {
    id: root

    required property PanelWindow panel
    property int slots: 5
    readonly property int step: 25
    readonly property list<SystemTrayItem> entries: SystemTray.items.values.filter(entry => entry.status !== Status.Passive)
    readonly property bool overflow: entries.length > slots

    function advance() {
        const end = Math.max(0, view.contentWidth - view.width);
        const current = Math.round(view.contentX / step) * step;
        view.contentX = current >= end ? 0 : Math.min(end, current + view.width);
    }

    visible: entries.length > 0
    width: Math.min(slots, entries.length) * step + (overflow ? 16 : 0)
    height: 28

    ListView {
        id: view
        width: Math.min(root.slots, root.entries.length) * root.step
        height: parent.height
        orientation: ListView.Horizontal
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        snapMode: ListView.SnapToItem
        model: root.entries

        delegate: Rectangle {
            id: tile
            required property SystemTrayItem modelData
            width: root.step
            height: view.height
            radius: 6
            color: pointer.containsMouse ? S.hover : "transparent"

            function openMenu(x: real) {
                if (!modelData.hasMenu)
                    return;
                const position = mapToItem(root.panel.contentItem, x, height);
                modelData.display(root.panel, position.x, position.y);
            }

            Image {
                anchors.centerIn: parent
                width: 16
                height: 16
                source: tile.modelData.icon
                fillMode: Image.PreserveAspectFit
                smooth: true
            }

            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 3
                width: 4
                height: 4
                radius: 2
                color: S.amber
                visible: tile.modelData.status === Status.NeedsAttention
            }

            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onClicked: function(event) {
                    if (event.button === Qt.RightButton || (event.button === Qt.LeftButton && tile.modelData.onlyMenu))
                        tile.openMenu(event.x);
                    else if (event.button === Qt.MiddleButton)
                        tile.modelData.secondaryActivate();
                    else
                        tile.modelData.activate();
                }
                onWheel: function(event) {
                    const delta = event.angleDelta.x || event.angleDelta.y;
                    if (delta)
                        tile.modelData.scroll(delta, Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y));
                }
            }

            BarTip {
                text: [tile.modelData.tooltipTitle || tile.modelData.title || tile.modelData.id,
                    tile.modelData.tooltipDescription].filter(Boolean).join("\n")
                suppressed: pointer.pressed || view.moving
            }

            Accessible.role: Accessible.Button
            Accessible.name: tile.modelData.title || tile.modelData.id
            Accessible.onPressAction: {
                if (tile.modelData.onlyMenu)
                    tile.openMenu(tile.width / 2);
                else
                    tile.modelData.activate();
            }
        }
    }

    Rectangle {
        anchors.right: parent.right
        width: 16
        height: parent.height
        visible: root.overflow
        color: more.containsMouse ? S.hover : "transparent"
        radius: 5

        Text {
            anchors.centerIn: parent
            text: "›"
            color: S.sub
            font.family: S.sans
            font.pixelSize: 15
        }

        MouseArea {
            id: more
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.advance()
            onWheel: root.advance()
        }

        BarTip { text: "Show more tray icons" }

        Accessible.role: Accessible.Button
        Accessible.name: "Show more tray icons"
        Accessible.onPressAction: root.advance()
    }
}
