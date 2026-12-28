pragma ComponentBehavior: Bound

import QtQuick
import "Style.js" as S

Item {
    id: root

    required property string label
    required property string detail
    property var value: null
    property var history: []
    property bool compact: false
    property color accent: S.lavender
    property int warm: 70
    property int hot: 90
    readonly property color stateInk: !S.numeric(value) ? S.dim : value >= hot ? S.coral : value >= warm ? S.amber : accent

    width: compact ? 38 : 100
    height: compact ? 32 : 30

    Text {
        anchors.left: parent.left
        y: root.compact ? 1 : 0
        text: root.label
        color: S.sub
        font.family: S.sans
        font.pixelSize: root.compact ? 9 : 10
        font.weight: Font.DemiBold
        font.letterSpacing: 0.9
    }

    Text {
        anchors.left: parent.left
        y: root.compact ? 11 : 13
        text: S.percent(root.value)
        color: S.numeric(root.value) && root.value < root.warm ? S.text : root.stateInk
        font.family: S.mono
        font.pixelSize: root.compact ? 11 : 13
        font.weight: Font.Medium
    }

    Spark {
        anchors.right: parent.right
        width: root.compact ? root.width : Math.min(55, root.width - 38)
        y: root.compact ? 25 : 4
        height: root.compact ? 6 : 21
        samples: root.history
        span: root.compact ? 45 : 300
        ink: root.stateInk
    }

    BarTip { text: root.detail }
}
