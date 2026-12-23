.pragma library

// Metric catalog and pure helpers for the omarkDash widget (sparkDash v2.95+).
//
// A bar item is { metric, spark, style, color }:
//   metric  one of the ids in `catalog`
//   spark   "auto" (the serving head), "all" (fleet aggregate) or a spark id
//   style   "value" | "label" | "icon" | "gauge" | "graph" | "dot"
//   color   "theme" | "threshold" | "accent"
//
// Every reader takes one sparkDash snapshot entry (`/ws` → sparks[i]) and
// returns a number, a string, or null when the unit does not report it.

var defaults = {
  serverUrl: "http://127.0.0.1:5555",
  tokenFile: "~/.config/omarkdash/token",
  transport: "auto",
  pollMs: 2000,
  dashboardUrl: "",
  items: [
    { metric: "cluster.tp", spark: "auto", style: "icon", color: "theme" },
    { metric: "llm.tps", spark: "auto", style: "graph", color: "accent" },
    { metric: "gpu.util", spark: "all", style: "gauge", color: "threshold" },
    { metric: "gpu.power", spark: "all", style: "icon", color: "theme" },
    { metric: "gpu.temp", spark: "all", style: "icon", color: "threshold" }
  ],
  displayMode: "all",
  cycleSeconds: 5,
  modelCycleSeconds: 4,
  separator: "space",
  idleDim: true,
  maxModelChars: 22,
  historyPoints: 90,
  rightClick: "web",
  panelWidth: 480,
  panelSections: ["alerts", "serving", "fleet", "nodes", "health"],
  showOfflineNodes: true
}

var presets = {
  minimal: [
    { metric: "llm.tps", spark: "auto", style: "icon", color: "accent" },
    { metric: "gpu.temp", spark: "all", style: "value", color: "threshold" }
  ],
  llm: [
    { metric: "llm.model", spark: "auto", style: "icon", color: "theme" },
    { metric: "cluster.tp", spark: "auto", style: "value", color: "theme" },
    { metric: "llm.decode", spark: "auto", style: "graph", color: "accent" },
    { metric: "llm.prefill", spark: "auto", style: "label", color: "theme" },
    { metric: "llm.slots", spark: "auto", style: "label", color: "theme" },
    { metric: "llm.cacheHit", spark: "auto", style: "label", color: "theme" },
    { metric: "llm.kv", spark: "auto", style: "gauge", color: "threshold" }
  ],
  thermals: [
    { metric: "gpu.temp", spark: "all", style: "label", color: "threshold" },
    { metric: "cpu.temp", spark: "all", style: "label", color: "threshold" },
    { metric: "gpu.clock", spark: "all", style: "icon", color: "theme" },
    { metric: "gpu.power", spark: "all", style: "graph", color: "theme" },
    { metric: "gpu.throttle", spark: "all", style: "dot", color: "threshold" }
  ],
  everything: [
    { metric: "spark.name", spark: "auto", style: "icon", color: "theme" },
    { metric: "cluster.tp", spark: "auto", style: "value", color: "theme" },
    { metric: "llm.model", spark: "auto", style: "value", color: "theme" },
    { metric: "llm.dp", spark: "auto", style: "icon", color: "accent" },
    { metric: "gpu.util", spark: "all", style: "gauge", color: "threshold" },
    { metric: "mem.pct", spark: "all", style: "gauge", color: "threshold" },
    { metric: "gpu.power", spark: "all", style: "graph", color: "theme" },
    { metric: "gpu.clock", spark: "all", style: "icon", color: "theme" },
    { metric: "gpu.temp", spark: "all", style: "icon", color: "threshold" },
    { metric: "fleet.alerts", spark: "all", style: "icon", color: "threshold" }
  ]
}

var styles = [
  { value: "value", label: "Value only" },
  { value: "label", label: "Label + value" },
  { value: "icon", label: "Icon + value" },
  { value: "gauge", label: "Icon + meter" },
  { value: "graph", label: "Sparkline + value" },
  { value: "dot", label: "Status dot" }
]

var colorModes = [
  { value: "theme", label: "Theme" },
  { value: "threshold", label: "Warn / critical" },
  { value: "accent", label: "Accent" }
]

function num(v) {
  if (v === undefined || v === null || v === "") return null
  var n = Number(v)
  return isFinite(n) ? n : null
}

function m(s) { return s && s.metrics ? s.metrics : {} }
function gpu(s) { return m(s).gpu || {} }
function hasGpu(s) { return !!(s && s.kind !== "nas" && m(s).gpu) }
function isNas(s) { return !!(s && s.kind === "nas") }
function isMac(s) { return !!(s && s.kind === "mac") }
function isDiscreteHost(s) {
  var um = m(s).unifiedMemory
  return !!(um && um.memoryModel === "discrete")
}
function thr(s) { return gpu(s).throttle || {} }

function resolveRole(s) {
  if (!s) return "standalone"
  if (s.role === "head" || s.role === "worker" || s.role === "standalone") return s.role
  return s.workerNode ? "worker" : "standalone"
}

function llms(s) {
  var list = m(s).llm || []
  var out = []
  for (var i = 0; i < list.length; i++) if (list[i] && list[i].available) out.push(list[i])
  return out
}

