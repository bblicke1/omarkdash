import QtQuick

// Minimal line + fill sparkline. NaN samples (unit offline) break the line.
Canvas {
  id: root

  property var values: []
  property color stroke: "white"
  property real fillAlpha: 0.18
  property real lineWidth: 1.25
  // Fixed scale when > 0, otherwise the series' own peak (never below floor).
  property real maxValue: 0
  property real floor: 1
  property int capacity: 0

  onValuesChanged: requestPaint()
  onStrokeChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var v = values || []
    if (v.length < 2 || width <= 0 || height <= 0) return
    var peak = maxValue
    if (peak <= 0) {
      peak = floor
      for (var i = 0; i < v.length; i++) if (isFinite(v[i]) && v[i] > peak) peak = v[i]
    }
    var slots = Math.max(capacity, v.length)
    var step = width / Math.max(1, slots - 1)
    var x0 = width - (v.length - 1) * step
    var pad = lineWidth
    function yOf(val) { return pad + (height - 2 * pad) * (1 - Math.max(0, Math.min(1, val / peak))) }

    var runs = []
    var run = []
    for (var j = 0; j < v.length; j++) {
      if (isFinite(v[j])) run.push({ x: x0 + j * step, y: yOf(v[j]) })
      else if (run.length) { runs.push(run); run = [] }
    }
    if (run.length) runs.push(run)

    for (var r = 0; r < runs.length; r++) {
      var pts = runs[r]
      if (pts.length < 2) continue
      ctx.beginPath()
      ctx.moveTo(pts[0].x, height)
      for (var a = 0; a < pts.length; a++) ctx.lineTo(pts[a].x, pts[a].y)
      ctx.lineTo(pts[pts.length - 1].x, height)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(stroke.r, stroke.g, stroke.b, fillAlpha)
      ctx.fill()

      ctx.beginPath()
      ctx.moveTo(pts[0].x, pts[0].y)
      for (var b = 1; b < pts.length; b++) ctx.lineTo(pts[b].x, pts[b].y)
      ctx.lineWidth = lineWidth
      ctx.lineJoin = "round"
      ctx.strokeStyle = stroke
      ctx.stroke()
    }
  }
}
