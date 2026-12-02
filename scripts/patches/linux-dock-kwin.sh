#!/usr/bin/env bash
# linux-dock-kwin.sh -- feed KDE Wayland bottom docks into the pill layout.
set -uo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
patch_begin 'WISPR_LINUX_DOCK_KWIN' "${1:-}" || exit 1

python3 -I - "$BUNDLE" "$MARKER" <<'PY' || exit 1
import re, sys
from pathlib import Path

path, marker = sys.argv[1:]
bundle = Path(path)
src = bundle.read_bytes().decode('utf-8', 'surrogateescape')
anchor = re.compile(
    r'\[(?P<q>[`"\'])DockInfoUpdate(?P=q),(?P<event>[\w$]+)=>\{'
    r'const (?P<update>[\w$]+)=(?P=event)\.DockInfoUpdate;'
    r'if\(!(?P=update)\)throw new Error\((?P<err>[`"\'])'
    r'DockInfoUpdate is undefined(?P=err)\);'
    r'const (?P<prev>[\w$]+)=(?P<state>[\w$]+\.[\w$]+)\.dockInfo;'
    r'return (?P=state)\.dockInfo=(?P=update)\.payload,'
    r'\(0,(?P<equal>[\w$]+\.isEqual)\)\((?P=prev)\.autoHideDock,'
    r'(?P=update)\.payload\.autoHideDock\)\|\|'
    r'\(0,(?P<layout>[\w$]+)\.(?P<rect>[\w$]+)\)\(\),'
    r'(?P=prev)\.isVisible!==(?P=update)\.payload\.isVisible&&'
    r'\(0,(?P=layout)\.(?P<visible>[\w$]+)\)\(\)\.catch\('
    r'[\w$]+=>\{[\w$]+\(\)\.warn\((?P<log>[`"\'])'
    r'Dock visibility relayout failed(?P=log)[^\n]{0,180}?\)\}\),'
    r'[\w$]+\((?P=event)\.uuid\)\}\]'
)
ms = list(anchor.finditer(src))
if len(ms) != 1:
    sys.exit(f'ERROR: expected 1 DockInfoUpdate handler, found {len(ms)}.')

