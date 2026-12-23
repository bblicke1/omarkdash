# omarkDash

Live NVIDIA DGX Spark telemetry in the Omarchy bar, read from a
[sparkDash](https://github.com/MiaAI-Lab/sparkDash) server.

![omarkDash dashboard](preview.png)

omarkDash is an unofficial, independent Omarchy plugin. It is not affiliated with sparkDash
or its authors; it only reads the API that sparkDash already serves.

## What it shows

**In the bar**, any mix of items you choose. Each item is one metric from one Spark (or the
whole fleet), drawn in one style:

![bar widget](screenshots/bar-widget.png)

- **Metrics:** tok/s (decode, or prefill while prefilling), decode tok/s, per-stream decode
  tok/s, prefill tok/s, decode vs prefill, model served, inference backend, normalized slots,
  request queue, finished requests/s, 24 h requests ok/failed, KV cache, prefix cache hit rate,
  MTP acceptance, TTFT (p95 or mean), ITL p95, context length, tensor-parallel size (TP2/3/4),
  which Spark, nodes online, GPU utilization, GPU and system power, SM clock (MHz or % of max),
  throttle state, GPU temperature, GPU/VRAM and unified/system memory, CPU utilization and
  temperature, highest disk usage, network rx/tx, fleet power (wall meter or estimate), fleet
  average GPU temperature, active alerts, Wh per token.
- **Spark:** `Auto` (the serving head: a cluster head before any standalone unit), `All nodes`
  (power and tok/s summed, temperature max, utilization averaged), or one specific unit.
  *Model served* on `All nodes` rotates through every model being served, the head's first,
  every `modelCycleSeconds` (default 4); scroll the widget to step it, and hover lists them all.
  While it rotates, every other `Auto` / `All nodes` item except fleet-wide ones follows the
  unit (plus its workers) serving the model on show; items pinned to one unit stay put.
- **Style:** value, label + value, icon + value, icon + meter, sparkline + value, status dot.
- **Colour:** theme, warn/critical thresholds, or accent.
- **Presets:** Default, Minimal, LLM, Thermals, All.

TP size comes from sparkDash's unit roles: a head plus every worker pointing at it. It turns
red when a worker is offline.

**Left-click** opens a dashboard in your Omarchy theme: active fleet alerts, every active
serving port (multi-port aware) with TP, backend/version, context and idle-age chips, decode
and prefill tok/s with per-unit sparklines, normalized slots, queue, KV, prefix cache hit
rate, TTFT/ITL/MTP, request rates, active coding-agent sessions, fleet power (wall meter or
estimate) and average temperature, and a card per unit (DGX Spark, discrete GPU host with
separate VRAM/RAM meters, Apple Silicon Mac, or read-only NAS) with utilization/power history,
stale-collector flags, throttle state and health findings.

**Middle-click** opens settings in the same popup:

![settings](screenshots/settings.png)

| Input | Action |
|---|---|
| Left-click | Dashboard |
| Middle-click | Settings |
| Right-click | Configurable: open the sparkDash web app (default), reconnect, next item, or settings |
| Scroll | Previous / next item when showing one item at a time |
| Panel keys | `esc` close or back · `s` settings · `r` reconnect · `o` open sparkDash |

## Requirements

- Omarchy 4 (Quattro) with the Omarchy shell.
- A running [sparkDash](https://github.com/MiaAI-Lab/sparkDash) server (tested with 2.95)
  that this machine can reach.
- Optional: the `qt6-websockets` package. With it, omarkDash streams sparkDash's 1-second
  WebSocket feed. Without it, omarkDash polls the REST API every 2 seconds (adjustable).
  Settings → Connection shows which one is in use.

No other packages, services or background processes. omarkDash runs inside the Omarchy
shell and only makes HTTP/WebSocket requests to the sparkDash URL you configure.

## Install

```bash
omarchy plugin add https://github.com/bblicke1/omarkdash --enable
```

Then point it at your sparkDash. Either middle-click the widget and fill in
**Settings → Connection**, or:

```bash
omarchy bar set io.github.bblicke1.omarkdash serverUrl http://<spark-ip>:5555
```

### Token

A sparkDash bound to loopback needs no token. A sparkDash reachable over the network usually
has `SPARKDASH_TOKEN` set in its `.env`. Put that value in the token file:

```bash
mkdir -p ~/.config/omarkdash
install -m 600 /dev/null ~/.config/omarkdash/token
$EDITOR ~/.config/omarkdash/token
```

The file is watched, so saving it reconnects. The token is never written to `shell.json` or
the shell log. Over plain `http://`, the token travels unencrypted on your network, the same
as in sparkDash's own web UI; use an `https://` URL (for example Tailscale Serve) if that
matters to you.

## Update

```bash
omarchy plugin update io.github.bblicke1.omarkdash
```

## Remove

```bash
omarchy plugin remove io.github.bblicke1.omarkdash
rm -rf ~/.config/omarkdash
```

`omarchy plugin remove` disables the widget and deletes the plugin folder.

## Notes

- Settings are stored in the widget's own entry in `~/.config/omarchy/shell.json`. omarkDash
  writes nothing else.
- Code changes to a plugin that is already on the bar take effect after `omarchy restart shell`;
  setting changes apply immediately.
- Shell IPC: `omarchy-shell io.github.bblicke1.omarkdash open|close|toggle|openSettings|reconnect|web|status|debug`.

## License

MIT. See [LICENSE](LICENSE). sparkDash is a separate project with its own license.
