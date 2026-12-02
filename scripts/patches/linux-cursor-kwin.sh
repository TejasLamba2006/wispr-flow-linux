#!/usr/bin/env bash
# linux-cursor-kwin.sh -- repair Electron's frozen cursor output on KDE Wayland.
# Applies to native Wayland and XWayland, but leaves real in-output points intact.
# Anchor after Sentry's preamble and before webpack captures Electron's screen.
set -uo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
patch_begin 'WISPR_LINUX_CURSOR_KWIN' "${1:-}" || exit 1

python3 -I - "$BUNDLE" "$MARKER" <<'PY' || exit 1
import re, sys
from pathlib import Path

path, marker = sys.argv[1:]
bundle = Path(path)
src = bundle.read_bytes().decode('utf-8', 'surrogateescape')
anchor = re.compile(
    r'\._sentryDebugIdIdentifier=(?P<q>[`"\'])sentry-dbid-[\w-]+(?P=q)'
    r'\)\}catch\([\w$]+\)\{\}\}\(\)(?P<join>,)(?=\(\(\)=>\{)'
)
ms = list(anchor.finditer(src))
if len(ms) != 1:
    sys.exit(f'ERROR: expected 1 Sentry-to-webpack anchor, found {len(ms)}.')

snippet = r'''
/*MARKER*/(() => {
  if ("linux" !== process.platform || !process.env.WAYLAND_DISPLAY ||
      !/KDE/i.test(process.env.XDG_CURRENT_DESKTOP || "")) return;

  const {app, screen} = require("electron");
  const exec = require("node:util").promisify(require("node:child_process").execFile);
  const run = async (file, args, timeout) => (await exec(file, args, {timeout})).stdout;
  const kwin = ["call", "org.kde.KWin", "/KWin", "org.kde.KWin"];
  let warned = false;
  const warn = () => {
    if (warned) return;
    warned = true;
    console.warn("[Wispr Linux] KWin cursor lookup unavailable; using Electron's cursor point.");
  };

  // ponytail: do not guess connector order from Electron's display order.
  // If KWin changes this diagnostic format, require kscreen-doctor instead.
  async function fallbackRects() {
    const info = JSON.parse(await run("busctl", ["--user", "--json=short", ...kwin,
      "supportInformation"], 2000)).data[0];
    const outputs = [...info.matchAll(/^Screen \d+:\n-+\nName: ([^\n]+)\nEnabled: ([01])\nGeometry: (-?\d+),(-?\d+),(\d+)x(\d+)$/gm)];
    const enabled = outputs.filter(m => m[2] === "1");
    const displays = screen.getAllDisplays();
    if (outputs.length !== Number(info.match(/^Number of Screens: (\d+)$/m)?.[1]) ||
        enabled.length !== displays.length) throw new Error("Display count mismatch");
    return enabled.map(([, name, , x, y, width, height]) => {
      const matches = displays.filter(({bounds: b}) => b.x === +x && b.y === +y &&
        b.width === +width && b.height === +height);
      if (matches.length !== 1) throw new Error("Display bounds mismatch");
      return [name, matches[0].bounds];
    });
  }

  async function loadRects() {
    let text;
    try {
      text = await run("kscreen-doctor", ["-j"], 2000);
    } catch (error) {
      if (error.code === "ENOENT") return new Map(await fallbackRects());
      throw error;
    }
    const rects = new Map();
    for (const {enabled, name, pos, size, scale} of JSON.parse(text).outputs) {
      if (enabled !== true) continue;
      const {x, y} = pos;
      const width = size.width / scale, height = size.height / scale;
      if (typeof name !== "string" || !name || rects.has(name) ||
          ![x, y, size.width, size.height, scale, width, height].every(Number.isFinite) ||
          scale <= 0 || width <= 0 || height <= 0) throw new Error("Invalid KScreen output");
      rects.set(name, {x, y, width, height});
    }
    return rects;
  }

  app.whenReady().then(() => {
    let rects, active, original, refresh = true;

    // One outstanding child at a time. No helper calls from the screen API.
    async function poll() {
      try {
        const reply = await run("busctl", ["--user", ...kwin, "activeOutputName"], 500);
        active = /^s "([^"\\]+)"$/.exec(reply.trim())?.[1];
        if (!active) warn();
        if (active && !original) {
          original = screen.getCursorScreenPoint.bind(screen);
          screen.getCursorScreenPoint = () => {
            const point = original();
            const rect = rects?.get(active);
            if (!rect) return point;
            const {x, y, width, height} = rect;
            if (point.x >= x && point.x < x + width && point.y >= y && point.y < y + height) return point;
            return {x: Math.floor(x + width / 2), y: Math.floor(y + height / 2)};
          };
          for (const event of ["display-added", "display-removed", "display-metrics-changed"]) {
            screen.on(event, () => { rects = undefined; refresh = true; });
          }
        }
        if (active && refresh) {
          refresh = false;
          const next = await loadRects();
          if (!refresh) rects = next;
        }
        if (active && rects && !rects.has(active)) warn();
      } catch (error) {
        active = undefined;
        warn();
        // A missing/non-executable busctl cannot be retried usefully.
        if (error.path === "busctl" && ["ENOENT", "EACCES"].includes(error.code)) return;
      }
      setTimeout(poll, 250).unref();
    }
    void poll();
  }).catch(warn);
})();/*END_KWIN_CURSOR*/
'''.replace('MARKER', marker)

m = ms[0]
src = src[:m.start('join')] + ';' + snippet + src[m.end('join'):]
bundle.write_bytes(src.encode('utf-8', 'surrogateescape'))
PY

patch_verify_marker
patch_finish "KWin cursor output fallback installed in $BUNDLE"
