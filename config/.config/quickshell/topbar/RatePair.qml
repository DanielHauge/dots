pragma ComponentBehavior: Bound

import QtQuick
import "Style.js" as S

Item {
    id: root

    required property string label
    required property string detail
    required property string firstMark
    required property string secondMark
    property var first: null
    property var second: null
    property var firstHistory: []
    property var secondHistory: []
    property var capacity: null
    property bool compact: false
    property bool network: false
    property bool graph: false
    property color firstInk: S.mint
    property color secondInk: S.lavender

    width: (compact ? (network ? 91 : 66) : (network ? 132 : 120)) + (graph ? 54 : 0)
    height: 32

    component Lane: Item {
        id: lane
        required property string mark
        required property color accent
        property var value: null
        property var history: []
        readonly property bool valid: S.numeric(value)
        readonly property bool idle: valid && value === 0
        readonly property int level: !valid || idle || !S.numeric(root.capacity) ? 0
            : Math.min(4, Math.max(1, Math.ceil(4 * value / Math.max(1, root.capacity))))

        width: root.width
        height: 14

        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: root.compact ? 0 : 30
            text: lane.mark
            color: !lane.valid || lane.idle ? S.dim : lane.accent
            font.family: S.sans
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: root.compact ? 12 : 40
            width: root.compact ? 50 : 60
            horizontalAlignment: Text.AlignRight
            text: S.rate(lane.value)
            color: !lane.valid || lane.idle ? S.dim : S.text
            font.family: S.mono
            font.pixelSize: root.compact ? 10 : 11
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: root.graph ? 56 : 1
            visible: root.network
            spacing: 2
            Repeater {
                model: 4
                delegate: Rectangle {
                    required property int index
                    anchors.bottom: parent.bottom
                    width: 3
                    height: 3 + 2 * index
                    radius: 1
                    color: index < lane.level ? lane.accent : S.edge
                }
            }
        }

        Spark {
            visible: root.graph
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 47
            height: 11
            samples: root.graph ? lane.history : []
            maximum: S.numeric(root.capacity) ? root.capacity : 1
            ink: lane.accent
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.compact
        text: root.label
        color: S.sub
        font.family: S.sans
        font.pixelSize: 9
        font.weight: Font.DemiBold
        font.letterSpacing: 0.65
    }

    Lane { y: 2; mark: root.firstMark; value: root.first; history: root.firstHistory; accent: root.firstInk }
    Lane { y: 16; mark: root.secondMark; value: root.second; history: root.secondHistory; accent: root.secondInk }

    BarTip { text: root.detail }
}