// sparkDash v2.95+ sets measurementValid: false when the engine answered but
// its stats scrape failed, so rates are unknown rather than measured zero.
function measuredRate(l, key) {
  if (!l || l.measurementValid === false) return null
  return num(l[key])
}

function llmSum(s, key) {
  var list = llms(s)
  if (list.length === 0) return null
  var total = 0
  var seen = false
  for (var i = 0; i < list.length; i++) {
    var v = num(list[i][key])
    if (v !== null) { total += v; seen = true }
  }
  return seen ? total : null
}

function llmMeasuredSum(s, key) {
  var list = llms(s)
  if (list.length === 0) return null
  var total = 0
  var seen = false
  for (var i = 0; i < list.length; i++) {
    var v = measuredRate(list[i], key)
    if (v !== null) { total += v; seen = true }
  }
  return seen ? total : null
}

function llmFirst(s, key) {
  var list = llms(s)
  for (var i = 0; i < list.length; i++) {
    var v = list[i][key]
    if (v !== undefined && v !== null && v !== "") return v
  }
  return null
}

// Normalize v2.95+ `llm.slots` with fallback to legacy slotsActive/slotsTotal.
// Unknown slot capacity stays null rather than showing "0/0".
function llmSlots(l) {
  if (!l) return { running: null, total: null, waiting: null, prefilling: false, decoding: false }
  var sl = l.slots || null
  var running = sl && sl.running !== undefined && sl.running !== null ? num(sl.running) : num(l.slotsActive)
  if (running === null) running = num(l.requestsRunning)
  var total = null
  if (sl && sl.total !== undefined) total = num(sl.total)
  else {
    var lt = num(l.slotsTotal)
    total = lt !== null && lt > 0 ? lt : null
  }
  var waiting = sl && sl.waiting !== undefined && sl.waiting !== null ? num(sl.waiting) : num(l.requestsWaiting)
  var prefilling = !!(l.prefillActive || (sl && sl.prefilling))
  var decoding = !!(l.decodeActive || (sl && sl.decoding))
  return { running: running, total: total, waiting: waiting, prefilling: prefilling, decoding: decoding }
}

function llmSlotsSummary(s) {
  var list = llms(s)
  if (list.length === 0) return null
  var running = 0, seenRunning = false
  var total = 0, seenTotal = false
  var waiting = 0, seenWaiting = false
  for (var i = 0; i < list.length; i++) {
    var sl = llmSlots(list[i])
    if (sl.running !== null) { running += sl.running; seenRunning = true }
    if (sl.total !== null) { total += sl.total; seenTotal = true }
    if (sl.waiting !== null) { waiting += sl.waiting; seenWaiting = true }
  }
  if (!seenRunning && !seenTotal && !seenWaiting) return null
  return {
    running: seenRunning ? running : null,
    total: seenTotal ? total : null,
    waiting: seenWaiting ? waiting : null
  }
}

function llmEntryBusy(l) {
  if (!l) return false
  var sl = llmSlots(l)
  if (sl.prefilling || sl.decoding || (sl.running || 0) > 0) return true
  if (l.measurementValid === false) return false
  return (num(l.generationTps) || 0) > 0 || (num(l.prefillTps) || 0) > 0
}

function llmBusy(s) {
  var list = llms(s)
  for (var i = 0; i < list.length; i++) if (llmEntryBusy(list[i])) return true
  return false
}

function llmKvPct(l) {
  if (!l) return null
  var k = num(l.kvCacheUsage)
  if (k !== null) return k <= 1 ? k * 100 : k
  if (l.cache && l.cache.pool) {
    var cap = num(l.cache.pool.capacityPositions)
    var free = num(l.cache.pool.unclaimedPositions)
    if (cap !== null && cap > 0 && free !== null) return Math.max(0, Math.min(100, ((cap - free) / cap) * 100))
  }
  return null
}

function llmCacheHitPct(l) {
  if (!l) return null
  var r = num(l.prefixCacheHitRate)
  if (r !== null) return Math.max(0, Math.min(100, r <= 1 ? r * 100 : r))
  var hits = num(l.prefixCacheHitsTotal), queries = num(l.prefixCacheQueriesTotal)
  if (hits !== null && queries !== null && queries > 0) return Math.max(0, Math.min(100, (hits / queries) * 100))
  var cached = num(l.totalCachedTokens), prompt = num(l.totalPromptTokens)
  if (cached !== null && prompt !== null && prompt > 0) return Math.max(0, Math.min(100, (cached / prompt) * 100))
  return null
}

function llmTtft(l) {
  if (!l) return { value: null, isP95: false }
  var p95 = num(l.ttftP95Seconds)
  if (p95 !== null) return { value: p95, isP95: true }
  var mean = num(l.ttftSeconds)
  if (mean !== null) return { value: mean, isP95: false }
  return { value: null, isP95: false }
}

function llmReq24hFailureRate(ok, failed) {
  var a = num(ok) || 0, b = num(failed) || 0
  return a + b > 0 ? b / (a + b) : 0
}

