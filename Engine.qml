import QtQuick
import Quickshell
import Quickshell.Io
import "Metrics.js" as M

// One live feed from a sparkDash server (sparkDash v2.95+).
//
// Preferred transport is sparkDash's /ws snapshot stream (a full fleet
// snapshot every pollIntervalMs, including active alerts and stale-collector
// domains). It needs qt6-websockets, which Omarchy does not install by default,
// so WsTransport.qml is loaded through a Loader: when the module is missing
// that load fails and the engine polls the REST API instead. Setting
// `transport` to "poll" forces polling.
//
// sparkDash on loopback needs no token. A remote sparkDash with
// SPARKDASH_TOKEN set needs it: it is read from a file (mode 600), sent as a
// bearer header over HTTP and as ?token= on the WebSocket upgrade (browsers'
// sockets cannot send headers, so sparkDash accepts both), and never logged.
Item {
  id: root
  visible: false

  property var settings: ({})
  // Extra series the panel wants recorded on top of the bar's own items.
  property var extraSeries: []

  readonly property string serverUrl: String(opt("serverUrl")).replace(/\/+$/, "")
  readonly property string tokenPath: expandHome(String(opt("tokenFile")))
  readonly property int historyPoints: Math.max(10, Math.min(600, Number(opt("historyPoints")) || 90))
  readonly property int pollMs: Math.max(1000, Math.min(30000, Number(opt("pollMs")) || 2000))
  readonly property bool wsAvailable: wsLoader.status === Loader.Ready
  readonly property bool usingWs: String(opt("transport")) !== "poll" && wsAvailable
  readonly property string transportName: usingWs ? "websocket" : "polling"

  property string token: ""
  property bool tokenFileReady: false
  property var sparks: []
  property var fleet: null
  property var alerts: []
  property var staleCollectors: ({})
  property var updateStatus: null
  property var series: ({})
  property int revision: 0
  property double lastSnapshotAt: 0
  property double nowMs: Date.now()
  property int refreshInterval: 1000
  property string lastError: ""
  property bool authRejected: false
  property int failures: 0
  property bool pollInFlight: false
  property bool restarting: false

  // "connecting" | "live" | "stale" | "notoken" | "auth" | "offline"
  readonly property string status: {
    if (authRejected) return token === "" ? "notoken" : "auth"
    if (lastSnapshotAt > 0 && nowMs - lastSnapshotAt < Math.max(5000, refreshInterval * 5)) return "live"
    if (lastSnapshotAt > 0) return "stale"
    if (failures > 1) return "offline"
    return "connecting"
  }
  readonly property bool live: status === "live"

  function opt(name) {
    var v = settings ? settings[name] : undefined
    return v === undefined || v === null || v === "" ? M.defaults[name] : v
  }

  function expandHome(path) {
    var home = Quickshell.env("HOME") || ""
    return path.indexOf("~/") === 0 ? home + path.slice(1) : path
  }

  function wsUrl() {
    var base = serverUrl.replace(/^http/, "ws") + "/ws"
    return token !== "" ? base + "?token=" + encodeURIComponent(token) : base
  }

  function transport() { return wsLoader.item }

  // Start (or restart) whichever transport applies.
  function reconnect() {
    if (!tokenFileReady) return
    authRejected = false
    failures = 0
    retry.interval = 1000
    var t = transport()
    if (t) {
      restarting = true
      t.active = false
      restarting = false
    }
    if (usingWs) Qt.callLater(function() { var tt = root.transport(); if (tt) tt.active = true })
    else {
      pollOnce()
      pollAlerts()
    }
    pollFleet()
    pollUpdateStatus()
  }

  function seriesFor(metricId, sel) {
    var list = series[M.seriesKey(metricId, sel)]
    return list ? list : []
  }

  function staleDomainsFor(sparkId) {
    var d = staleCollectors && sparkId ? staleCollectors[sparkId] : null
    return Array.isArray(d) ? d : []
  }

  function trackedPairs() {
    var pairs = []
    var seen = {}
    function add(metric, sel) {
      var k = M.seriesKey(metric, sel)
      if (seen[k]) return
      seen[k] = true
      pairs.push({ metric: metric, spark: sel })
    }
    var items = opt("items") || []
    for (var i = 0; i < items.length; i++) if (items[i]) add(items[i].metric, items[i].spark || "auto")
    for (var j = 0; j < extraSeries.length; j++) add(extraSeries[j].metric, extraSeries[j].spark)
    return pairs
  }

  function ingestSparks(list) {
    sparks = list
    lastSnapshotAt = Date.now()
    nowMs = lastSnapshotAt
    failures = 0
    lastError = ""
    retry.interval = 1000

    var next = {}
    var pairs = trackedPairs()
    for (var i = 0; i < pairs.length; i++) {
      var k = M.seriesKey(pairs[i].metric, pairs[i].spark)
      var r = M.evaluate(pairs[i].metric, sparks, pairs[i].spark, fleet, alerts)
      var prev = series[k] || []
      var kept = prev.slice(Math.max(0, prev.length - historyPoints + 1))
      kept.push(r.series === null || r.series === undefined ? NaN : Number(r.series))
      next[k] = kept
    }
    series = next
    revision++
  }

  function ingestMessage(text) {
    var payload
    try { payload = JSON.parse(text) } catch (e) { return }
    if (!payload || payload.type !== "snapshot" || !Array.isArray(payload.sparks)) return
    alerts = payload.alerts && Array.isArray(payload.alerts.active) ? payload.alerts.active : []
    staleCollectors = (payload.staleCollectors && typeof payload.staleCollectors === "object") ? payload.staleCollectors : ({})
    if (payload.refreshInterval) refreshInterval = payload.refreshInterval
    ingestSparks(payload.sparks)
  }

  // ─── HTTP ───────────────────────────────────────────────────────────

  function request(path, done) {
    var xhr = new XMLHttpRequest()
    xhr.onreadystatechange = function() {
      if (xhr.readyState === XMLHttpRequest.DONE) done(xhr.status, xhr.responseText)
    }
    xhr.open("GET", serverUrl + path)
    if (token !== "") xhr.setRequestHeader("Authorization", "Bearer " + token)
    xhr.send()
  }

  function noteHttpFailure(code) {
    if (code === 401 || code === 403) {
      authRejected = true
      lastError = token === "" ? "sparkDash requires a token in " + tokenPath : "sparkDash rejected the token in " + tokenPath
    } else {
      failures++
      lastError = code === 0 ? "Cannot reach " + serverUrl : "sparkDash answered HTTP " + code
    }
  }

  // Polling transport: the unit list, then each unit's snapshot.
  function pollOnce() {
    if (usingWs || pollInFlight || authRejected || !tokenFileReady) return
    pollInFlight = true
    request("/api/sparks", function(code, body) {
      if (code !== 200) { root.pollInFlight = false; root.noteHttpFailure(code); return }
      var list = []
      try { list = JSON.parse(body).sparks || [] } catch (e) {}
      if (list.length === 0) { root.pollInFlight = false; root.ingestSparks([]); return }
      var out = new Array(list.length)
      var left = list.length
      list.forEach(function(unit, i) {
        root.request("/api/sparks/" + encodeURIComponent(unit.id) + "/metrics", function(c, b) {
          var snap = null
          if (c === 200) { try { snap = JSON.parse(b) } catch (e) {} }
          out[i] = snap || Object.assign({}, unit, { online: false, metrics: null })
          if (--left === 0) {
            root.pollInFlight = false
            root.refreshInterval = root.pollMs
            root.staleCollectors = ({})
            root.ingestSparks(out)
          }
        })
      })
    })
  }

  function pollFleet() {
    if (authRejected || !tokenFileReady) return
    request("/api/fleet-energy", function(code, body) {
      if (code === 200) { try { root.fleet = JSON.parse(body) } catch (e) {} }
      else if (code === 401 || code === 403) root.noteHttpFailure(code)
    })
  }

  // Polling-mode fallback for active alerts (WS delivers them in every snapshot).
  function pollAlerts() {
    if (usingWs || authRejected || !tokenFileReady) return
    request("/api/alerts", function(code, body) {
      if (code === 200) {
        try {
          var data = JSON.parse(body)
          root.alerts = data && Array.isArray(data.active) ? data.active : []
        } catch (e) {}
      }
    })
  }

  // Read-only upstream version check introduced in sparkDash v2.95.0.
  function pollUpdateStatus() {
    if (authRejected || !tokenFileReady) return
    request("/api/update-status", function(code, body) {
      if (code === 200) { try { root.updateStatus = JSON.parse(body) } catch (e) {} }
    })
  }

  // A refused WebSocket upgrade only surfaces as a socket error. The auth
  // status route answers before token auth and says whether this token passes.
  function probeAuth() {
    request("/api/auth/status", function(code, body) {
      if (code === 401 || code === 403) { root.noteHttpFailure(code); return }
      if (code !== 200) return
      try {
        var st = JSON.parse(body)
        if (st && st.tokenRequired && st.authenticated === false) root.noteHttpFailure(401)
      } catch (e) {}
    })
  }

  onServerUrlChanged: reconnect()
  onTokenChanged: reconnect()
  onUsingWsChanged: reconnect()

  // The token file is optional. Missing just means "connect without one".
  FileView {
    path: root.tokenPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.token = String(text()).trim()
      root.tokenFileReady = true
      root.reconnect()
    }
    onLoadFailed: {
      root.token = ""
      root.tokenFileReady = true
      root.reconnect()
    }
  }

  Loader {
    id: wsLoader
    source: Qt.resolvedUrl("WsTransport.qml")
    onLoaded: {
      item.url = Qt.binding(function() { return root.wsUrl() })
      root.reconnect()
    }
  }

  Connections {
    target: wsLoader.item
    enabled: root.usingWs
    function onMessage(text) { root.ingestMessage(text) }
    function onOpened() { root.lastError = "" }
    function onEnded(error) {
      if (root.restarting) return
      var t = root.transport()
      if (t) t.active = false
      root.failures++
      root.lastError = error ? "Cannot reach " + root.serverUrl : "Connection closed"
      if (error) root.probeAuth()
      if (!root.authRejected) retry.restart()
    }
  }

  Timer {
    id: retry
    interval: 1000
    repeat: false
    onTriggered: {
      interval = Math.min(30000, interval * 2)
      var t = root.transport()
      if (!root.authRejected && root.usingWs && t) t.active = true
    }
  }

  Timer {
    interval: root.pollMs
    repeat: true
    running: !root.usingWs && root.tokenFileReady && !root.authRejected
    onTriggered: root.pollOnce()
  }

  // Liveness clock. A socket that stays open but stops delivering frames is
  // recycled after 20 s.
  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: {
      root.nowMs = Date.now()
      var t = root.transport()
      if (root.usingWs && t && t.isOpen && root.lastSnapshotAt > 0 && root.nowMs - root.lastSnapshotAt > 20000) {
        root.lastSnapshotAt = 0
        t.active = false
        retry.restart()
      }
    }
  }

  Timer {
    interval: 15000
    repeat: true
    running: root.tokenFileReady && !root.authRejected
    onTriggered: {
      root.pollFleet()
      if (!root.usingWs) root.pollAlerts()
    }
  }

  Timer {
    interval: 1800000
    repeat: true
    running: root.tokenFileReady && !root.authRejected
    onTriggered: root.pollUpdateStatus()
  }
}
