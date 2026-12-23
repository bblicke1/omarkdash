import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as M

// Settings view inside the omarkDash panel. Every change is written straight
// to this widget's entry in ~/.config/omarchy/shell.json.
Column {
  id: root
  width: parent ? parent.width : implicitWidth
  spacing: Style.space(10)

  property var engine: null
  property var host: null

  readonly property color fg: host ? host.fg : Commons.Color.foreground
  readonly property color dim: host ? host.dim : Qt.darker(fg, 1.55)
  readonly property string fontFamily: host ? host.fontFamily : Style.font.family
  readonly property var settings: host ? host.settings : ({})

  function opt(name) {
    var v = settings ? settings[name] : undefined
    return v === undefined || v === null ? M.defaults[name] : v
  }
  readonly property var items: {
    var list = opt("items")
    return Array.isArray(list) && list.length ? list : M.defaults.items
  }
  readonly property bool hasModelCycle: {
    for (var i = 0; i < items.length; i++)
      if (items[i] && items[i].metric === "llm.model" && items[i].spark === "all") return true
    return false
  }
  readonly property var metricOptions: M.metricOptions()
  readonly property var sparkOptions: M.sparkOptions(engine ? engine.sparks : [])

  function persist(values) { if (host) host.persistSettings(values) }

  function setItem(index, key, value) {
    var list = M.clone(items)
    list[index][key] = value
    persist({ items: list })
  }
  function moveItem(index, delta) {
    var list = M.clone(items)
    var to = index + delta
    if (to < 0 || to >= list.length) return
    var it = list.splice(index, 1)[0]
    list.splice(to, 0, it)
    persist({ items: list })
  }
  function removeItem(index) {
    var list = M.clone(items)
    list.splice(index, 1)
    persist({ items: list.length ? list : M.clone(M.defaults.items) })
  }
  function addItem() {
    var list = M.clone(items)
    list.push({ metric: "gpu.util", spark: "auto", style: "icon", color: "theme" })
    persist({ items: list })
  }

  // ─── Bar items ────────────────────────────────────────────────────
  PanelSectionHeader { width: parent.width; text: "BAR ITEMS"; foreground: root.fg; fontFamily: root.fontFamily }

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Each item is one metric from one Spark (or all of them), drawn in one style. Order here is order on the bar."
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  Text { textFormat: Text.PlainText; text: "Presets"; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
  ButtonGroup {
    width: parent.width
    value: ""
    options: [
      { value: "default", label: "Default" },
      { value: "minimal", label: "Minimal" },
      { value: "llm", label: "LLM" },
      { value: "thermals", label: "Thermals" },
      { value: "everything", label: "All" }
    ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) {
      root.persist({ items: M.clone(next === "default" ? M.defaults.items : M.presets[next]) })
    }
  }

  Repeater {
    model: root.items

    BorderSurface {
      id: row
      required property var modelData
      required property int index
      width: root.width
      implicitHeight: rowCol.implicitHeight + Style.space(16)
      radius: Math.max(Style.cornerRadius, 6)
      color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.04)
      borderSpec: Border.flat(Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10), 1)

      Column {
        id: rowCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(8)
        spacing: Style.space(6)

        Item {
          width: parent.width
          implicitHeight: metricPick.implicitHeight
          Dropdown {
            id: metricPick
            anchors.left: parent.left
            anchors.right: rowActions.left
            anchors.rightMargin: Style.space(6)
            label: (row.index + 1) + "."
            value: String(row.modelData.metric)
            options: root.metricOptions
            foreground: root.fg
            fontFamily: root.fontFamily
            onChanged: function(next) { root.setItem(row.index, "metric", next) }
          }
          Row {
            id: rowActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)
            PanelActionButton { iconText: "󰁝"; tooltipText: "Earlier on the bar"; foreground: root.fg; fontFamily: root.fontFamily; onClicked: root.moveItem(row.index, -1) }
            PanelActionButton { iconText: "󰁅"; tooltipText: "Later on the bar"; foreground: root.fg; fontFamily: root.fontFamily; onClicked: root.moveItem(row.index, 1) }
            PanelActionButton { iconText: "󰆴"; tooltipText: "Remove"; foreground: root.fg; fontFamily: root.fontFamily; onClicked: root.removeItem(row.index) }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(6)
          readonly property real third: (width - 2 * spacing) / 3
          Dropdown {
            width: parent.third
            showLabel: false
            value: String(row.modelData.spark || "auto")
            options: root.sparkOptions
            foreground: root.fg
            fontFamily: root.fontFamily
            onChanged: function(next) { root.setItem(row.index, "spark", next) }
          }
          Dropdown {
            width: parent.third
            showLabel: false
            value: String(row.modelData.style || "icon")
            options: M.styles
            foreground: root.fg
            fontFamily: root.fontFamily
            onChanged: function(next) { root.setItem(row.index, "style", next) }
          }
          Dropdown {
            width: parent.third
            showLabel: false
            value: String(row.modelData.color || "theme")
            options: M.colorModes
            foreground: root.fg
            fontFamily: root.fontFamily
            onChanged: function(next) { root.setItem(row.index, "color", next) }
          }
        }
      }
    }
  }

  Button {
    text: "󰐕  Add item"
    foreground: root.fg
    fontFamily: root.fontFamily
    bordered: true
    onClicked: root.addItem()
  }

  PanelSeparator { foreground: root.fg }

  // ─── Display ──────────────────────────────────────────────────────
  PanelSectionHeader { width: parent.width; text: "DISPLAY"; foreground: root.fg; fontFamily: root.fontFamily }

  Dropdown {
    width: parent.width
    label: "Show"
    value: String(root.opt("displayMode"))
    options: [
      { value: "all", label: "All items side by side" },
      { value: "cycle", label: "One at a time (rotate · scroll)" }
    ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) { root.persist({ displayMode: next }) }
  }

  NumberField {
    visible: root.opt("displayMode") === "cycle"
    width: parent.width
    label: "Rotate items every (seconds)"
    value: Number(root.opt("cycleSeconds"))
    from: 1; to: 60; stepSize: 1
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ cycleSeconds: next }) }
  }

  NumberField {
    visible: root.hasModelCycle
    width: parent.width
    label: "Rotate active models every (seconds)"
    value: Number(root.opt("modelCycleSeconds"))
    from: 1; to: 60; stepSize: 1
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ modelCycleSeconds: next }) }
  }

  Dropdown {
    width: parent.width
    label: "Separator"
    value: String(root.opt("separator"))
    options: [ { value: "space", label: "Space" }, { value: "dot", label: "·" }, { value: "bar", label: "│" } ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) { root.persist({ separator: next }) }
  }

  Toggle {
    width: parent.width
    label: "Dim LLM items while idle"
    description: "Fades tok/s, model and slots when nothing is decoding or prefilling."
    checked: root.opt("idleDim") !== false
    foreground: root.fg
    fontFamily: root.fontFamily
    onClicked: root.persist({ idleDim: !checked })
  }

  NumberField {
    width: parent.width
    label: "Model name length"
    value: Number(root.opt("maxModelChars"))
    from: 6; to: 60; stepSize: 1
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ maxModelChars: next }) }
  }

  NumberField {
    width: parent.width
    label: "Sparkline history (samples)"
    value: Number(root.opt("historyPoints"))
    from: 10; to: 600; stepSize: 10
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ historyPoints: next }) }
  }

  Dropdown {
    width: parent.width
    label: "Right-click"
    value: String(root.opt("rightClick"))
    options: [
      { value: "web", label: "Open sparkDash web app" },
      { value: "reconnect", label: "Reconnect" },
      { value: "cycle", label: "Next item" },
      { value: "settings", label: "Settings" }
    ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) { root.persist({ rightClick: next }) }
  }

  PanelSeparator { foreground: root.fg }

  // ─── Panel ────────────────────────────────────────────────────────
  PanelSectionHeader { width: parent.width; text: "DASHBOARD"; foreground: root.fg; fontFamily: root.fontFamily }

  MultiSelect {
    width: parent.width
    label: "Sections"
    values: root.opt("panelSections")
    options: [
      { value: "alerts", label: "Active alerts" },
      { value: "serving", label: "Serving models" },
      { value: "fleet", label: "Fleet power" },
      { value: "nodes", label: "Node cards" },
      { value: "health", label: "Health findings" }
    ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) { root.persist({ panelSections: next }) }
  }

  NumberField {
    width: parent.width
    label: "Panel width (2 columns at 640+)"
    value: Number(root.opt("panelWidth"))
    from: 360; to: 1000; stepSize: 20
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ panelWidth: next }) }
  }

  Toggle {
    width: parent.width
    label: "Show offline nodes"
    checked: root.opt("showOfflineNodes") !== false
    foreground: root.fg
    fontFamily: root.fontFamily
    onClicked: root.persist({ showOfflineNodes: !checked })
  }

  PanelSeparator { foreground: root.fg }

  // ─── Connection ───────────────────────────────────────────────────
  PanelSectionHeader { width: parent.width; text: "CONNECTION"; foreground: root.fg; fontFamily: root.fontFamily }

  Repeater {
    model: [
      { key: "serverUrl", label: "sparkDash API" },
      { key: "tokenFile", label: "Token file" },
      { key: "dashboardUrl", label: "Web dashboard (right-click / o)" }
    ]
    Column {
      required property var modelData
      width: root.width
      spacing: Style.space(3)
      Text { textFormat: Text.PlainText; text: modelData.label; color: root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
      TextField {
        width: parent.width
        text: String(root.opt(modelData.key))
        foreground: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        onEditingFinished: {
          var v = String(text).trim()
          if (v !== String(root.opt(modelData.key))) {
            var patch = {}
            patch[modelData.key] = v
            root.persist(patch)
          }
        }
      }
    }
  }

  Dropdown {
    width: parent.width
    label: "Transport"
    value: String(root.opt("transport"))
    options: [
      { value: "auto", label: "WebSocket stream, polling fallback" },
      { value: "poll", label: "Polling only" }
    ]
    foreground: root.fg
    fontFamily: root.fontFamily
    onChanged: function(next) { root.persist({ transport: next }) }
  }

  NumberField {
    width: parent.width
    label: "Polling interval (ms)"
    value: Number(root.opt("pollMs"))
    from: 1000; to: 30000; stepSize: 500
    foreground: root.fg
    fontFamily: root.fontFamily
    onModified: function(next) { root.persist({ pollMs: next }) }
  }

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    visible: !!root.engine && !root.engine.wsAvailable
    text: "qt6-websockets is not installed, so omarkDash polls. Install it for a 1 s stream."
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: root.engine ? ("Status: " + root.engine.status + " · " + root.engine.transportName + (root.engine.lastError && !root.engine.live ? " · " + root.engine.lastError : "")) : ""
    color: root.engine && root.engine.live ? root.dim : (host ? host.urgentColor : Commons.Color.urgent)
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }
}