function maxDiskPct(s) {
  var list = m(s).storage || []
  var peak = null
  for (var i = 0; i < list.length; i++) {
    var d = list[i]
    if (!d || d.disabled) continue
    var p = num(d.percentage)
    if (p !== null && (peak === null || p > peak)) peak = p
  }
  return peak
}

function fleetPowerData(fleet) {
  if (!fleet) return null
  var wall = fleet.wall
  if (wall && num(wall.currentWatts30s) !== null) {
    return {
      watts: num(wall.currentWatts30s),
      energy24hKwh: num(wall.energy24hKwh),
      energy31dKwh: num(wall.energy31dKwh),
      whPerOutputToken24h: num(wall.whPerOutputToken24h),
      outputTokens24h: num(fleet.outputTokens24h),
      source: wall.currentFilled ? "wall+est" : "wall"
    }
  }
  return {
    watts: num(fleet.currentWatts30s),
    energy24hKwh: num(fleet.energy24hKwh),
    energy31dKwh: num(fleet.energy31dKwh),
    whPerOutputToken24h: num(fleet.whPerOutputToken24h),
    outputTokens24h: num(fleet.outputTokens24h),
    source: "est"
  }
}

function activeAlerts(alerts) {
  if (Array.isArray(alerts)) return alerts
  if (alerts && Array.isArray(alerts.active)) return alerts.active
  return []
}

function conversationsForPort(s, port) {
  var map = s && s.conversations
  if (!map || port === undefined || port === null) return []
  var list = map[String(port)]
  if (!Array.isArray(list)) return []
  var out = []
  for (var i = 0; i < list.length; i++) if (list[i] && !list[i].stale) out.push(list[i])
  return out
}

