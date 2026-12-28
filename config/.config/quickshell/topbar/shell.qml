//@ pragma UseQApplication
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

ShellRoot {
    id: shell

    readonly property string output: Quickshell.env("DOTS_TOPBAR_OUTPUT") ?? ""
    readonly property PwNode sink: Pipewire.defaultAudioSink

    Telemetry { id: sharedTelemetry }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    PwObjectTracker { objects: [shell.sink] }

    Variants {
        model: Quickshell.screens.filter(screen => !shell.output || screen.name === shell.output)
        delegate: Topbar {
            required property ShellScreen modelData
            screen: modelData
            telemetry: sharedTelemetry
            date: clock.date
            sink: shell.sink
        }
    }
}
