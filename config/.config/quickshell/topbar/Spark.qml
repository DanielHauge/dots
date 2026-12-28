pragma ComponentBehavior: Bound

import QtQuick
import "Style.js" as S

Canvas {
    id: graph

    property var samples: []
    property real maximum: 100
    property color ink: S.lavender
    property int span: 300

    onSamplesChanged: if (visible) requestPaint()
    onMaximumChanged: if (visible) requestPaint()
    onInkChanged: if (visible) requestPaint()
    onSpanChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        if (width < 2 || height < 2)
            return;

        const floor = height - 1;
        ctx.fillStyle = S.edge;
        ctx.fillRect(0, floor, width, 1);

        const values = samples.slice(-span);
        const step = (width - 1) / (span - 1);
        const start = width - 0.5 - step * (values.length - 1);
        ctx.strokeStyle = ink;
        ctx.fillStyle = ink;
        ctx.lineWidth = 1;
        ctx.lineJoin = "round";
        ctx.lineCap = "round";
        ctx.beginPath();
        let run = 0;
        let previousX = 0;
        let previousY = 0;
        for (let i = 0; i <= values.length; i++) {
            const value = values[i];
            if (!S.numeric(value)) {
                if (run === 1)
                    ctx.fillRect(previousX - 0.5, previousY - 0.5, 1, 1);
                run = 0;
                continue;
            }
            previousX = start + step * i;
            previousY = floor - Math.min(1, Math.max(0, value / Math.max(1, maximum))) * (floor - 0.5);
            if (run++ === 0)
                ctx.moveTo(previousX, previousY);
            else
                ctx.lineTo(previousX, previousY);
        }
        ctx.stroke();
    }
}