// agg: how "all" combines units. sum / avg / max / min / first / join.
// kind: "num" values are numeric (graphable, gaugeable); "text" are labels.
// max: gauge full scale (number or function(spark)). warn / crit: thresholds.
var catalog = [
  { id: "gpu.util", group: "GPU", name: "GPU utilization", short: "GPU", glyph: "󰢮", unit: "%", kind: "num", agg: "avg", max: 100, warn: 101, crit: 101,
    read: function(s) {
      if (!hasGpu(s)) return null
      var avail = gpu(s).metricAvailability
      if (avail && avail.usage === false) return null
      return num(gpu(s).usage)
    } },
  { id: "gpu.temp", group: "GPU", name: "GPU temperature", short: "TMP", glyph: "󰔏", unit: "°", kind: "num", agg: "max", max: 100, warn: 75, crit: 85,
    read: function(s) {
      if (!hasGpu(s)) return null
      var avail = gpu(s).metricAvailability
      if (avail && avail.temperature === false) return null
      return num(gpu(s).temperature)
    } },
  { id: "gpu.power", group: "GPU", name: "GPU power draw", short: "PWR", glyph: "󱐋", unit: "W", kind: "num", agg: "sum", warn: 999, crit: 999,
    max: function(s) { return hasGpu(s) ? (num((gpu(s).power || {}).limit) || 120) : 120 },
    read: function(s) {
      if (!hasGpu(s)) return null
      var avail = gpu(s).metricAvailability
      if (avail && avail.powerDraw === false) return null
      return num((gpu(s).power || {}).draw)
    } },
  { id: "sys.power", group: "GPU", name: "System power draw", short: "SYS", glyph: "󰚥", unit: "W", kind: "num", agg: "sum", max: 240, warn: 999, crit: 999,
    read: function(s) { return hasGpu(s) ? num((gpu(s).power || {}).systemDraw) : null } },
  { id: "gpu.clock", group: "GPU", name: "SM clock", short: "SM", glyph: "󰓅", unit: "MHz", kind: "num", agg: "min", warn: 99999, crit: 99999,
    max: function(s) { return num(thr(s).smClockMaxMHz) || 3003 },
    read: function(s) { return hasGpu(s) ? num(thr(s).smClockMHz) : null } },
  { id: "gpu.clockPct", group: "GPU", name: "SM clock % of max", short: "SM", glyph: "󰓅", unit: "%", kind: "num", agg: "min", max: 100, warn: 999, crit: 999,
    read: function(s) { return hasGpu(s) ? num(thr(s).smClockPct) : null } },
  { id: "gpu.throttle", group: "GPU", name: "Throttle state", short: "THR", glyph: "󰈸", unit: "", kind: "text", agg: "join",
    read: function(s) { if (!hasGpu(s)) return null; var t = thr(s); return t.active ? String(t.reason || "throttled") : "ok" },
    level: function(s) {
      if (!hasGpu(s)) return 0
      var t = thr(s)
      if (t.thermal || t.hwSlowdown) return 2
      if (t.powerCap || t.active) return 1
      return 0
    } },
  { id: "vram.pct", group: "Memory", name: "GPU memory used", short: "VRAM", glyph: "󰍛", unit: "%", kind: "num", agg: "max", max: 100, warn: 92, crit: 97,
    read: function(s) { return hasGpu(s) ? num((gpu(s).vram || {}).percentage) : null } },
  { id: "mem.pct", group: "Memory", name: "Memory used (unified / RAM)", short: "MEM", glyph: "󰘚", unit: "%", kind: "num", agg: "max", max: 100, warn: 92, crit: 97,
    read: function(s) { return num((m(s).unifiedMemory || m(s).ram || {}).percentage) } },
  { id: "mem.free", group: "Memory", name: "Unified memory free", short: "FREE", glyph: "󰘚", unit: "GB", kind: "num", agg: "sum", warn: -1, crit: -1,
    read: function(s) { var a = num((m(s).unifiedMemory || {}).available); return a === null ? null : a / 1024 } },
  { id: "cpu.util", group: "CPU", name: "CPU utilization", short: "CPU", glyph: "󰻠", unit: "%", kind: "num", agg: "avg", max: 100, warn: 101, crit: 101,
    read: function(s) {
      var c = m(s).cpu
      if (!c || c.usageAvailable === false) return null
      return num(c.usage)
    } },
  { id: "cpu.temp", group: "CPU", name: "CPU temperature", short: "CPU", glyph: "󰔏", unit: "°", kind: "num", agg: "max", max: 100, warn: 80, crit: 90,
    read: function(s) { return num((m(s).cpu || {}).temperature) } },
  { id: "disk.pct", group: "Storage", name: "Highest disk usage", short: "DSK", glyph: "󰋊", unit: "%", kind: "num", agg: "max", max: 100, warn: 85, crit: 90,
    read: function(s) { return maxDiskPct(s) } },
  { id: "llm.tps", group: "LLM", name: "Tok/s (decode, prefill while prefilling)", short: "TOK", glyph: "󰚩", unit: "t/s", kind: "num", agg: "sum", max: 120, warn: -1, crit: -1, llm: true,
    read: function(s) {
      var list = llms(s)
      if (list.length === 0) return null
      var prefilling = false, decoding = false
      for (var i = 0; i < list.length; i++) {
        var sl = llmSlots(list[i])
        if (sl.prefilling) prefilling = true
        if (sl.decoding) decoding = true
      }
      return prefilling && !decoding ? llmMeasuredSum(s, "prefillTps") : llmMeasuredSum(s, "generationTps")
    } },
  { id: "llm.decode", group: "LLM", name: "Decode tok/s", short: "DEC", glyph: "󰚩", unit: "t/s", kind: "num", agg: "sum", max: 120, warn: -1, crit: -1, llm: true,
    read: function(s) { return llmMeasuredSum(s, "generationTps") } },
  { id: "llm.streamTps", group: "LLM", name: "Per-stream decode tok/s", short: "STR", glyph: "󰚩", unit: "t/s", kind: "num", agg: "avg", max: 120, warn: -1, crit: -1, llm: true,
    read: function(s) { return num(llmFirst(s, "perStreamTps")) } },
  { id: "llm.prefill", group: "LLM", name: "Prefill tok/s", short: "PRE", glyph: "󰁫", unit: "t/s", kind: "num", agg: "sum", max: 4000, warn: -1, crit: -1, llm: true,
    read: function(s) { return llmMeasuredSum(s, "prefillTps") } },
  { id: "llm.dp", group: "LLM", name: "Decode vs prefill", short: "D/P", glyph: "󰚩", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) {
      var d = llmMeasuredSum(s, "generationTps"), p = llmMeasuredSum(s, "prefillTps")
      if (d === null && p === null) return null
      return "D" + fmtTps(d) + " P" + fmtTps(p)
    },
    series: function(s) { return llmMeasuredSum(s, "generationTps") } },
  { id: "llm.model", group: "LLM", name: "Model served", short: "MDL", glyph: "󰧑", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) { var id = llmFirst(s, "modelId"); return id === null ? null : String(id).replace(/^.*\//, "") } },
  { id: "llm.backend", group: "LLM", name: "Inference backend", short: "ENG", glyph: "󰒋", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) { return llmFirst(s, "backend") } },
  { id: "llm.slots", group: "LLM", name: "Slots active / total", short: "SLOT", glyph: "󰆼", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) {
      var sl = llmSlotsSummary(s)
      if (!sl) return null
      var r = sl.running === null ? 0 : Math.round(sl.running)
      if (sl.total !== null) return r + "/" + Math.round(sl.total)
      var w = sl.waiting === null ? 0 : Math.round(sl.waiting)
      return w > 0 ? r + "+" + w : String(r)
    },
    level: function(s) {
      var sl = llmSlotsSummary(s)
      if (!sl) return 0
      if ((sl.waiting || 0) > 0) return 1
      if (sl.total !== null && sl.total > 0 && (sl.running || 0) >= sl.total) return 1
      return 0
    },
    series: function(s) { var sl = llmSlotsSummary(s); return sl ? sl.running : null } },
  { id: "llm.queue", group: "LLM", name: "Requests running / waiting", short: "REQ", glyph: "󰁪", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) {
      var sl = llmSlotsSummary(s)
      if (!sl || (sl.running === null && sl.waiting === null)) return null
      return (sl.running === null ? 0 : Math.round(sl.running)) + "+" + (sl.waiting === null ? 0 : Math.round(sl.waiting))
    },
    level: function(s) { var sl = llmSlotsSummary(s); return sl && (sl.waiting || 0) > 0 ? 1 : 0 },
    series: function(s) { var sl = llmSlotsSummary(s); return sl ? sl.running : null } },
  { id: "llm.reqRate", group: "LLM", name: "Finished requests / s", short: "RPS", glyph: "󰁪", unit: "r/s", kind: "num", agg: "sum", max: 20, warn: -1, crit: -1, llm: true,
    read: function(s) { return llmSum(s, "requestsPerSec") } },
  { id: "llm.req24h", group: "LLM", name: "24 h requests ok / failed", short: "24H", glyph: "󰁪", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) {
      var ok = llmSum(s, "requestsOk24h"), fail = llmSum(s, "requestsFailed24h")
      if (ok === null && fail === null) return null
      var o = ok === null ? 0 : Math.round(ok), f = fail === null ? 0 : Math.round(fail)
      return f > 0 ? fmtTokens(o) + " (" + f + "!)" : fmtTokens(o) + " ok"
    },
    level: function(s) {
      var ok = llmSum(s, "requestsOk24h"), fail = llmSum(s, "requestsFailed24h")
      if (ok === null && fail === null) return 0
      return llmReq24hFailureRate(ok, fail) > 0.05 ? 1 : 0
    },
    series: function(s) { return llmSum(s, "requestsOk24h") } },
  { id: "llm.kv", group: "LLM", name: "KV cache used", short: "KV", glyph: "󰆼", unit: "%", kind: "num", agg: "max", max: 100, warn: 85, crit: 95, llm: true,
    read: function(s) {
      var list = llms(s), peak = null
      for (var i = 0; i < list.length; i++) {
        var k = llmKvPct(list[i])
        if (k !== null && (peak === null || k > peak)) peak = k
      }
      return peak
    } },
  { id: "llm.cacheHit", group: "LLM", name: "Prefix cache hit rate", short: "HIT", glyph: "󰆼", unit: "%", kind: "num", agg: "avg", max: 100, warn: -1, crit: -1, llm: true,
    read: function(s) {
      var list = llms(s)
      for (var i = 0; i < list.length; i++) {
        var pct = llmCacheHitPct(list[i])
        if (pct !== null) return pct
      }
      return null
    } },
  { id: "llm.mtp", group: "LLM", name: "Speculative / MTP acceptance", short: "MTP", glyph: "󰓅", unit: "%", kind: "num", agg: "avg", max: 100, warn: -1, crit: -1, llm: true,
    read: function(s) {
      var v = num(llmFirst(s, "mtpAcceptanceRate"))
      return v === null ? null : (v <= 1 ? v * 100 : v)
    } },
  { id: "llm.ttft", group: "LLM", name: "TTFT (p95 or mean)", short: "TTFT", glyph: "󱎫", unit: "s", kind: "num", agg: "max", max: 10, warn: 3, crit: 8, llm: true,
    read: function(s) {
      var list = llms(s), peak = null
      for (var i = 0; i < list.length; i++) {
        var t = llmTtft(list[i]).value
        if (t !== null && (peak === null || t > peak)) peak = t
      }
      return peak
    } },
  { id: "llm.itl", group: "LLM", name: "Inter-token latency p95", short: "ITL", glyph: "󱎫", unit: "ms", kind: "num", agg: "max", max: 200, warn: 80, crit: 150, llm: true,
    read: function(s) {
      var v = num(llmFirst(s, "itlP95Seconds"))
      return v === null ? null : v * 1000
    } },
  { id: "llm.ctx", group: "LLM", name: "Context length", short: "CTX", glyph: "󰦨", unit: "", kind: "text", agg: "first", llm: true,
    read: function(s) { var c = num(llmFirst(s, "contextLength")); return c === null ? null : fmtTokens(c) } },
  { id: "cluster.tp", group: "Cluster", name: "Tensor parallel size (TP2/3/4)", short: "TP", glyph: "󰒍", unit: "", kind: "text", agg: "first",
    read: null },
  { id: "spark.name", group: "Cluster", name: "Which Spark", short: "NODE", glyph: "󱐋", unit: "", kind: "text", agg: "join",
    read: function(s) { return s ? String(s.name || s.id) : null } },
  { id: "spark.online", group: "Cluster", name: "Nodes online", short: "UP", glyph: "󰒍", unit: "", kind: "text", agg: "first",
    read: null },
  { id: "net.rx", group: "Network", name: "Network down", short: "RX", glyph: "󰇚", unit: "B/s", kind: "num", agg: "sum", warn: -1, crit: -1,
    read: function(s) { return primaryIf(s, "rxSpeed") } },
  { id: "net.tx", group: "Network", name: "Network up", short: "TX", glyph: "󰕒", unit: "B/s", kind: "num", agg: "sum", warn: -1, crit: -1,
    read: function(s) { return primaryIf(s, "txSpeed") } },
  { id: "fleet.watts", group: "Fleet", name: "Fleet power (wall or estimate)", short: "FLEET", glyph: "󰚥", unit: "W", kind: "num", agg: "first", max: 480, warn: -1, crit: -1,
    read: null },
  { id: "fleet.temp", group: "Fleet", name: "Fleet average GPU temp", short: "FTMP", glyph: "󰔏", unit: "°", kind: "num", agg: "first", max: 100, warn: 75, crit: 85,
    read: null },
  { id: "fleet.alerts", group: "Fleet", name: "Active fleet alerts", short: "ALRT", glyph: "󰀦", unit: "", kind: "num", agg: "first", max: 10, warn: 1, crit: 99,
    read: null },
  { id: "fleet.whtok", group: "Fleet", name: "Wh per output token (24 h)", short: "Wh/t", glyph: "󱩰", unit: "", kind: "text", agg: "first",
    read: null }
]

