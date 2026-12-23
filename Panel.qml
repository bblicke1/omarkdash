import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as M

// omarkDash panel (sparkDash v2.95+): active alerts, serving models (multi-port),
// fleet power, and one card per unit (Spark, discrete GPU host, Mac, or NAS).
// The same popup flips to Settings (middle-click, or "s").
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

  readonly property color fg: (bar && bar.foreground) ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.55)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.14)
  readonly property color accent: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color urgentColor: (bar && bar.urgent) ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: (bar && bar.fontFamily) ? bar.fontFamily : Style.font.family

  readonly property int panelWidth: Math.max(360, Math.min(1000, Number(setting("panelWidth", M.defaults.panelWidth))))
  readonly property var sections: {
    var s = setting("panelSections", null)
    return Array.isArray(s) ? s : M.defaults.panelSections
  }
  readonly property bool showOffline: setting("showOfflineNodes", M.defaults.showOfflineNodes) !== false
  readonly property int nodeColumns: panelWidth >= 640 ? 2 : 1

  readonly property var sparks: engine ? engine.sparks : []
  readonly property var alerts: engine ? engine.alerts : []
  readonly property int rev: engine ? engine.revision : 0
  readonly property var servingEntries: { root.rev; return M.servingEntries(root.sparks) }
  readonly property var movedHints: {
    root.rev
    var out = []
    for (var i = 0; i < sparks.length; i++)
      if (sparks[i] && sparks[i].online && sparks[i].llmMovedTo) out.push({ spark: sparks[i], hint: sparks[i].llmMovedTo })
    return out
  }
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
      out.push({ metric: "llm.decode", spark: ids[i] })
      out.push({ metric: "llm.prefill", spark: ids[i] })
    }
    return out
  }

  function has(section) { return sections.indexOf(section) >= 0 }
  function ev(metric, sel) { return M.evaluate(metric, root.sparks, sel, engine ? engine.fleet : null, root.alerts) }
  function series(metric, sel) { rev; return engine ? engine.seriesFor(metric, sel) : [] }
  function levelColor(level, base) { return level >= 2 ? urgentColor : level === 1 ? warningColor : base }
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
    var ver = engine.updateStatus && engine.updateStatus.currentVersion ? " · v" + engine.updateStatus.currentVersion : ""
    switch (engine.status) {
    case "live": {
      var up = 0
      for (var i = 0; i < sparks.length; i++) if (sparks[i].online) up++
      return "live · " + engine.transportName + " · " + (engine.refreshInterval / 1000) + " s · " + up + "/" + sparks.length + " nodes" + ver
    }
    case "stale": return "stale · last frame " + Math.round((engine.nowMs - engine.lastSnapshotAt) / 1000) + " s ago"
    case "connecting": return "connecting to " + engine.serverUrl
    case "notoken": return "no token · " + engine.tokenPath
    case "auth": return "token rejected · check " + engine.tokenPath
    default: return engine.lastError || "offline"
    }
  }

  function llmEntryState(llm) {
    if (!llm) return "idle"
    var sl = M.llmSlots(llm)
    if (sl.prefilling) return "prefilling"
    if (sl.decoding) return "decoding"
    if ((sl.running || 0) > 0) return "busy"
    if (llm.measurementValid !== false) {
      if ((M.num(llm.prefillTps) || 0) > 0) return "prefilling"
      if ((M.num(llm.generationTps) || 0) > 0) return "decoding"
    }
    return "idle"
  }

  function llmSlotsText(llm) {
    var sl = M.llmSlots(llm)
    if (sl.running === null && sl.total === null && sl.waiting === null) return "—"
    var r = sl.running === null ? 0 : Math.round(sl.running)
    if (sl.total !== null) return r + "/" + Math.round(sl.total)
    var w = sl.waiting === null ? 0 : Math.round(sl.waiting)
    return w > 0 ? r + "+" + w : String(r)
  }

  function llmQueueText(llm) {
    var sl = M.llmSlots(llm)
    if (sl.running === null && sl.waiting === null) return "—"
    return (sl.running === null ? 0 : Math.round(sl.running)) + "+" + (sl.waiting === null ? 0 : Math.round(sl.waiting))
  }

  function nasSummaryText(nas) {
    if (!nas) return ""
    var bits = []
    var drives = Array.isArray(nas.drives) ? nas.drives : []
    if (drives.length) {
      var hot = null, bad = 0
      for (var i = 0; i < drives.length; i++) {
        var t = M.num(drives[i].temperatureC)
        if (t !== null && (hot === null || t > hot)) hot = t
        if (drives[i].health === "warning" || drives[i].health === "failing") bad++
      }
      bits.push(drives.length + " drives" + (hot !== null ? " (max " + Math.round(hot) + "°)" : "") + (bad > 0 ? " · " + bad + " warn" : ""))
    }
    var arrays = Array.isArray(nas.arrays) ? nas.arrays : []
    var degraded = 0
    for (var j = 0; j < arrays.length; j++) if (arrays[j] && arrays[j].degraded) degraded++
    if (arrays.length) bits.push(degraded > 0 ? degraded + " RAID degraded" : arrays.length + " RAID ok")
    if (nas.ups) {
      var u = nas.ups
      bits.push("UPS " + (u.onBattery ? "ON BATTERY" : (u.status || "OL")) + (u.chargePct !== null && u.chargePct !== undefined ? " " + Math.round(u.chargePct) + "%" : ""))
    }
    return bits.join(" · ")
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
                textFormat: Text.PlainText
                text: "󱐋"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)
                Row {
                  spacing: Style.space(6)
                  Text {
                    textFormat: Text.PlainText
                    text: root.mode === "settings" ? "omarkDash · Settings" : "omarkDash"
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }
                  Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!(root.engine && root.engine.updateStatus && root.engine.updateStatus.updateAvailable === true && root.engine.updateStatus.latestVersion)
                    strong: true
                    text: root.engine && root.engine.updateStatus && root.engine.updateStatus.latestVersion ? "v" + root.engine.updateStatus.latestVersion + " available" : ""
                  }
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
                    textFormat: Text.PlainText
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
            textFormat: Text.PlainText
            text: root.engine && root.engine.status === "notoken"
                  ? "sparkDash requires a token.\nPut it in " + root.engine.tokenPath + " (mode 600)."
                  : root.engine && root.engine.status === "auth"
                    ? "sparkDash rejected the token in " + root.engine.tokenPath + "."
                    : "Waiting for the first snapshot from " + (root.engine ? root.engine.serverUrl : "") + "…"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          // ─── Active Alerts (v2.95+ WS payload.alerts.active) ───
          Card {
            id: alertsCard
            visible: root.mode === "dashboard" && root.has("alerts") && root.alerts.length > 0
            width: column.width
            readonly property bool hasCritical: {
              for (var i = 0; i < root.alerts.length; i++) if (root.alerts[i] && root.alerts[i].severity === "critical") return true
              return false
            }
            borderSpec: Border.flat(Qt.rgba(hasCritical ? root.urgentColor.r : root.warningColor.r,
                                            hasCritical ? root.urgentColor.g : root.warningColor.g,
                                            hasCritical ? root.urgentColor.b : root.warningColor.b, 0.45), 1)

            Column {
              width: parent.width
              spacing: Style.space(5)

              Text {
                textFormat: Text.PlainText
                text: "ACTIVE ALERTS (" + root.alerts.length + ")"
                color: alertsCard.hasCritical ? root.urgentColor : root.warningColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Repeater {
                model: root.alerts

                Text {
                  required property var modelData
                  width: parent.width
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: (modelData.severity === "critical" ? "󰅚 " : "󰀦 ")
                        + String(modelData.unitName || modelData.unitId || "")
                        + " · "
                        + String(modelData.label || modelData.summary || modelData.ruleName || "")
                  color: modelData.severity === "critical" ? root.urgentColor : root.warningColor
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }

          // ─── Moved-engine hints (spark.llmMovedTo) ─────────────
          Repeater {
            model: root.mode === "dashboard" && root.has("serving") ? root.movedHints : []

            Card {
              required property var modelData
              width: column.width
              borderSpec: Border.flat(Qt.rgba(root.warningColor.r, root.warningColor.g, root.warningColor.b, 0.35), 1)

              Text {
                width: parent.width
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: "󰀦 " + String(modelData.spark.name || modelData.spark.id) + ": " + String(modelData.hint.message || ("LLM answered on " + (modelData.hint.workerName || modelData.hint.workerId)))
                color: root.warningColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          // ─── Serving (multi-port aware) ────────────────────────
          Repeater {
            model: root.mode === "dashboard" && root.has("serving") ? root.servingEntries : []

            Card {
              id: serving
              required property var modelData
              readonly property var spark: modelData.spark
              readonly property var llm: modelData.llm
              readonly property string state: root.llmEntryState(llm)
              readonly property var ttftInfo: M.llmTtft(llm)
              readonly property var kvPct: M.llmKvPct(llm)
              readonly property var cacheHitPct: M.llmCacheHitPct(llm)
              readonly property var sessions: M.conversationsForPort(spark, llm ? llm.port : null)
              readonly property string idleSince: {
                root.engine ? root.engine.nowMs : 0
                return state === "idle" && llm && llm.lastActiveAt ? M.fmtSince(llm.lastActiveAt, root.engine ? root.engine.nowMs : Date.now()) : ""
              }
              readonly property var reqOk24h: M.num(llm ? llm.requestsOk24h : null)
              readonly property var reqFail24h: M.num(llm ? llm.requestsFailed24h : null)
              readonly property bool hasReq24h: reqOk24h !== null || reqFail24h !== null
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
                    textFormat: Text.PlainText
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
                    Chip { strong: true; text: root.ev("cluster.tp", serving.spark.id).text }
                    Chip {
                      visible: !!(serving.llm && serving.llm.backend)
                      text: serving.llm ? (String(serving.llm.backend) + (serving.llm.engineVersion ? " " + String(serving.llm.engineVersion) : "")) : ""
                    }
                    Chip { visible: !!(serving.llm && serving.llm.contextLength); text: serving.llm ? "ctx " + M.fmtTokens(serving.llm.contextLength) : "" }
                    Chip {
                      text: serving.idleSince ? ("idle · " + serving.idleSince) : serving.state
                      strong: serving.state !== "idle"
                    }
                  }
                }

                Row {
                  width: parent.width
                  spacing: Style.space(10)
                  StatTile {
                    width: (parent.width - parent.spacing) / 2
                    label: "DECODE"
                    value: M.fmtTps(M.measuredRate(serving.llm, "generationTps"))
                    unit: "tok/s"
                    hot: serving.state === "decoding"
                    values: root.series("llm.decode", serving.spark.id)
                  }
                  StatTile {
                    width: (parent.width - parent.spacing) / 2
                    label: "PREFILL"
                    value: M.fmtTps(M.measuredRate(serving.llm, "prefillTps"))
                    unit: "tok/s"
                    hot: serving.state === "prefilling"
                    values: root.series("llm.prefill", serving.spark.id)
                  }
                }

                Flow {
                  width: parent.width
                  spacing: Style.space(14)
                  KeyValue { label: "slots"; value: root.llmSlotsText(serving.llm) }
                  KeyValue { label: "queue"; value: root.llmQueueText(serving.llm); level: (M.llmSlots(serving.llm).waiting || 0) > 0 ? 1 : 0 }
                  KeyValue {
                    visible: serving.kvPct !== null
                    label: "kv"
                    value: serving.kvPct !== null ? Math.round(serving.kvPct) + "%" : "—"
                    level: serving.kvPct !== null ? (serving.kvPct >= 95 ? 2 : serving.kvPct >= 85 ? 1 : 0) : 0
                  }
                  KeyValue {
                    visible: serving.cacheHitPct !== null
                    label: "cache"
                    value: serving.cacheHitPct !== null ? Math.round(serving.cacheHitPct) + "%" : ""
                  }
                  KeyValue {
                    visible: M.num(serving.llm ? serving.llm.perStreamTps : null) !== null
                    label: "stream"
                    value: M.fmtTps(M.num(serving.llm ? serving.llm.perStreamTps : null)) + " t/s"
                  }
                  KeyValue {
                    visible: serving.ttftInfo.value !== null
                    label: serving.ttftInfo.isP95 ? "ttft p95" : "ttft"
                    value: serving.ttftInfo.value !== null ? M.format(M.byId["llm.ttft"], serving.ttftInfo.value) : "—"
                    level: serving.ttftInfo.value !== null ? (serving.ttftInfo.value >= 8 ? 2 : serving.ttftInfo.value >= 3 ? 1 : 0) : 0
                  }
                  KeyValue {
                    visible: M.num(serving.llm ? serving.llm.itlP95Seconds : null) !== null
                    label: "itl p95"
                    value: M.num(serving.llm ? serving.llm.itlP95Seconds : null) !== null ? Math.round(Number(serving.llm.itlP95Seconds) * 1000) + "ms" : ""
                  }
                  KeyValue {
                    visible: M.num(serving.llm ? serving.llm.mtpAcceptanceRate : null) !== null
                    label: "mtp"
                    value: {
                      var v = M.num(serving.llm ? serving.llm.mtpAcceptanceRate : null)
                      return v === null ? "" : Math.round(v <= 1 ? v * 100 : v) + "%"
                    }
                  }
                  KeyValue {
                    visible: M.num(serving.llm ? serving.llm.requestsPerSec : null) !== null
                    label: "req/s"
                    value: M.format(M.byId["llm.reqRate"], M.num(serving.llm ? serving.llm.requestsPerSec : null))
                  }
                  KeyValue {
                    visible: serving.hasReq24h
                    label: "24h"
                    value: {
                      var o = serving.reqOk24h === null ? 0 : Math.round(serving.reqOk24h)
                      var f = serving.reqFail24h === null ? 0 : Math.round(serving.reqFail24h)
                      return f > 0 ? M.fmtTokens(o) + " ok · " + f + " fail" : M.fmtTokens(o) + " ok"
                    }
                    level: M.llmReq24hFailureRate(serving.reqOk24h, serving.reqFail24h) > 0.05 ? 1 : 0
                  }
                  KeyValue { label: "out"; value: serving.llm ? M.fmtTokens(M.num(serving.llm.totalOutputTokens)) : "—" }
                  KeyValue { label: "in"; value: serving.llm ? M.fmtTokens(M.num(serving.llm.totalPromptTokens)) : "—" }
                  KeyValue { label: "port"; value: serving.llm && serving.llm.port ? String(serving.llm.port) : "" }
                }

                // Active coding-agent / harness sessions routed to this port (v2.95+ occupancy)
                Flow {
                  visible: serving.sessions.length > 0
                  width: parent.width
                  spacing: Style.space(6)
                  Text {
                    textFormat: Text.PlainText
                    text: "sessions"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                  Repeater {
                    model: serving.sessions
                    Chip {
                      required property var modelData
                      text: String(modelData.source || "agent") + " · " + M.truncate(modelData.handle || modelData.id || "", 20)
                    }
                  }
                }
              }
            }
          }

          // ─── Fleet ─────────────────────────────────────────────
          Card {
            id: fleetCard
            visible: root.mode === "dashboard" && root.has("fleet") && !!(root.engine && root.engine.fleet)
            width: column.width
            readonly property var fp: M.fleetPowerData(root.engine ? root.engine.fleet : null)
            readonly property var ftemp: { root.rev; return root.ev("fleet.temp", "all") }

            Row {
              width: parent.width
              spacing: Style.space(12)

              Column {
                width: Math.round(parent.width * 0.34)
                spacing: Style.space(2)
                Text { textFormat: Text.PlainText; text: "FLEET POWER"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                Row {
                  spacing: Style.space(4)
                  Text {
                    textFormat: Text.PlainText
                    text: fleetCard.fp && fleetCard.fp.watts !== null ? Math.round(fleetCard.fp.watts) : "—"
                    color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.display; font.bold: true
                  }
                  Text {
                    anchors.baseline: parent.children[0].baseline
                    textFormat: Text.PlainText
                    text: fleetCard.fp && fleetCard.fp.source === "wall" ? "W wall" : fleetCard.fp && fleetCard.fp.source === "wall+est" ? "W wall*" : "W est."
                    color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption
                  }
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
                  readonly property var fp: fleetCard.fp
                  KeyValue { label: "24 h"; value: parent.fp && parent.fp.energy24hKwh !== null ? parent.fp.energy24hKwh.toFixed(2) + " kWh" : "—" }
                  KeyValue { label: "31 d"; value: parent.fp && parent.fp.energy31dKwh !== null ? parent.fp.energy31dKwh.toFixed(1) + " kWh" : "—" }
                  KeyValue { label: "per token"; value: root.ev("fleet.whtok", "auto").text }
                  KeyValue { label: "out 24 h"; value: parent.fp && parent.fp.outputTokens24h !== null ? M.fmtTokens(parent.fp.outputTokens24h) : "—" }
                  KeyValue {
                    visible: fleetCard.ftemp.value !== null
                    label: "avg temp"
                    value: fleetCard.ftemp.text
                    level: fleetCard.ftemp.level
                  }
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
                readonly property bool isNas: M.isNas(s)
                readonly property bool isMac: M.isMac(s)
                readonly property bool isDiscrete: M.isDiscreteHost(s)
                readonly property var g: (s.metrics && s.metrics.gpu) || {}
                readonly property var t: g.throttle || {}
                readonly property var vram: g.vram || {}
                readonly property var um: (s.metrics && s.metrics.unifiedMemory) || {}
                readonly property var ram: (s.metrics && s.metrics.ram) || {}
                readonly property var mem: um.total ? um : ram
                readonly property var cpu: (s.metrics && s.metrics.cpu) || {}
                readonly property var nas: (s.metrics && s.metrics.nas) || null
                readonly property var staleDomains: root.engine ? root.engine.staleDomainsFor(s.id) : []
                readonly property string workerSub: String(s.workerLabel || s.workerDerivedLabel || "").replace(/^.*\//, "")
                readonly property var diskPct: M.maxDiskPct(s)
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
                        color: !node.s.online ? root.urgentColor : node.staleDomains.length > 0 ? root.warningColor : root.accent
                      }
                      Text {
                        textFormat: Text.PlainText
                        text: node.s.name || node.s.id
                        color: root.fg
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                      }
                      Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        text: node.isNas ? "NAS" : node.isMac ? "Mac" : (M.resolveRole(node.s) || "unit")
                      }
                      Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: node.staleDomains.length > 0
                        text: "stale"
                        warn: true
                      }
                    }
                    Text {
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: node.s.online ? "up " + M.fmtUptime(node.s.uptime) : (node.s.offlineReason || "offline")
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Text {
                    visible: node.s.online && node.workerSub !== ""
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: "↳ " + node.workerSub
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  // GPU / Spark / Mac node body
                  Column {
                    visible: node.s.online && !node.isNas
                    width: parent.width
                    spacing: Style.space(5)

                    Meter {
                      label: "GPU"
                      value: (M.num(node.g.usage) || 0) / 100
                      text: M.format(M.byId["gpu.util"], M.num(node.g.usage))
                    }
                    Meter {
                      visible: node.isDiscrete && M.num(node.vram.total) !== null && Number(node.vram.total) > 0
                      label: "VRAM"
                      value: (M.num(node.vram.percentage) || 0) / 100
                      level: (M.num(node.vram.percentage) || 0) >= 97 ? 2 : (M.num(node.vram.percentage) || 0) >= 92 ? 1 : 0
                      text: node.vram.used !== undefined && node.vram.total ? (node.vram.used / 1024).toFixed(1).replace(/\.0$/, "") + "/" + (node.vram.total / 1024).toFixed(0) + " GB" : "—"
                    }
                    Meter {
                      label: node.isDiscrete ? "RAM" : "MEM"
                      value: (M.num(node.mem.percentage) || 0) / 100
                      level: node.um.oomRisk === "critical" || node.ram.memoryPressure === "critical" ? 2
                             : (node.um.oomRisk === "high" || node.ram.memoryPressure === "warning" ? 1 : 0)
                      text: node.mem.used !== undefined && node.mem.total ? (node.mem.used / 1024).toFixed(0) + "/" + (node.mem.total / 1024).toFixed(0) + " GB" : "—"
                    }
                    Meter {
                      visible: !!(node.g.power && (M.num(node.g.power.draw) !== null))
                      label: "PWR"
                      value: node.g.power ? (M.num(node.g.power.draw) || 0) / Math.max(1, M.num(node.g.power.limit) || 120) : 0
                      text: node.g.power && M.num(node.g.power.draw) !== null
                            ? Math.round(node.g.power.draw) + (M.num(node.g.power.limit) ? "/" + Math.round(node.g.power.limit) : "") + " W"
                            : "—"
                    }
                    Meter {
                      visible: M.num(node.t.smClockMHz) !== null
                      label: "SM"
                      value: (M.num(node.t.smClockPct) || 0) / 100
                      level: (node.t.thermal || node.t.hwSlowdown) ? 2 : (node.t.active ? 1 : 0)
                      text: node.t.smClockMHz ? node.t.smClockMHz + " MHz" : "—"
                    }
                    Meter {
                      visible: M.num(node.g.temperature) !== null || M.num(node.cpu.temperature) !== null
                      label: "TMP"
                      value: (M.num(node.g.temperature) !== null ? Number(node.g.temperature) : (M.num(node.cpu.temperature) || 0)) / 100
                      level: (M.num(node.g.temperature) || 0) >= 85 ? 2 : (M.num(node.g.temperature) || 0) >= 75 ? 1 : 0
                      text: {
                        var gt = M.num(node.g.temperature), ct = M.num(node.cpu.temperature)
                        var parts = []
                        if (gt !== null) parts.push(Math.round(gt) + "° gpu")
                        if (ct !== null) parts.push(Math.round(ct) + "° cpu")
                        return parts.length ? parts.join(" · ") : "—"
                      }
                    }

                    Row {
                      width: parent.width
                      spacing: Style.space(10)
                      Column {
                        width: (parent.width - parent.spacing) / 2
                        Text { textFormat: Text.PlainText; text: "util"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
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
                        Text { textFormat: Text.PlainText; text: "power"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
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
                      textFormat: Text.PlainText
                      text: "󰈸 " + String(node.t.reason || "throttled") + (node.t.detail ? " · " + String(node.t.detail) : "")
                      color: (node.t.thermal || node.t.hwSlowdown) ? root.urgentColor : root.warningColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  // NAS node body (kind === "nas", no GPU domain)
                  Column {
                    visible: node.s.online && node.isNas
                    width: parent.width
                    spacing: Style.space(5)

                    Meter {
                      label: "CPU"
                      value: (M.num(node.cpu.usage) || 0) / 100
                      text: M.format(M.byId["cpu.util"], M.num(node.cpu.usage))
                    }
                    Meter {
                      label: "RAM"
                      value: (M.num(node.ram.percentage) || 0) / 100
                      level: (M.num(node.ram.percentage) || 0) >= 95 ? 2 : (M.num(node.ram.percentage) || 0) >= 85 ? 1 : 0
                      text: node.ram.used !== undefined && node.ram.total ? (node.ram.used / 1024).toFixed(0) + "/" + (node.ram.total / 1024).toFixed(0) + " GB" : "—"
                    }
                    Meter {
                      visible: node.diskPct !== null
                      label: "DSK"
                      value: (node.diskPct || 0) / 100
                      level: (node.diskPct || 0) >= 90 ? 2 : (node.diskPct || 0) >= 85 ? 1 : 0
                      text: node.diskPct !== null ? Math.round(node.diskPct) + "%" : "—"
                    }
                    Text {
                      visible: !!node.nas
                      width: parent.width
                      wrapMode: Text.WordWrap
                      textFormat: Text.PlainText
                      text: root.nasSummaryText(node.nas)
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  // Stale collector notice
                  Text {
                    visible: node.s.online && node.staleDomains.length > 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: "󰀦 stale collectors: " + node.staleDomains.join(", ")
                    color: root.warningColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  // Health findings
                  Repeater {
                    model: node.s.online && root.has("health") ? (node.s.health || []) : []
                    Text {
                      required property var modelData
                      width: parent.width
                      wrapMode: Text.WordWrap
                      textFormat: Text.PlainText
                      text: (modelData.severity === "warn" ? "󰀦 " : "󰅚 ") + String(modelData.title || modelData.id || "") + (modelData.detail ? " · " + String(modelData.detail) : "")
                      color: modelData.severity === "warn" ? root.warningColor : root.urgentColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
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
            textFormat: Text.PlainText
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
    property bool warn: false
    implicitWidth: chipText.implicitWidth + Style.space(10)
    implicitHeight: chipText.implicitHeight + Style.space(4)
    radius: Math.max(2, Style.cornerRadius / 2)
    color: warn ? Qt.rgba(root.warningColor.r, root.warningColor.g, root.warningColor.b, 0.18)
           : strong ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : root.faint
    Text {
      id: chipText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: parent.text
      color: parent.warn ? root.warningColor : parent.strong ? root.accent : root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component KeyValue: Row {
    property string label: ""
    property string value: ""
    property int level: 0
    spacing: Style.space(4)
    Text { textFormat: Text.PlainText; text: parent.label; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; anchors.baseline: kvValue.baseline }
    Text { id: kvValue; textFormat: Text.PlainText; text: parent.value; color: root.levelColor(parent.level, root.fg); font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall }
  }

  component StatTile: Column {
    property string label: ""
    property string value: ""
    property string unit: ""
    property bool hot: false
    property var values: []
    spacing: Style.space(2)
    Text { textFormat: Text.PlainText; text: parent.label; color: parent.hot ? root.accent : root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
    Row {
      spacing: Style.space(4)
      Text { id: statValue; textFormat: Text.PlainText; text: parent.parent.value; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.display; font.bold: true }
      Text { anchors.baseline: statValue.baseline; textFormat: Text.PlainText; text: parent.parent.unit; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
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
      width: Style.space(38)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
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
        Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
      }
    }
    Text {
      id: meterText
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(132)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: parent.text
      color: root.levelColor(parent.level, root.fg)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
