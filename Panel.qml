import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Ui
import "Metrics.js" as M

// omarkDash panel: serving model, fleet power, and one card per
// unit. The same popup flips to Settings (middle-click, or "s").
Panel {
  id: root
  moduleName: "io.github.bblicke1.omarkdash"
  ipcTarget: "io.github.bblicke1.omarkdash.panel"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var engine: null
  readonly property var barIdentity: hostWidget || root

  property string mode: "dashboard"

  readonly property color fg: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.55)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.14)
  readonly property color accent: Color.accent
  readonly property color urgentColor: bar ? bar.urgent : Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int panelWidth: Math.max(360, Math.min(1000, Number(setting("panelWidth", M.defaults.panelWidth))))
  readonly property var sections: {
    var s = setting("panelSections", null)
    return Array.isArray(s) ? s : M.defaults.panelSections
  }
  readonly property bool showOffline: setting("showOfflineNodes", M.defaults.showOfflineNodes) !== false
  readonly property int nodeColumns: panelWidth >= 640 ? 2 : 1

  readonly property var sparks: engine ? engine.sparks : []
  readonly property int rev: engine ? engine.revision : 0
  readonly property string sparkIds: {
    var ids = []
    for (var i = 0; i < sparks.length; i++) ids.push(sparks[i].id)
    return ids.join(",")
  }

  // Series the panel draws, recorded by the engine alongside the bar's own.
  readonly property var wantedSeries: {
    var out = [
      { metric: "llm.decode", spark: "auto" },
      { metric: "llm.prefill", spark: "auto" },
      { metric: "fleet.watts", spark: "auto" }
    ]
    var ids = sparkIds ? sparkIds.split(",") : []
    for (var i = 0; i < ids.length; i++) {
      out.push({ metric: "gpu.util", spark: ids[i] })
      out.push({ metric: "gpu.power", spark: ids[i] })
    }
    return out
  }

  function has(section) { return sections.indexOf(section) >= 0 }
  function ev(metric, sel) { return M.evaluate(metric, root.sparks, sel, engine ? engine.fleet : null) }
  function series(metric, sel) { rev; return engine ? engine.seriesFor(metric, sel) : [] }
  function levelColor(level, base) { return level >= 2 ? urgentColor : level === 1 ? accent : base }
  function clamp01(v) { v = Number(v); return isFinite(v) ? Math.max(0, Math.min(1, v)) : 0 }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function openMode(next) {
    root.mode = next
    root.controller.show()
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }
  function toggleMode(next) {
    if (root.opened && root.mode === next) root.close()
    else root.openMode(next)
  }
  function open() { openMode("dashboard") }
  function close() {
    root.controller.hide()
    setCenterHoverRevealSuppressed(false)
  }
  function toggle() { toggleMode("dashboard") }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCenterHoverRevealSuppressed(value) {
    if (!root.bar) return
    if (typeof root.bar.setCenterHoverRevealSuppressed === "function") root.bar.setCenterHoverRevealSuppressed(value)
  }

  function statusLine() {
    if (!engine) return ""
    switch (engine.status) {
    case "live": {
      var up = 0
      for (var i = 0; i < sparks.length; i++) if (sparks[i].online) up++
      return "live · " + (engine.refreshInterval / 1000) + " s · " + up + "/" + sparks.length + " nodes online"
    }
    case "stale": return "stale · last frame " + Math.round((engine.nowMs - engine.lastSnapshotAt) / 1000) + " s ago"
    case "connecting": return "connecting to " + engine.serverUrl
    case "notoken": return "no token · " + engine.tokenPath
    case "auth": return "token rejected · check " + engine.tokenPath
    default: return engine.lastError || "offline"
    }
  }

  function llmState(head) {
    var list = (head && head.metrics && head.metrics.llm) || []
    var running = 0
    for (var i = 0; i < list.length; i++) {
      if (list[i].prefillActive) return "prefilling"
      if (list[i].decodeActive) return "decoding"
      running += M.num(list[i].requestsRunning) || 0
    }
    return running > 0 ? "busy" : "idle"
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(root.panelWidth))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(820))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.mode === "settings") root.mode = "dashboard"
        else root.close()
      }
      onActivateRequested: if (root.engine) root.engine.reconnect()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "s" || t === "S") root.mode = root.mode === "settings" ? "dashboard" : "settings"
        else if (t === "r" || t === "R") { if (root.engine) root.engine.reconnect() }
        else if (t === "o" || t === "O") { if (root.hostWidget) root.hostWidget.openWeb() }
      }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0)
          flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + dy * Style.space(56)))
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(12)

          // ─── Header ───────────────────────────────────────────
          Item {
            width: parent.width
            implicitHeight: Math.max(brand.implicitHeight, actions.height)

            Row {
              id: brand
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󱐋"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)
                Text {
                  text: root.mode === "settings" ? "omarkDash · Settings" : "omarkDash"
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                  font.bold: true
                }
                Row {
                  spacing: Style.space(6)
                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(6); height: width; radius: width / 2
                    color: root.engine && root.engine.live ? root.accent
                           : root.engine && root.engine.status === "connecting" ? root.dim : root.urgentColor
                  }
                  Text {
                    text: { root.rev; root.engine ? root.engine.nowMs : 0; return root.statusLine() }
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }

            Row {
              id: actions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              PanelActionButton {
                visible: root.mode === "settings"
                iconText: "󰅁"
                tooltipText: "Back (Esc)"
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: root.mode = "dashboard"
              }
              PanelActionButton {
                iconText: "󰖟"
                tooltipText: "Open sparkDash (o)"
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: if (root.hostWidget) root.hostWidget.openWeb()
              }
              PanelActionButton {
                iconText: "󰑐"
                tooltipText: "Reconnect (r)"
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: if (root.engine) root.engine.reconnect()
              }
              PanelActionButton {
                visible: root.mode !== "settings"
                iconText: "󰒓"
                tooltipText: "Settings (s · middle-click)"
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: root.mode = "settings"
              }
            }
          }

          Loader {
            width: parent.width
            active: root.mode === "settings"
            visible: active
            source: Qt.resolvedUrl("Settings.qml")
            onLoaded: { item.engine = Qt.binding(function() { return root.engine }); item.host = root }
          }

          // ─── Not connected ─────────────────────────────────────
          Text {
            visible: root.mode === "dashboard" && root.sparks.length === 0
            width: parent.width
            topPadding: Style.space(16)
            bottomPadding: Style.space(16)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: root.engine && root.engine.status === "notoken"
                  ? "This sparkDash requires a token.\nPut it in " + root.engine.tokenPath + " (mode 600)."
                  : root.engine && root.engine.status === "auth"
                    ? "sparkDash rejected the token in " + root.engine.tokenPath + "."
                    : "Waiting for the first snapshot from " + (root.engine ? root.engine.serverUrl : "") + "…"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          // ─── Serving ───────────────────────────────────────────
          Repeater {
            model: root.mode === "dashboard" && root.has("serving") ? root.sparks : []

            Card {
              id: serving
              required property var modelData
              readonly property var llm: {
                root.rev
                var list = (modelData.metrics && modelData.metrics.llm) || []
                for (var i = 0; i < list.length; i++) if (list[i].available) return list[i]
                return null
              }
              readonly property string state: root.llmState(modelData)
              visible: modelData.online && llm !== null && modelData.role !== "worker"
              width: column.width

              Column {
                width: parent.width
                spacing: Style.space(10)

                Item {
                  width: parent.width
                  implicitHeight: Math.max(modelName.implicitHeight, chips.implicitHeight)
                  Text {
                    id: modelName
                    anchors.left: parent.left
                    anchors.right: chips.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: serving.llm ? String(serving.llm.modelId || "model").replace(/^.*\//, "") : ""
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.heading
                    font.bold: true
                  }
                  Row {
                    id: chips
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)
                    Chip { strong: true; text: root.ev("cluster.tp", serving.modelData.id).text }
                    Chip { visible: !!(serving.llm && serving.llm.backend); text: serving.llm ? String(serving.llm.backend) : "" }
                    Chip { visible: !!(serving.llm && serving.llm.contextLength); text: serving.llm ? "ctx " + M.fmtTokens(serving.llm.contextLength) : "" }
                    Chip { text: serving.state; strong: serving.state !== "idle" }
                  }
                }

                Row {
                  width: parent.width
                  spacing: Style.space(10)
                  StatTile {
                    width: (parent.width - parent.spacing) / 2
                    label: "DECODE"
                    value: serving.llm ? M.fmtTps(M.num(serving.llm.generationTps)) : "—"
                    unit: "tok/s"
                    hot: serving.state === "decoding"
                    values: root.series("llm.decode", "auto")
                  }
                  StatTile {
                    width: (parent.width - parent.spacing) / 2
                    label: "PREFILL"
                    value: serving.llm ? M.fmtTps(M.num(serving.llm.prefillTps)) : "—"
                    unit: "tok/s"
                    hot: serving.state === "prefilling"
                    values: root.series("llm.prefill", "auto")
                  }
                }

                Flow {
                  width: parent.width
                  spacing: Style.space(14)
                  KeyValue { label: "slots"; value: root.ev("llm.slots", serving.modelData.id).text }
                  KeyValue { label: "queue"; value: root.ev("llm.queue", serving.modelData.id).text }
                  KeyValue { label: "kv"; value: root.ev("llm.kv", serving.modelData.id).text; level: root.ev("llm.kv", serving.modelData.id).level }
                  KeyValue { visible: value !== "—"; label: "ttft p95"; value: root.ev("llm.ttft", serving.modelData.id).text }
                  KeyValue { visible: !!(serving.llm && serving.llm.mtpAcceptanceRate); label: "mtp"; value: serving.llm && serving.llm.mtpAcceptanceRate ? Math.round(serving.llm.mtpAcceptanceRate * 100) + "%" : "" }
                  KeyValue { label: "out"; value: serving.llm ? M.fmtTokens(M.num(serving.llm.totalOutputTokens)) : "—" }
                  KeyValue { label: "in"; value: serving.llm ? M.fmtTokens(M.num(serving.llm.totalPromptTokens)) : "—" }
                  KeyValue { label: "port"; value: serving.llm ? String(serving.llm.port) : "" }
                }
              }
            }
          }

          // ─── Fleet ─────────────────────────────────────────────
          Card {
            id: fleetCard
            visible: root.mode === "dashboard" && root.has("fleet") && !!(root.engine && root.engine.fleet)
            width: column.width
            readonly property var f: root.engine ? root.engine.fleet : null

            Row {
              width: parent.width
              spacing: Style.space(12)

              Column {
                width: Math.round(parent.width * 0.34)
                spacing: Style.space(2)
                Text { text: "FLEET POWER"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                Row {
                  spacing: Style.space(4)
                  Text {
                    text: fleetCard.f ? Math.round(fleetCard.f.currentWatts30s) : "—"
                    color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.display; font.bold: true
                  }
                  Text { anchors.baseline: parent.children[0].baseline; text: "W est."; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                }
              }
              Column {
                width: parent.width - Math.round(parent.width * 0.34) - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)
                Sparkline {
                  width: parent.width
                  height: Style.space(28)
                  values: root.series("fleet.watts", "auto")
                  capacity: root.engine ? root.engine.historyPoints : 90
                  stroke: root.accent
                }
                Flow {
                  width: parent.width
                  spacing: Style.space(12)
                  readonly property var f: fleetCard.f
                  KeyValue { label: "24 h"; value: parent.f ? parent.f.energy24hKwh.toFixed(2) + " kWh" : "—" }
                  KeyValue { label: "31 d"; value: parent.f ? parent.f.energy31dKwh.toFixed(1) + " kWh" : "—" }
                  KeyValue { label: "per token"; value: root.ev("fleet.whtok", "auto").text }
                  KeyValue { label: "out 24 h"; value: parent.f ? M.fmtTokens(parent.f.outputTokens24h) : "—" }
                }
              }
            }
          }

          // ─── Nodes ─────────────────────────────────────────────
          Grid {
            visible: root.mode === "dashboard" && root.has("nodes")
            width: column.width
            columns: root.nodeColumns
            columnSpacing: Style.space(10)
            rowSpacing: Style.space(10)

            Repeater {
              model: root.sparks

              Card {
                id: node
                required property var modelData
                readonly property var s: modelData
                readonly property var g: (s.metrics && s.metrics.gpu) || {}
                readonly property var t: g.throttle || {}
                readonly property var um: (s.metrics && s.metrics.unifiedMemory) || {}
                readonly property var cpu: (s.metrics && s.metrics.cpu) || {}
                visible: s.online || root.showOffline
                width: (column.width - (root.nodeColumns - 1) * Style.space(10)) / root.nodeColumns

                Column {
                  width: parent.width
                  spacing: Style.space(8)

                  Item {
                    width: parent.width
                    implicitHeight: nodeTitle.implicitHeight
                    Row {
                      id: nodeTitle
                      anchors.left: parent.left
                      spacing: Style.space(6)
                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(7); height: width; radius: width / 2
                        color: node.s.online ? root.accent : root.urgentColor
                      }
                      Text {
                        text: node.s.name || node.s.id
                        color: root.fg
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                      }
                      Chip { anchors.verticalCenter: parent.verticalCenter; text: node.s.role || "unit" }
                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!node.s.workerLabel
                        text: node.s.workerLabel || ""
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }
                    Text {
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      text: node.s.online ? "up " + M.fmtUptime(node.s.uptime) : (node.s.offlineReason || "offline")
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Column {
                    visible: node.s.online
                    width: parent.width
                    spacing: Style.space(5)

                    Meter { label: "GPU"; value: M.num(node.g.usage) / 100; text: M.format(M.byId["gpu.util"], M.num(node.g.usage)) }
                    Meter {
                      label: "MEM"
                      value: M.num(node.um.percentage) / 100
                      level: node.um.oomRisk === "high" ? 1 : node.um.oomRisk === "critical" ? 2 : 0
                      text: node.um.used ? (node.um.used / 1024).toFixed(0) + "/" + (node.um.total / 1024).toFixed(0) + " GB" : "—"
                    }
                    Meter {
                      label: "PWR"
                      value: node.g.power ? M.num(node.g.power.draw) / Math.max(1, M.num(node.g.power.limit) || 120) : 0
                      text: node.g.power ? Math.round(node.g.power.draw) + "/" + Math.round(node.g.power.limit) + " W" : "—"
                    }
                    Meter {
                      label: "SM"
                      value: M.num(node.t.smClockPct) / 100
                      level: node.t.active ? 2 : 0
                      text: node.t.smClockMHz ? node.t.smClockMHz + " MHz" : "—"
                    }
                    Meter {
                      label: "TMP"
                      value: M.num(node.g.temperature) / 100
                      level: M.num(node.g.temperature) >= 85 ? 2 : M.num(node.g.temperature) >= 75 ? 1 : 0
                      text: node.g.temperature !== undefined ? Math.round(node.g.temperature) + "° gpu · " + Math.round(node.cpu.temperature || 0) + "° cpu" : "—"
                    }

                    Row {
                      width: parent.width
                      spacing: Style.space(10)
                      Column {
                        width: (parent.width - parent.spacing) / 2
                        Text { text: "util"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                        Sparkline {
                          width: parent.width; height: Style.space(22)
                          values: root.series("gpu.util", node.s.id)
                          capacity: root.engine ? root.engine.historyPoints : 90
                          maxValue: 100
                          stroke: root.accent
                        }
                      }
                      Column {
                        width: (parent.width - parent.spacing) / 2
                        Text { text: "power"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                        Sparkline {
                          width: parent.width; height: Style.space(22)
                          values: root.series("gpu.power", node.s.id)
                          capacity: root.engine ? root.engine.historyPoints : 90
                          floor: 20
                          stroke: root.fg
                        }
                      }
                    }

                    Text {
                      visible: !!node.t.active
                      width: parent.width
                      wrapMode: Text.WordWrap
                      text: "󰈸 " + (node.t.reason || "throttled") + (node.t.detail ? " · " + node.t.detail : "")
                      color: root.urgentColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }

                    Repeater {
                      model: root.has("health") ? (node.s.health || []) : []
                      Text {
                        required property var modelData
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: (modelData.severity === "warn" ? "󰀦 " : "󰅚 ") + (modelData.title || modelData.id || "") + (modelData.detail ? " · " + modelData.detail : "")
                        color: modelData.severity === "warn" ? root.accent : root.urgentColor
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }
                }
              }
            }
          }

          Text {
            visible: root.mode === "dashboard" && root.sparks.length > 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "esc close · s settings · r reconnect · o open sparkDash"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.35)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }

  // ─── Building blocks ────────────────────────────────────────────

  component Card: BorderSurface {
    default property alias body: inner.data
    implicitHeight: inner.childrenRect.height + Style.space(24)
    radius: Math.max(Style.cornerRadius, 8)
    color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.04)
    borderSpec: Border.flat(Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22), 1)

    Item {
      id: inner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(12)
      height: childrenRect.height
    }
  }

  component Chip: Rectangle {
    property string text: ""
    property bool strong: false
    implicitWidth: chipText.implicitWidth + Style.space(10)
    implicitHeight: chipText.implicitHeight + Style.space(4)
    radius: Math.max(2, Style.cornerRadius / 2)
    color: strong ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : root.faint
    Text {
      id: chipText
      anchors.centerIn: parent
      text: parent.text
      color: parent.strong ? root.accent : root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component KeyValue: Row {
    property string label: ""
    property string value: ""
    property int level: 0
    spacing: Style.space(4)
    Text { text: parent.label; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; anchors.baseline: kvValue.baseline }
    Text { id: kvValue; text: parent.value; color: root.levelColor(parent.level, root.fg); font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall }
  }

  component StatTile: Column {
    property string label: ""
    property string value: ""
    property string unit: ""
    property bool hot: false
    property var values: []
    spacing: Style.space(2)
    Text { text: parent.label; color: parent.hot ? root.accent : root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
    Row {
      spacing: Style.space(4)
      Text { id: statValue; text: parent.parent.value; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.display; font.bold: true }
      Text { anchors.baseline: statValue.baseline; text: parent.parent.unit; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
    }
    Sparkline {
      width: parent.width
      height: Style.space(26)
      values: parent.values
      capacity: root.engine ? root.engine.historyPoints : 90
      stroke: parent.hot ? root.accent : root.fg
    }
  }

  component Meter: Item {
    property string label: ""
    property real value: 0
    property string text: ""
    property int level: 0
    width: parent ? parent.width : 200
    implicitHeight: Math.max(meterLabel.implicitHeight, meterText.implicitHeight)

    Text {
      id: meterLabel
      width: Style.space(34)
      anchors.verticalCenter: parent.verticalCenter
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }
    Rectangle {
      id: track
      anchors.left: meterLabel.right
      anchors.right: meterText.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(4, Style.space(6))
      radius: height / 2
      color: root.faint
      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: Math.round(parent.width * root.clamp01(parent.parent.value))
        color: root.levelColor(parent.parent.level, root.accent)
        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
      }
    }
    Text {
      id: meterText
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(132)
      horizontalAlignment: Text.AlignRight
      text: parent.text
      color: root.levelColor(parent.level, root.fg)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