var byId = (function() {
  var map = {}
  for (var i = 0; i < catalog.length; i++) map[catalog[i].id] = catalog[i]
  return map
})()

function metricOptions() {
  var out = []
  for (var i = 0; i < catalog.length; i++)
    out.push({ value: catalog[i].id, label: catalog[i].group + " · " + catalog[i].name })
  return out
}

function primaryIf(s, key) {
  var net = m(s).network || {}
  var list = net.interfaces || []
  for (var i = 0; i < list.length; i++)
    if (list[i] && list[i].name === net.primaryInterface) return num(list[i][key])
  return list.length ? num(list[0][key]) : null
}

// ─── Spark selection ────────────────────────────────────────────────

function isHead(s) { var r = resolveRole(s); return !!s && (r === "head" || r === "standalone") }

// Matches src/shared/sparkHead.ts: configured workerHeadId, else the fleet's
// single unambiguous "head" unit.
function headFor(sparks, unit) {
  if (!unit || !Array.isArray(sparks)) return null
  if (unit.workerHeadId) {
    for (var i = 0; i < sparks.length; i++) if (sparks[i] && sparks[i].id === unit.workerHeadId) return sparks[i]
    return null
  }
  var heads = []
  for (var j = 0; j < sparks.length; j++) {
    if (sparks[j] && sparks[j].id !== unit.id && resolveRole(sparks[j]) === "head") heads.push(sparks[j])
  }
  return heads.length === 1 ? heads[0] : null
}

