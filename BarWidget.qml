import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as M

// omarkDash: sparkDash telemetry in the bar (sparkDash v2.95+).
//   left   = dashboard panel
//   middle = settings panel
//   right  = configurable (open web dashboard / reconnect / next item)
//   scroll = next / previous item while cycling
BarWidget {
  id: root
  moduleName: "io.github.bblicke1.omarkdash"

  readonly property color fg: (bar && bar.barForeground) ? bar.barForeground : Commons.Color.foreground
  readonly property color urgentColor: (bar && bar.urgent) ? bar.urgent : Commons.Color.urgent
  readonly property color warningColor: Commons.Color.warning
  readonly property color accentColor: Commons.Color.accent
  readonly property string fontFamily: (bar && bar.fontFamily) ? bar.fontFamily : Style.font.family

  readonly property var items: {
    var list = setting("items", null)
    return Array.isArray(list) && list.length ? list : M.defaults.items
  }
  readonly property string displayMode: String(setting("displayMode", M.defaults.displayMode))
  readonly property int cycleSeconds: Math.max(1, Number(setting("cycleSeconds", M.defaults.cycleSeconds)))
  readonly property string separator: String(setting("separator", M.defaults.separator))
  readonly property bool idleDim: setting("idleDim", M.defaults.idleDim) !== false
  readonly property int maxModelChars: Number(setting("maxModelChars", M.defaults.maxModelChars))
  readonly property string rightClick: String(setting("rightClick", M.defaults.rightClick))

  property int cycleIndex: 0
  // llm.model on "all" nodes rotates through every model being served.
  readonly property int modelCycleSeconds: Math.max(1, Number(setting("modelCycleSeconds", M.defaults.modelCycleSeconds)))
  property int modelIndex: 0
  readonly property var activeModels: { engine.revision; return M.activeModels(engine.sparks) }
  readonly property bool cyclesModels: {
    for (var i = 0; i < shownItems.length; i++) if (shownItems[i] && shownItems[i].metric === "llm.model" && shownItems[i].spark === "all") return true
    return false
  }
  readonly property var currentModel: activeModels.length ? activeModels[((modelIndex % activeModels.length) + activeModels.length) % activeModels.length] : null
  // While the model rotates, every Auto / All nodes item except fleet-wide ones
  // follows the unit (and its workers) serving the model on show. Items pinned
  // to one unit stay pinned.
  function follows(item) {
    if (!item || item.metric === "llm.model" || String(item.metric).indexOf("fleet.") === 0) return false
    var sel = item.spark || "auto"
    return sel === "auto" || sel === "all"
  }
  function selFor(item) {
    var sel = (item && item.spark) || "auto"
    return cyclesModels && currentModel && follows(item) ? "cluster:" + currentModel.spark : sel
  }
  // Record sparkline history for every model's unit, so a graph is already
  // filled in when the rotation reaches it.
  readonly property var followSeries: {
    if (!cyclesModels) return []
    var out = []
    for (var i = 0; i < activeModels.length; i++)
      for (var j = 0; j < items.length; j++)
        if (follows(items[j])) out.push({ metric: items[j].metric, spark: "cluster:" + activeModels[i].spark })
    return out
  }
  function stepModel(delta) { modelIndex = (modelIndex + delta + Math.max(1, activeModels.length)) % Math.max(1, activeModels.length) }
  readonly property var shownItems: {
    if (displayMode !== "cycle" || items.length <= 1) return items
    return [items[((cycleIndex % items.length) + items.length) % items.length]]
  }

  function open() { if (panelLoader.item) panelLoader.item.openMode("dashboard") }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function togglePanel() { if (panelLoader.item) panelLoader.item.toggleMode("dashboard") }
  function toggleSettings() { if (panelLoader.item) panelLoader.item.toggleMode("settings") }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }
  function reconnect() { engine.reconnect() }
  function step(delta) { cycleIndex = (cycleIndex + delta + items.length) % Math.max(1, items.length) }

  function openWeb() {
    var url = String(setting("dashboardUrl", "")) || engine.serverUrl
    if (bar) bar.run("omarchy-launch-webapp " + Util.shellQuote(url))
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = button
    target.hostWidget = root
    target.engine = engine
  }

  function colorFor(item, r) {
    var mode = item.color || "theme"
    if (mode === "threshold" || mode === "accent") {
      if (r.level >= 2) return urgentColor
      if (r.level === 1) return warningColor
    }
    return mode === "accent" ? accentColor : fg
  }

  // Neutralize markup-shaped dynamic text before passing into shared tooltip sinks.
  function plain(s) {
    return String(s === undefined || s === null ? "" : s).replace(/</g, "‹").replace(/>/g, "›")
  }

  function tooltip() {
    if (engine.status === "notoken") return "omarkDash: sparkDash needs a token in " + plain(engine.tokenPath)
    if (engine.status === "auth") return "omarkDash: sparkDash rejected the token in " + plain(engine.tokenPath)
    if (engine.status === "offline") return "omarkDash: cannot reach sparkDash at " + plain(engine.serverUrl)
    if (engine.status === "connecting") return "omarkDash: connecting to " + plain(engine.serverUrl) + "…"
    var lines = []
    var head = M.servingHead(engine.sparks)
    var models = M.activeModels(engine.sparks)
    for (var k = 0; k < models.length; k++) {
      var md = models[k]
      var dp = M.evaluate("llm.dp", engine.sparks, md.spark, engine.fleet, engine.alerts)
      var tp = M.evaluate("cluster.tp", engine.sparks, md.spark, engine.fleet, engine.alerts)
      lines.push((k === 0 ? "★ " : "  ") + plain(md.model) + " · " + plain(md.sparkName) + (tp.value && tp.value !== "TP1" ? " · " + tp.text : "") + " · " + dp.text + " tok/s")
    }
    for (var i = 0; i < engine.sparks.length; i++) {
      var s = engine.sparks[i]
      var staleDomains = engine.staleDomainsFor(s.id)
      var staleTag = staleDomains.length ? " [stale: " + staleDomains.join(",") + "]" : ""
      if (!s.online) { lines.push(plain(s.name) + "  offline"); continue }
      var role = M.resolveRole(s)
      var tag = M.isNas(s) ? " (NAS)" : role === "worker" ? " (worker)" : head && head.id === s.id ? " (head)" : ""
      if (M.isNas(s)) {
        var cu = M.evaluate("cpu.util", engine.sparks, s.id, engine.fleet, engine.alerts).text
        var mp = M.evaluate("mem.pct", engine.sparks, s.id, engine.fleet, engine.alerts).text
        var dk = M.evaluate("disk.pct", engine.sparks, s.id, engine.fleet, engine.alerts).text
        lines.push(plain(s.name) + tag + "  CPU " + cu + " · RAM " + mp + " · Disk " + dk + staleTag)
      } else {
        var g = M.evaluate("gpu.util", engine.sparks, s.id, engine.fleet, engine.alerts).text
        var t = M.evaluate("gpu.temp", engine.sparks, s.id, engine.fleet, engine.alerts).text
        var p = M.evaluate("gpu.power", engine.sparks, s.id, engine.fleet, engine.alerts).text
        var c = M.evaluate("gpu.clock", engine.sparks, s.id, engine.fleet, engine.alerts).text
        lines.push(plain(s.name) + tag + "  " + g + " · " + t + " · " + p + " · " + c + staleTag)
      }
      if (s.llmMovedTo && s.llmMovedTo.message) lines.push("  ↳ " + plain(s.llmMovedTo.message))
    }
    var alerts = engine.alerts || []
    for (var a = 0; a < Math.min(alerts.length, 4); a++) {
      var al = alerts[a]
      lines.push((al.severity === "critical" ? "✖ " : "⚠ ") + plain(al.unitName || al.unitId) + ": " + plain(al.label || al.summary || al.ruleName))
    }
    if (alerts.length > 4) lines.push("  +" + (alerts.length - 4) + " more alerts")
    if (engine.status === "stale") lines.push("Telemetry is stale")
    lines.push("Left: dashboard · Middle: settings")
    return lines.join("\n")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Engine {
    id: engine
    settings: root.settings
    extraSeries: (panelLoader.item ? panelLoader.item.wantedSeries : []).concat(root.followSeries)
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  Timer {
    interval: root.cycleSeconds * 1000
    repeat: true
    running: root.displayMode === "cycle" && root.items.length > 1 && !hover.hovered
    onTriggered: root.step(1)
  }

  Timer {
    interval: root.modelCycleSeconds * 1000
    repeat: true
    running: root.cyclesModels && root.activeModels.length > 1 && !hover.hovered
    onTriggered: root.stepModel(1)
  }

  HoverHandler { id: hover }

  IpcHandler {
    target: "io.github.bblicke1.omarkdash"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function openSettings(): void { root.toggleSettings() }
    function reconnect(): void { root.broadcast("reconnect") }
    function web(): void { root.openWeb() }
    function status(): string { return engine.status }
    function debug(): string {
      return JSON.stringify({
        status: engine.status,
        transport: engine.transportName,
        ws: engine.wsAvailable,
        sparks: engine.sparks.length,
        alerts: engine.alerts.length,
        staleUnits: Object.keys(engine.staleCollectors || {}).length,
        serverVersion: engine.updateStatus ? engine.updateStatus.currentVersion : null,
        error: engine.lastError,
        panel: panelLoader.status === Loader.Ready ? "ready" : panelLoader.status === Loader.Error ? "error" : "loading",
        opened: panelLoader.item ? panelLoader.item.opened : null,
        mode: panelLoader.item ? panelLoader.item.mode : null,
        at: (function() { var g = button.mapToItem(null, 0, 0); return [Math.round(g.x), Math.round(g.y), Math.round(button.width)] })()
      })
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    tooltipText: { engine.revision; engine.status; return root.tooltip() }
    active: false
    horizontalMargin: 8
    fixedWidth: root.vertical ? -1 : content.implicitWidth + Style.space(14)
    fixedHeight: root.vertical ? Math.max(Style.bar.iconSlot, vcontent.implicitHeight + Style.space(8)) : -1

    onPressed: function(code) {
      if (code === Qt.MiddleButton) root.toggleSettings()
      else if (code === Qt.RightButton) {
        if (root.rightClick === "reconnect") root.reconnect()
        else if (root.rightClick === "cycle") root.step(1)
        else if (root.rightClick === "settings") root.toggleSettings()
        else root.openWeb()
      } else root.togglePanel()
    }
    onWheelMoved: function(delta) {
      if (root.displayMode === "cycle") root.step(delta > 0 ? -1 : 1)
      else if (root.cyclesModels) root.stepModel(delta > 0 ? -1 : 1)
    }

    // Horizontal bar
    Row {
      id: content
      visible: !root.vertical
      anchors.centerIn: parent
      spacing: root.separator === "space" ? Style.space(10) : Style.space(6)

      Text {
        visible: !engine.live && engine.status !== "stale"
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󱐋 " + ({ notoken: "no token", auth: "auth", offline: "offline", connecting: "…" })[engine.status]
        color: engine.status === "connecting" ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55) : root.urgentColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Repeater {
        model: engine.live || engine.status === "stale" ? root.shownItems : []

        Row {
          id: cell
          required property var modelData
          required property int index
          readonly property var r: { engine.revision; return M.evaluate(modelData.metric, engine.sparks, root.selFor(modelData), engine.fleet, engine.alerts) }
          readonly property string style: modelData.style || "icon"
          readonly property bool numeric: r.def ? r.def.kind === "num" : false
          readonly property bool hasSeries: numeric || (r.def && !!r.def.series)
          readonly property color tint: root.colorFor(modelData, r)
          readonly property bool modelCycle: modelData.metric === "llm.model" && modelData.spark === "all"
          readonly property string valueText: modelCycle ? (root.currentModel ? M.truncate(root.currentModel.model, root.maxModelChars) : "—")
                                            : modelData.metric === "llm.model" ? M.truncate(r.text, root.maxModelChars) : r.text
          readonly property bool idle: modelCycle ? !(root.currentModel && root.currentModel.busy) : r.idle

          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          opacity: engine.status === "stale" ? 0.45 : (root.idleDim && idle ? 0.6 : 1)

          Text {
            visible: cell.index > 0 && root.separator !== "space"
            anchors.verticalCenter: parent.verticalCenter
            rightPadding: Style.space(2)
            textFormat: Text.PlainText
            text: root.separator === "bar" ? "│" : "·"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.35)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            visible: cell.style === "icon" || cell.style === "gauge" || (cell.style === "graph" && !cell.hasSeries)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cell.r.def ? cell.r.def.glyph : ""
            color: cell.tint
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          Text {
            visible: cell.style === "label" || cell.style === "dot"
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cell.r.def ? cell.r.def.short : ""
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Rectangle {
            visible: cell.style === "dot"
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(7)
            height: width
            radius: width / 2
            color: cell.r.value === null ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.3)
                   : cell.r.level >= 2 ? root.urgentColor : cell.r.level === 1 ? root.warningColor
                   : (modelData.color === "accent" ? root.accentColor : root.fg)
          }

          // Meter
          Rectangle {
            visible: cell.style === "gauge" && cell.numeric
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(30)
            height: Math.max(3, Style.space(5))
            radius: height / 2
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.16)

            Rectangle {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              height: parent.height
              radius: parent.radius
              width: Math.round(parent.width * Math.max(0, Math.min(1, (Number(cell.r.value) || 0) / Math.max(1, cell.r.max))))
              color: cell.tint
              Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
            }
          }

          Sparkline {
            visible: cell.style === "graph" && cell.hasSeries
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(38)
            height: Math.round(root.barSize * 0.55)
            values: { engine.revision; return engine.seriesFor(modelData.metric, root.selFor(modelData)) }
            capacity: engine.historyPoints
            stroke: cell.tint
            floor: cell.numeric && cell.r.def.unit === "%" ? 100 : 1
            maxValue: cell.numeric && cell.r.def.unit === "%" ? 100 : 0
          }

          Text {
            visible: cell.style !== "dot" && !(cell.style === "gauge" && cell.numeric)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: cell.valueText
            color: cell.tint
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
          }
        }
      }
    }

    // Vertical bar: compact values stacked.
    Column {
      id: vcontent
      visible: root.vertical
      anchors.centerIn: parent
      spacing: Style.space(4)

      Text {
        visible: !engine.live
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: "󱐋"
        color: engine.status === "connecting" || engine.status === "stale" ? root.fg : root.urgentColor
        font.family: root.fontFamily
        font.pixelSize: Style.bar.iconFont
      }

      Repeater {
        model: engine.live ? root.shownItems : []

        Column {
          required property var modelData
          readonly property var r: { engine.revision; return M.evaluate(modelData.metric, engine.sparks, root.selFor(modelData), engine.fleet, engine.alerts) }
          anchors.horizontalCenter: parent.horizontalCenter
          opacity: root.idleDim && r.idle ? 0.6 : 1

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: parent.r.def ? parent.r.def.glyph : ""
            color: root.colorFor(parent.modelData, parent.r)
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: M.truncate(parent.modelData.metric === "llm.model" && parent.modelData.spark === "all" && root.currentModel ? root.currentModel.model : parent.r.text, 4)
            color: root.colorFor(parent.modelData, parent.r)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
