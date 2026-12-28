pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import "Style.js" as S

PanelWindow {
    id: bar

    required property Telemetry telemetry
    required property date date
    property PwNode sink: null
    readonly property PwNodeAudio audio: sink?.audio ?? null
    readonly property bool compact: width < 1040
    readonly property bool rich: width >= 1320
    readonly property HyprlandMonitor monitor: screen ? Hyprland.monitorFor(screen) : null
    readonly property HyprlandWorkspace workspace: monitor?.activeWorkspace ?? null
    readonly property HyprlandToplevel focused: Hyprland.activeToplevel?.monitor === monitor ? Hyprland.activeToplevel : null
    property HyprlandToplevel remembered: null
    readonly property HyprlandToplevel app: focused ?? (remembered && remembered.workspace === workspace ? remembered : workspace?.toplevels.values[0] ?? null)
    readonly property string appId: app?.wayland?.appId || app?.lastIpcObject.class || app?.lastIpcObject.initialClass || ""
    readonly property string appName: app ? (appId && DesktopEntries.heuristicLookup(appId)?.name || appId || app.title || "Application") : "Desktop"
    readonly property UPowerDevice battery: {
        const physical = UPower.devices.values.find(device => device.isLaptopBattery && device.isPresent);
        const display = UPower.displayDevice;
        return physical ? (display.ready && display.isLaptopBattery ? display : physical) : null;
    }
    readonly property var sample: telemetry.sample
    readonly property var hist: telemetry.history

    onFocusedChanged: if (focused) remembered = focused

    objectName: "DotsTopbar"
    WlrLayershell.namespace: "dots-topbar"
    WlrLayershell.layer: WlrLayer.Top
    anchors { left: true; top: true; right: true }
    implicitHeight: 42
    exclusiveZone: 42
    color: "transparent"

    component Rule: Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: 18
        color: S.edge
    }

    component ResourceMetric: Metric {
        compact: bar.compact
        width: bar.compact ? 38 : bar.rich ? 100 : 87
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#f523242b" }
            GradientStop { position: 1; color: "#f518191f" }
        }
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: "#383946"
    }

    Item {
        id: leftArea
        x: bar.compact ? 8 : 16
        width: Math.max(0, telemetryRail.x - x - (bar.compact ? 7 : 12))
        height: 41
        clip: true

        WorkspaceChip {
            id: workspaceChip
            anchors.verticalCenter: parent.verticalCenter
            workspace: bar.workspace
        }

        Rule { x: workspaceChip.width + (bar.compact ? 5 : 10) }

        Item {
            anchors.left: workspaceChip.right
            anchors.leftMargin: bar.compact ? 12 : 22
            anchors.right: parent.right
            height: parent.height

            Text {
                id: appGlyph
                anchors.verticalCenter: parent.verticalCenter
                visible: !bar.compact || bar.width >= 755
                text: "\uf2d0"
                font.family: S.icons
                font.pixelSize: 13
                color: bar.app ? S.lavender : S.dim
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: appGlyph.visible ? 23 : 0
                width: Math.max(0, Math.min(360, parent.width - x))
                text: bar.appName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: S.sans
                font.pixelSize: bar.compact ? 11 : 13
                font.weight: Font.Medium
                color: bar.app ? S.text : S.dim
            }

            BarTip { text: bar.app?.title || bar.appId || "" }
        }
    }

    Rectangle {
        id: telemetryRail

        readonly property real rightLimit: controls.x - (bar.compact ? 8 : 16) - width
        x: Math.round(Math.max(0, Math.min((bar.width - width) / 2, rightLimit)))
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -0.5
        width: measures.implicitWidth + (bar.compact ? 14 : bar.rich ? 28 : 24)
        height: 36
        radius: 8
        color: "#22232b"
        border.color: "#30313c"

        Row {
            id: measures
            anchors.centerIn: parent
            spacing: bar.compact ? 7 : bar.rich ? 13 : 11

            ResourceMetric {
                anchors.verticalCenter: parent.verticalCenter
                label: "CPU"
                value: bar.sample.cpu ?? null
                history: bar.hist.cpu ?? []
                detail: "CPU · " + S.percent(value)
                    + (S.numeric(bar.sample.temperature) ? " · " + Math.round(bar.sample.temperature) + " °C" : "")
                    + (S.numeric(bar.sample.frequency) ? " · " + (bar.sample.frequency / 1000).toFixed(2) + " GHz" : "")
            }

            ResourceMetric {
                anchors.verticalCenter: parent.verticalCenter
                label: "RAM"
                value: bar.sample.memory ?? null
                history: bar.hist.memory ?? []
                accent: S.mint
                warm: 75
                detail: "Memory · " + S.percent(value)
                    + (S.numeric(bar.sample.memory_total) ? "\n" + S.memory(bar.sample.memory_total) + " total" : "")
                    + (S.numeric(bar.sample.memory_available) ? " · " + S.memory(bar.sample.memory_available) + " available" : "")
            }

            ResourceMetric {
                anchors.verticalCenter: parent.verticalCenter
                label: "GPU"
                value: bar.sample.gpu ?? null
                history: bar.hist.gpu ?? []
                accent: "#a5baf2"
                warm: 80
                hot: 95
                detail: (bar.sample.gpu_name || "GPU") + " · " + S.percent(value)
            }

            Rule {}

            RatePair {
                anchors.verticalCenter: parent.verticalCenter
                compact: bar.compact
                network: true
                graph: bar.rich
                label: "NET"
                firstMark: "↓"
                secondMark: "↑"
                first: bar.sample.download ?? null
                second: bar.sample.upload ?? null
                firstHistory: bar.hist.download ?? []
                secondHistory: bar.hist.upload ?? []
                capacity: bar.sample.network_scale ?? null
                detail: (bar.sample.network ? "Network · " + bar.sample.network : "Network unavailable")
                    + "\nDownload " + S.rate(first) + " · Upload " + S.rate(second)
                    + (S.numeric(capacity) ? "\nMeter scale " + S.rate(capacity) : "")
            }

            Rule {}

            RatePair {
                anchors.verticalCenter: parent.verticalCenter
                compact: bar.compact
                label: "DISK"
                firstMark: "R"
                secondMark: "W"
                firstInk: S.amber
                secondInk: S.coral
                first: bar.sample.read ?? null
                second: bar.sample.write ?? null
                detail: "Disk" + (bar.sample.disks?.length ? " · " + bar.sample.disks.join(", ") : "")
                    + "\nRead " + S.rate(first) + " · Write " + S.rate(second)
            }
        }
    }

    Row {
        id: controls
        anchors.right: parent.right
        anchors.rightMargin: bar.compact ? 8 : 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: bar.compact ? 5 : 10

        TrayStrip {
            anchors.verticalCenter: parent.verticalCenter
            panel: bar
            slots: bar.width < 755 ? 1 : bar.compact ? 3 : bar.rich ? 6 : 4
        }

        Rectangle {
            id: volume
            readonly property bool muted: bar.audio?.muted ?? false
            readonly property string level: bar.audio ? S.percent(bar.audio.volume * 100) : "—"
            anchors.verticalCenter: parent.verticalCenter
            width: bar.compact ? 51 : 62
            height: 28
            radius: 6
            color: volumePointer.containsMouse && bar.audio ? S.hover : "transparent"

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: bar.compact ? 5 : 4
                text: volume.muted || !bar.audio || !bar.audio.volume ? "\uf026" : "\uf028"
                color: !bar.audio || volume.muted ? S.dim : S.lavender
                font.family: S.icons
                font.pixelSize: 14
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: bar.compact ? 22 : 27
                text: volume.level
                color: volume.muted ? S.dim : S.text
                font.family: S.mono
                font.pixelSize: 11
            }

            MouseArea {
                id: volumePointer
                anchors.fill: parent
                enabled: bar.audio !== null
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (bar.audio) bar.audio.muted = !bar.audio.muted
                onWheel: function(event) {
                    if (!bar.audio)
                        return;
                    const delta = event.angleDelta.y || event.angleDelta.x || event.pixelDelta.y || event.pixelDelta.x;
                    if (delta)
                        bar.audio.volume = Math.max(0, Math.min(Math.max(1, bar.audio.volume), bar.audio.volume + (delta > 0 ? 0.03 : -0.03)));
                }
            }

            BarTip {
                text: bar.audio ? (bar.sink?.description || "Audio output") + " · " + volume.level + (volume.muted ? " · Muted" : "")
                    + "\nClick to mute or unmute · scroll for volume" : "Audio output unavailable"
            }

            Accessible.role: Accessible.Button
            Accessible.name: bar.audio ? (volume.muted ? "Unmute audio" : "Mute audio") : "Audio unavailable"
            Accessible.onPressAction: if (bar.audio) bar.audio.muted = !bar.audio.muted
        }

        Item {
            id: batteryStatus
            readonly property real charge: Math.max(0, Math.min(1, bar.battery?.percentage ?? 0))
            readonly property bool charging: bar.battery?.state === UPowerDeviceState.Charging
            readonly property color ink: charging ? S.mint : charge <= 0.15 ? S.coral : charge <= 0.30 ? S.amber : S.sub
            anchors.verticalCenter: parent.verticalCenter
            visible: bar.battery !== null
            width: 49
            height: 28

            Rectangle {
                id: cell
                anchors.verticalCenter: parent.verticalCenter
                width: 13
                height: 8
                radius: 2
                color: "transparent"
                border.color: batteryStatus.ink

                Rectangle {
                    x: 2
                    y: 2
                    width: Math.round(9 * batteryStatus.charge)
                    height: 4
                    radius: 1
                    color: batteryStatus.ink
                }
            }

            Rectangle {
                anchors.left: cell.right
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 4
                radius: 1
                color: batteryStatus.ink
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 19
                text: S.percent(batteryStatus.charge * 100)
                color: batteryStatus.ink
                font.family: S.mono
                font.pixelSize: 11
            }

            BarTip {
                text: "Battery · " + S.percent(batteryStatus.charge * 100) + (batteryStatus.charging ? " · charging" : "")
            }
        }

        Rule {}

        Item {
            id: calendar
            anchors.verticalCenter: parent.verticalCenter
            width: bar.compact ? 43 : time.implicitWidth + day.implicitWidth + 12
            height: 32

            Text {
                id: time
                x: bar.compact ? Math.round((parent.width - width) / 2) : 0
                y: bar.compact ? 1 : Math.round((parent.height - height) / 2)
                text: Qt.formatDateTime(bar.date, "hh:mm")
                color: S.text
                font.family: S.mono
                font.pixelSize: bar.compact ? 12 : 14
                font.weight: Font.DemiBold
            }

            Text {
                id: day
                x: bar.compact ? Math.round((parent.width - width) / 2) : time.width + 12
                y: bar.compact ? 17 : Math.round((parent.height - height) / 2)
                text: Qt.formatDateTime(bar.date, bar.compact ? "dd/MM" : "ddd, d MMM")
                color: S.sub
                font.family: S.sans
                font.pixelSize: bar.compact ? 10 : 11
                font.weight: Font.Medium
            }

            BarTip { text: Qt.formatDateTime(bar.date, "dddd, d MMMM yyyy") }
        }
    }
}