function workersOf(sparks, head) {
  var out = []
  if (!head || !Array.isArray(sparks)) return out
  for (var i = 0; i < sparks.length; i++) {
    var w = sparks[i]
    if (w && resolveRole(w) === "worker") {
      var h = headFor(sparks, w)
      if (h && h.id === head.id) out.push(w)
    }
  }
  return out
}

// The unit currently serving a model: an online head with a live LLM port,
// else the first online head, else anything online.
function servingHead(sparks) {
  sparks = sparks || []
  var i
  for (i = 0; i < sparks.length; i++) if (sparks[i].online && resolveRole(sparks[i]) === "head" && llms(sparks[i]).length) return sparks[i]
  for (i = 0; i < sparks.length; i++) if (sparks[i].online && isHead(sparks[i]) && llms(sparks[i]).length) return sparks[i]
  for (i = 0; i < sparks.length; i++) if (sparks[i].online && isHead(sparks[i])) return sparks[i]
  for (i = 0; i < sparks.length; i++) if (sparks[i].online) return sparks[i]
  return sparks.length ? sparks[0] : null
}

// Every model being served right now, the serving head's first.
// Workers front their head's engine, so they never appear on their own.
// Returns [{ spark, sparkName, port, backend, model, busy }].
function activeModels(sparks) {
  sparks = sparks || []
  var head = servingHead(sparks)
  var order = []
  if (head && head.online) order.push(head)
  for (var i = 0; i < sparks.length; i++) if (sparks[i] !== head && sparks[i].online && resolveRole(sparks[i]) !== "worker") order.push(sparks[i])
  var out = []
  for (var j = 0; j < order.length; j++) {
    var list = llms(order[j])
    for (var k = 0; k < list.length; k++) {
      var l = list[k]
      if (l.modelId === undefined || l.modelId === null || l.modelId === "") continue
      out.push({
        spark: order[j].id,
        sparkName: String(order[j].name || order[j].id),
        port: l.port,
        backend: l.backend || null,
        model: String(l.modelId).replace(/^.*\//, ""),
        busy: llmEntryBusy(l)
      })
    }
  }
  return out
}

// Every active LLM port entry for the dashboard Serving cards.
// Returns [{ spark, llm, key }].
function servingEntries(sparks) {
  sparks = sparks || []
  var head = servingHead(sparks)
  var order = []
  if (head && head.online && resolveRole(head) !== "worker") order.push(head)
  for (var i = 0; i < sparks.length; i++) {
    var s = sparks[i]
    if (s !== head && s.online && resolveRole(s) !== "worker") order.push(s)
  }
  var out = []
  for (var j = 0; j < order.length; j++) {
    var u = order[j]
    var list = llms(u)
    for (var k = 0; k < list.length; k++) {
      out.push({ spark: u, llm: list[k], key: u.id + ":" + String(list[k].port || k) })
    }
  }
  return out
}

function select(sparks, sel) {
  sparks = sparks || []
  // "cluster:<head id>": that unit plus its online workers.
  if (typeof sel === "string" && sel.indexOf("cluster:") === 0) {
    var cid = sel.slice(8)
    var group = []
    for (var c = 0; c < sparks.length; c++) {
      if (sparks[c].id !== cid) continue
      group.push(sparks[c])
      var ws = workersOf(sparks, sparks[c])
      for (var w = 0; w < ws.length; w++) if (ws[w].online) group.push(ws[w])
    }
    return group
  }
  if (sel === "all") {
    var on = []
    for (var i = 0; i < sparks.length; i++) if (sparks[i].online) on.push(sparks[i])
    return on
  }
  if (!sel || sel === "auto") {
    var h = servingHead(sparks)
    return h ? [h] : []
  }
  for (var j = 0; j < sparks.length; j++) if (sparks[j].id === sel) return [sparks[j]]
  return []
}

function sparkOptions(sparks) {
  var out = [{ value: "auto", label: "Auto (serving head)" }, { value: "all", label: "All nodes" }]
  for (var i = 0; i < (sparks || []).length; i++) {
    var s = sparks[i]
    var suffix = resolveRole(s) === "worker" ? " (worker)" : s.kind === "nas" ? " (NAS)" : s.kind === "mac" ? " (Mac)" : ""
    out.push({ value: s.id, label: String(s.name || s.id) + suffix })
  }
  return out
}

// ─── Evaluation ─────────────────────────────────────────────────────

function tpInfo(sparks, head) {
  if (!head) return null
  var ws = resolveRole(head) === "worker" ? [] : workersOf(sparks, head)
  var online = head.online ? 1 : 0
  for (var i = 0; i < ws.length; i++) if (ws[i].online) online++
  return { size: ws.length + 1, online: online }
}

function aggregate(values, agg) {
  var nums = []
  for (var i = 0; i < values.length; i++) if (values[i] !== null && values[i] !== undefined) nums.push(values[i])
  if (nums.length === 0) return null
  if (agg === "first") return nums[0]
  if (agg === "join") {
    var uniq = []
    for (var j = 0; j < nums.length; j++) if (uniq.indexOf(String(nums[j])) < 0) uniq.push(String(nums[j]))
    return uniq.join("+")
  }
  var acc = agg === "min" ? Infinity : (agg === "max" ? -Infinity : 0)
  for (var k = 0; k < nums.length; k++) {
    var v = Number(nums[k])
    if (agg === "min") acc = Math.min(acc, v)
    else if (agg === "max") acc = Math.max(acc, v)
    else acc += v
  }
  return agg === "avg" ? acc / nums.length : acc
}

// Returns { value, text, series, level, max, idle, def }.
//   value  raw (number or string, null when unavailable)
//   series numeric sample for the sparkline (null if none)
//   level  0 ok · 1 warn · 2 critical
//   max    gauge full scale
//   idle   true for LLM metrics while nothing is decoding or prefilling
function evaluate(metricId, sparks, sel, fleet, alerts) {
  var def = byId[metricId]
  var out = { value: null, text: "—", series: null, level: 0, max: 100, idle: false, def: def }
  if (!def) return out
  sparks = sparks || []
  var picked = select(sparks, sel)
  if (def.llm) {
    // Workers front their head's engine and report no LLM port of their own.
    var heads = []
    for (var h = 0; h < picked.length; h++) if (llms(picked[h]).length) heads.push(picked[h])
    if (heads.length === 0 && picked.length === 1 && resolveRole(picked[0]) === "worker") {
      var wh = headFor(sparks, picked[0])
      if (wh) heads.push(wh)
    }
    picked = heads
    var busy = false
    for (var b = 0; b < picked.length; b++) if (llmBusy(picked[b])) busy = true
    out.idle = !busy
  }

  if (metricId === "cluster.tp") {
    var head = picked.length ? picked[0] : servingHead(sparks)
    if (head && resolveRole(head) === "worker") head = headFor(sparks, head) || head
    var tp = tpInfo(sparks, head)
    if (tp) {
      out.value = "TP" + tp.size
      out.series = tp.online
      out.level = tp.online < tp.size ? 2 : 0
      out.text = out.value + (tp.online < tp.size ? " (" + tp.online + " up)" : "")
    }
    return out
  }
  if (metricId === "spark.online") {
    var up = 0
    for (var u = 0; u < sparks.length; u++) if (sparks[u].online) up++
    out.value = up + "/" + sparks.length
    out.text = out.value
    out.series = up
    out.level = up < sparks.length ? 2 : 0
    return out
  }
  if (metricId === "fleet.watts") {
    var fp = fleetPowerData(fleet)
    out.value = fp ? fp.watts : null
    out.series = out.value
    out.max = def.max
    out.text = format(def, out.value)
    return out
  }
  if (metricId === "fleet.temp") {
    var temps = []
    for (var t = 0; t < sparks.length; t++) {
      if (!sparks[t].online || !hasGpu(sparks[t])) continue
      var avail = gpu(sparks[t]).metricAvailability
      if (avail && avail.temperature === false) continue
      var gt = num(gpu(sparks[t]).temperature)
      if (gt !== null) temps.push(gt)
    }
    out.value = aggregate(temps, "avg")
    out.series = out.value
    out.max = def.max
    if (out.value !== null) {
      if (out.value >= def.crit) out.level = 2
      else if (out.value >= def.warn) out.level = 1
    }
    out.text = format(def, out.value)
    return out
  }
  if (metricId === "fleet.alerts") {
    var list = activeAlerts(alerts)
    out.value = list.length
    out.series = list.length
    out.max = def.max
    var hasCrit = false
    for (var a = 0; a < list.length; a++) if (list[a] && list[a].severity === "critical") hasCrit = true
    out.level = list.length === 0 ? 0 : (hasCrit ? 2 : 1)
    out.text = String(list.length)
    return out
  }
  if (metricId === "fleet.whtok") {
    var fpw = fleetPowerData(fleet)
    var wh = fpw ? fpw.whPerOutputToken24h : null
    out.value = wh === null ? null : (wh * 1000).toFixed(wh * 1000 >= 10 ? 0 : 1) + "mWh/t"
    out.text = out.value === null ? "—" : out.value
    return out
  }

  var vals = [], seriesVals = [], maxVals = [], lvl = 0
  for (var i = 0; i < picked.length; i++) {
    var s = picked[i]
    vals.push(def.read ? def.read(s) : null)
    if (def.series) seriesVals.push(def.series(s))
    if (def.max !== undefined) maxVals.push(typeof def.max === "function" ? def.max(s) : def.max)
    if (def.level) lvl = Math.max(lvl, def.level(s))
  }
  out.value = aggregate(vals, def.agg)
  if (def.kind === "num") {
    out.series = out.value
    var mx = aggregate(maxVals, def.agg === "sum" ? "sum" : "max")
    out.max = mx === null ? 100 : mx
    if (out.value !== null && def.crit !== undefined && def.crit >= 0) {
      if (out.value >= def.crit) lvl = 2
      else if (out.value >= def.warn) lvl = Math.max(lvl, 1)
    }
  } else {
    out.series = def.series ? aggregate(seriesVals, "sum") : null
  }
  out.level = lvl
  out.text = format(def, out.value)
  return out
}

// ─── Formatting ─────────────────────────────────────────────────────

function fmtTps(v) {
  if (v === null || v === undefined) return "—"
  if (v >= 1000) return (v / 1000).toFixed(v >= 10000 ? 0 : 1) + "k"
  if (v >= 100) return String(Math.round(v))
  return v.toFixed(1).replace(/\.0$/, "")
}

function fmtTokens(v) {
  if (v === null || v === undefined) return "—"
  if (v >= 1e9) return (v / 1e9).toFixed(1).replace(/\.0$/, "") + "B"
  if (v >= 1e6) return (v / 1e6).toFixed(v >= 1e7 ? 0 : 1).replace(/\.0$/, "") + "M"
  if (v >= 1e3) return Math.round(v / 1e3) + "k"
  return String(Math.round(v))
}

function fmtBytes(v) {
  if (v === null || v === undefined) return "—"
  var u = ["B", "K", "M", "G"]
  var i = 0
  while (v >= 1000 && i < u.length - 1) { v /= 1024; i++ }
  return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + u[i]
}

function fmtUptime(sec) {
  sec = num(sec)
  if (sec === null) return ""
  var d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), mi = Math.floor((sec % 3600) / 60)
  if (d > 0) return d + "d " + h + "h"
  if (h > 0) return h + "h " + mi + "m"
  return mi + "m"
}