snippet = r'''
/*MARKER*/(async (bindings) => {
  if (process.platform !== "linux" || !process.env.WAYLAND_DISPLAY ||
      !/KDE/i.test(process.env.XDG_CURRENT_DESKTOP || "")) return;

  const {app} = require("electron");
  const {execFile, spawn} = require("node:child_process");
  const fs = require("node:fs/promises");
  const {join} = require("node:path");
  const {randomBytes} = require("node:crypto");
  const {setTimeout: delay} = require("node:timers/promises");
  const daemon = ["org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus"];
  const scripting = ["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting"];
  const runtime = process.env.XDG_RUNTIME_DIR;
  const prefix = "wispr-flow-dock-";
  const run = (...args) => new Promise((resolve, reject) => {
    const child = execFile("busctl", ["--user", "--json=short", "--timeout=2s", "call", ...args],
      {signal: AbortSignal.timeout(2500)}, (error, text) => {
        if (error) reject(error);
        else resolve(text);
      });
    child.unref();
    for (const stream of child.stdio) stream?.unref?.();
  });

  // Serialized into the temporary KWin script; only KWin globals and channel
  // are available there. Cursor motion only schedules work on output changes.
  function watchDock() {
    let active, last;
    const timer = new QTimer();
    timer.singleShot = true;
    timer.interval = 0;
    const refresh = () => timer.start();
    timer.timeout.connect(() => {
      const output = workspace.activeScreen;
      active = output?.name;
      const bounds = output?.geometry;
      let dock;
      if (bounds) {
        const bottom = bounds.y + bounds.height;
        for (const w of workspace.windowList()) {
          if (!w.dock || w.hidden || w.minimized || w.output?.name !== active) continue;
          const g = w.frameGeometry;
          if (g.height <= 0 || g.width <= g.height || g.y >= bottom ||
              Math.abs(g.y + g.height - bottom) >= 1 ||
              g.x >= bounds.x + bounds.width || g.x + g.width <= bounds.x) continue;
          if (!dock || g.y < dock.y) dock = g;
        }
      }
      // Use legal bus-name characters so NameHasOwner can answer normally.
      const value = dock ? [dock.x, dock.y, dock.width, dock.height]
        .map(n => Number(n.toFixed(3)).toString().replace("-", "n").replace(".", "p"))
        .join("_") : "Hidden";
      if (value === last) return;
      last = value;
      callDBus("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        "NameHasOwner", channel + ".Dock_" + value);
    });
    const watch = w => {
      if (w.dock) {
        w.hiddenChanged.connect(refresh);
        w.minimizedChanged.connect(refresh);
        w.frameGeometryChanged.connect(refresh);
        w.outputChanged.connect(refresh);
        refresh();
      }
    };
    workspace.windowList().forEach(watch);
    workspace.windowAdded.connect(watch);
    workspace.windowRemoved.connect(refresh);
    workspace.screensChanged.connect(refresh);
    workspace.windowActivated.connect(refresh);
    workspace.cursorPosChanged.connect(() => {
      if (workspace.activeScreen?.name !== active) refresh();
    });
    refresh();
  }

  let dir, worker, reader, deadline, ready, published = false, stopped = false;
  function publish(dock) {
    const [state, equal, relayout, visibility] = bindings();
    const prev = state.dockInfo;
    const rectChanged = !equal(prev.autoHideDock, dock);
    const visibilityChanged = prev.isVisible !== true;
    if (!rectChanged && !visibilityChanged) return;
    state.dockInfo = {isVisible: true, x: 0, y: 0, ...(dock && {autoHideDock: dock})};
    if (rectChanged) relayout();
    if (visibilityChanged) visibility().catch(() => {});
  }
  function stop(reset = false) {
    if (stopped) return;
    stopped = true;
    clearTimeout(deadline);
    reader?.close();
    worker?.stdin.end();
    if (reset && published) {
      try { publish(undefined); } catch {}
    }
  }

  try {
    app.once("before-quit", () => stop());
    app.once("will-quit", () => stop());
    process.once("exit", () => stop());
    await app.whenReady();
    const stat = runtime && await fs.lstat(runtime);
    if (stopped || !stat?.isDirectory() || stat.uid !== process.getuid() ||
        (stat.mode & 0o077)) return;
    const owner = await run(...daemon, "NameHasOwner", "s", "org.kde.KWin");
    if (JSON.parse(owner).data?.[0] !== true) return;
    for (const entry of await fs.readdir(runtime, {withFileTypes: true})) {
      const stale = /^wispr-flow-dock-([1-9][0-9]*)-[a-f0-9]{12}$/.exec(entry.name);
      if (stopped) return;
      if (!stale || !entry.isDirectory()) continue;
      // ponytail: a reused PID delays cleanup until that PID is gone.
      const alive = await fs.stat(`/proc/${stale[1]}`).then(() => true, e => e.code !== "ENOENT");
      if (alive) continue;
      const old = join(runtime, entry.name);
      await run(...scripting, "unloadScript", "s", entry.name)
        .then(() => fs.rm(join(old, "dock.js"), {force: true}))
        .then(() => fs.rmdir(old)).catch(() => {});
    }
    if (stopped) return;
    const token = randomBytes(6).toString("hex");
    const name = `${prefix}${process.pid}-${token}`;
    const channel = `org.wisprflow.Dock.p${process.pid}.r${token}`;
    const ping = channel + ".Ready";
    const dataPrefix = channel + ".Dock_";
    dir = join(runtime, name);
    await fs.mkdir(dir, {mode: 0o700});
    const file = join(dir, "dock.js");
    await fs.writeFile(file, `const channel=${JSON.stringify(channel)};\n(${watchDock})();\n`,
      {flag: "wx", mode: 0o600});
    if (stopped) return;
    const match = "type='method_call',destination='org.freedesktop.DBus'," +
      "interface='org.freedesktop.DBus',member='NameHasOwner',";
    // Own load and unload in one worker. EOF triggers cleanup even when the
    // app crashes during load; the worker must wait for load before unloading.
    worker = spawn("/bin/sh", ["-c", `
      scripting() { busctl --user --timeout=2s call org.kde.KWin /Scripting org.kde.kwin.Scripting "$@"; }
      cleanup() {
        if [ -n "$monitor" ]; then
          kill "$monitor" 2>/dev/null
          wait "$monitor" 2>/dev/null
        fi
        if [ "$loading" = yes ]; then
          scripting unloadScript s "$1" >/dev/null || return
        fi
        rm -f -- "$2/dock.js" && rmdir -- "$2"
      }
      trap 'cleanup "$1" "$2"' EXIT
      busctl --user --json=short "$3" "$4" "$5" monitor &
      monitor=$!
      exec >/dev/null
      IFS= read -r start || exit
      loading=yes
      reply=$(scripting loadScript ss "$2/dock.js" "$1" </dev/null) || exit
      id=\${reply#i }
      case "$id" in ''|*[!0-9]*) exit 1;; esac
      [ "$reply" = "i $id" ] || exit 1
      busctl --user --timeout=2s call org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script run </dev/null || exit
      IFS= read -r quit
    `, "wispr-flow-dock", name, dir,
      `--match=${match}arg0='${ping}'`,
      `--match=${match}sender='org.kde.KWin',arg0namespace='${channel}'`,
      "--match=type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.kde.KWin'"],
      {detached: true, stdio: ["pipe", "pipe", "ignore"]});
    worker.on("error", () => stop(true));
    worker.stdin.on("error", () => stop(true));
    worker.stdin.unref();
    worker.stdout.unref();
    worker.unref();
    reader = require("node:readline").createInterface({input: worker.stdout});
    reader.on("error", () => stop(true));
    reader.on("close", () => stop(true));
    reader.on("line", line => {
      if (stopped) return;
      try {
        const msg = JSON.parse(line);
        const value = msg.payload?.data?.[0];
        if (msg.member === "NameOwnerChanged") return stop(true);
        if (msg.member !== "NameHasOwner" || msg.payload?.type !== "s") return;
        if (value === ping) { ready = true; return; }
        if (!ready || typeof value !== "string" || !value.startsWith(dataPrefix)) return;
        let dock;
        const rect = value.slice(dataPrefix.length);
        if (rect !== "Hidden") {
          const parts = rect.split("_");
          if (parts.length !== 4 || !parts.every(n => /^n?\d{1,10}(p\d{1,3})?$/.test(n))) return;
          const [x, y, width, height] = parts.map(n => Number(n.replace("n", "-").replace("p", ".")));
          if (width <= 0 || height <= 0) return;
          dock = {edge: "bottom", x, y, width, height};
        }
        published = true;
        publish(dock);
        clearTimeout(deadline);
      } catch { stop(true); }
    });

    // busctl has no portable JSON readiness message. See our own harmless
    // call in the monitor before asking KWin to publish its first snapshot.
    deadline = setTimeout(() => stop(true), 5000).unref();
    while (!ready && !stopped) {
      await run(...daemon, "NameHasOwner", "s", ping);
      if (!ready && !stopped) await delay(50, undefined, {ref: false});
    }
    if (!stopped) worker.stdin.write("start\n");
  } catch { stop(true); }
  finally {
    if (dir && !worker) {
      await fs.rm(join(dir, "dock.js"), {force: true}).then(() => fs.rmdir(dir)).catch(() => {});
    }
  }
})(() => [STATE, (0,EQUAL), (0,LAYOUT.RECT), (0,LAYOUT.VISIBLE)]).catch(() => {})
/*END_KWIN_DOCK*/
'''.replace('MARKER', marker)

m = ms[0]
snippet = re.sub(r'\b(STATE|EQUAL|LAYOUT|RECT|VISIBLE)\b',
                 lambda placeholder: m[placeholder[0].lower()], snippet)
entry = f'({snippet},{m[0]})'
bundle.write_bytes((src[:m.start()] + entry + src[m.end():]).encode('utf-8', 'surrogateescape'))
PY

patch_verify_marker
patch_finish "KWin bottom dock tracking installed in $BUNDLE"
