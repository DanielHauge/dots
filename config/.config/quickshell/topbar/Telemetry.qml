pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    readonly property int historyLength: 300
    readonly property var series: ["cpu", "memory", "gpu", "download", "upload"]
    property var sample: ({})
    property var history: ({})
    property double lastSample: 0
    property int retryDelay: 2000

    function append(frame) {
        const next = {};
        for (const key of series) {
            const value = frame[key];
            const previous = history[key] ?? [];
            next[key] = previous.slice(-historyLength + 1);
            next[key].push(typeof value === "number" && Number.isFinite(value) ? value : null);
        }
        history = next;
        sample = frame;
    }

    function accept(line) {
        let frame;
        try {
            frame = JSON.parse(line);
        } catch (error) {
            return;
        }
        if (!frame || typeof frame !== "object" || !("cpu" in frame))
            return;

        lastSample = Date.now();
        retryDelay = 2000;
        if (frame.reset_history === true)
            history = ({});
        append(frame);
    }

    function retry() {
        if (restart.running)
            return;
        lastSample = 0;
        append({});
        restart.interval = retryDelay;
        restart.start();
        retryDelay = Math.min(30000, retryDelay * 2);
    }

    Component.onCompleted: collector.running = true

    Process {
        id: collector
        command: ["python3", "-u", Quickshell.shellDir + "/collector.py"]
        stdout: SplitParser { onRead: line => root.accept(line) }
        onStarted: root.lastSample = Date.now()
        onExited: root.retry()
    }

    Timer {
        id: restart
        onTriggered: collector.running = true
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            if (!collector.running) {
                if (restart.running)
                    root.append({});
                else
                    root.retry();
            } else if (root.lastSample > 0 && Date.now() - root.lastSample > 8000) {
                root.append({});
                if (Date.now() - root.lastSample > 20000)
                    collector.signal(9);
            }
        }
    }
}