function fmtSince(epochMs, nowMs) {
  var t = num(epochMs)
  if (t === null || t <= 0) return ""
  var now = num(nowMs) || Date.now()
  var sec = Math.max(0, Math.floor((now - t) / 1000))
  if (sec < 60) return sec + "s"
  if (sec < 3600) return Math.floor(sec / 60) + "m"
  if (sec < 86400) return Math.floor(sec / 3600) + "h"
  return Math.floor(sec / 86400) + "d"
}

function format(def, v) {
  if (v === null || v === undefined) return "—"
  if (def.kind === "text") return String(v)
  switch (def.unit) {
  case "%": return Math.round(v) + "%"
  case "°": return Math.round(v) + "°"
  case "W": return Math.round(v) + "W"
  case "MHz": return v >= 1000 ? (v / 1000).toFixed(2) + "G" : Math.round(v) + "M"
  case "GB": return v.toFixed(v >= 10 ? 0 : 1) + "G"
  case "t/s": return fmtTps(v)
  case "r/s": return v >= 10 ? String(Math.round(v)) : v.toFixed(1).replace(/\.0$/, "")
  case "s": return v.toFixed(v >= 10 ? 0 : 1) + "s"
  case "ms": return Math.round(v) + "ms"
  case "B/s": return fmtBytes(v)
  }
  return String(Math.round(v * 10) / 10)
}

function truncate(text, max) {
  text = String(text)
  max = Math.max(4, Number(max) || 22)
  return text.length > max ? text.slice(0, max - 1) + "…" : text
}

function seriesKey(metricId, sel) { return String(sel || "auto") + "|" + metricId }

function clone(v) { return JSON.parse(JSON.stringify(v === undefined ? null : v)) }
