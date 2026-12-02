#!/usr/bin/env bats
#
# linux-patches.bats
# Unit tests for the renderer/main bundle patches added for the Linux port:
#   * linux-renderer-chrome.sh           -> remaps the <html> platform class linux->win32
#   * linux-window-frame.sh              -> frameless hub/settings window on Linux
#   * linux-hub-focusable.sh             -> hub window focusable/WM-managed on Linux
#   * linux-renderer-treat-as-windows.sh -> widens each renderer's isWindows bind
#                                           (bridge stays honest; no preload touched)
#   * mac-gates.sh                       -> Applications-folder guard gated to darwin
#   * linux-deeplink.sh                  -> cold-start wispr-flow: argv parse on Linux
#   * linux-early-singleton.sh           -> take the single-instance lock before init
#   * helper-env.sh                      -> spreads process.env into the helper env
#   * linux-disable-pill-drag.sh         -> force the drag-overlay flag false on Linux
#   * linux-main-shortcut-defaults.sh   -> Linux seeds the Windows chord map in main
#   * linux-xdg-data-dir.sh             -> app data and logs dirs under XDG_CONFIG_HOME
#   * linux-autostart.sh                -> login items backed by an XDG autostart entry
#   * linux-status-compact.sh           -> compact status bounds only for the pill
#   * linux-cursor-kwin.sh               -> pointer output fallback on KDE Wayland
#   * linux-dock-kwin.sh                 -> visible bottom dock on KDE Wayland
#   * linux-status-picker-anchor.sh     -> status pill pickers anchored at the
#                                           pill on native Wayland (main adds the
#                                           status window's bounds)
#   * helper-resolver.sh                 -> prepends a Linux case to the helper-path
#                                           ternary (inline and exported shapes)
#
# The real bundle is the proprietary, gitignored app -- not available in CI -- so
# each test drives a hermetic minified-JS FIXTURE carrying the exact anchor the
# patch keys on. Every patch is asserted to: apply (marker + transformation),
# leave unrelated sites alone, produce parseable JS (node --check, skipped if
# node is absent), be idempotent (second run is a no-op, byte-identical), and
# bail non-zero on a fixture whose anchor is absent (never silently no-op).
#

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
PATCH_DIR="$SCRIPT_DIR/../scripts/patches"

setup() {
	TEST_TMP=$(mktemp -d)
	export TEST_TMP
	FIX="$TEST_TMP/bundle.js"
	export FIX
}

teardown() {
	if [[ -n "${TEST_TMP:-}" && -d "$TEST_TMP" ]]; then
		rm -rf "$TEST_TMP"
	fi
}

# node --check the fixture, but only if node is installed (it is in the build
# env; a bare bats runner may lack it).
node_check() {
	if command -v node >/dev/null; then
		node --check "$1"
	fi
}

# Assert a second run is a no-op and the file is byte-identical to the first run.
assert_idempotent() {
	local script="$1" target="$2" before after
	before=$(md5sum "$target" | cut -d' ' -f1)
	run bash "$script" "$target"
	[[ "$status" -eq 0 ]]
	[[ "$output" == *lready\ patched* ]]
	after=$(md5sum "$target" | cut -d' ' -f1)
	[[ "$before" == "$after" ]]
}

# =============================================================================
# linux-renderer-chrome.sh
# =============================================================================

@test "chrome: remaps every classList.add(...platform.os) site, leaves others" {
	cat > "$FIX" <<'JS'
document.documentElement.classList.add(window.electron.platform.os);
function f(el){el.classList.add(window.electron.platform.os)}
requestAnimationFrame(()=>x.classList.add(Yw.animated));
JS
	run bash "$PATCH_DIR/linux-renderer-chrome.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -q 'WISPR_LINUX_WIN32_CHROME' "$FIX"
	# both platform.os sites became a linux->win32 ternary
	[[ "$(grep -c '"linux"===window.electron.platform.os?"win32"' "$FIX")" -eq 2 ]]
	# the unrelated animated site is untouched
	grep -qF 'classList.add(Yw.animated)' "$FIX"
	node_check "$FIX"
}

@test "chrome: idempotent on second run" {
	cat > "$FIX" <<'JS'
document.documentElement.classList.add(window.electron.platform.os);
JS
	bash "$PATCH_DIR/linux-renderer-chrome.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-renderer-chrome.sh" "$FIX"
}

@test "chrome: bails non-zero when the anchor is absent" {
	cat > "$FIX" <<'JS'
requestAnimationFrame(()=>x.classList.add(Yw.animated));
JS
	run bash "$PATCH_DIR/linux-renderer-chrome.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_WIN32_CHROME' "$FIX"
}

# =============================================================================
# linux-window-frame.sh
# =============================================================================

@test "window-frame: widens the win32 hidden-titlebar predicate to include linux" {
	# The 1.5.695 mac branch dropped "hiddenInset" -- it now sets
	# {frame:!1,titleBarStyle:"hidden",trafficLightPosition,...}. The anchor no
	# longer keys on the mac branch, only on the win32 predicate + hidden assign.
	cat > "$FIX" <<'JS'
var s={tD:false},t={};
s.tD?Object.assign(t,{frame:!1,titleBarStyle:"hidden",trafficLightPosition:{x:1e4,y:10},transparent:!0,hasShadow:!0}):"win32"===process.platform&&Object.assign(t,{titleBarStyle:"hidden",autoHideMenuBar:!0});
JS
	run bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -q 'WISPR_LINUX_FRAMELESS' "$FIX"
	grep -qF '"win32"===process.platform||"linux"===process.platform' "$FIX"
	# the mac branch is left untouched
	grep -qF 'trafficLightPosition:{x:1e4,y:10}' "$FIX"
	node_check "$FIX"
}

@test "window-frame: idempotent on second run" {
	cat > "$FIX" <<'JS'
var s={tD:false},t={};
s.tD?Object.assign(t,{frame:!1,titleBarStyle:"hidden",trafficLightPosition:{x:1e4,y:10},transparent:!0,hasShadow:!0}):"win32"===process.platform&&Object.assign(t,{titleBarStyle:"hidden",autoHideMenuBar:!0});
JS
	bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-window-frame.sh" "$FIX"
}

@test "window-frame: bails non-zero when no matching window config exists" {
	cat > "$FIX" <<'JS'
var t={};Object.assign(t,{titleBarStyle:"default"});
JS
	run bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_FRAMELESS' "$FIX"
}

@test "window-frame: matches the 1.6.897 site with frame:!1 between the keys" {
	# Shipped 1.6.897 bytes: upstream inserted `frame:!1` between
	# titleBarStyle and autoHideMenuBar at the meeting_recorder site (the
	# exact-text anchor went to zero). The meeting_ax_inspector site alongside
	# carries the same object in a two-way switch with NO win32 predicate; its
	# else branch already covers Linux, so it must be left alone and the count
	# must stay at exactly one.
	cat > "$FIX" <<'JS'
var c={tD:false},o={tD:false},t={},u={};
c.tD?Object.assign(t,{frame:!1,titleBarStyle:"hidden",trafficLightPosition:{x:1e4,y:10},transparent:!0,hasShadow:!0}):"win32"===process.platform&&Object.assign(t,{titleBarStyle:"hidden",frame:!1,autoHideMenuBar:!0});
o.tD?Object.assign(u,{titleBarStyle:"hidden",trafficLightPosition:{x:12,y:16}}):Object.assign(u,{titleBarStyle:"hidden",autoHideMenuBar:!0});
JS
	run bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF '/*WISPR_LINUX_FRAMELESS*/"win32"===process.platform||"linux"===process.platform)&&Object.assign(t,{titleBarStyle:"hidden",frame:!1,autoHideMenuBar:!0})' "$FIX"
	# the ax-inspector two-way switch is untouched
	grep -qF '):Object.assign(u,{titleBarStyle:"hidden",autoHideMenuBar:!0});' "$FIX"
	[[ $(grep -o 'WISPR_LINUX_FRAMELESS' "$FIX" | wc -l) -eq 1 ]]
	node_check "$FIX"
}

@test "window-frame: fence stops the loosened anchor at a brace boundary" {
	# Near-miss for the `[^{}]` fence: the two keys sit in ADJACENT object
	# literals of the same win32 branch. An unfenced `.*?` between the keys
	# would match across `})&&Object.assign(t,{`; the fence must not.
	cat > "$FIX" <<'JS'
var t={};
"win32"===process.platform&&Object.assign(t,{titleBarStyle:"hidden"})&&Object.assign(t,{autoHideMenuBar:!0});
JS
	run bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_FRAMELESS' "$FIX"
}

@test "window-frame: ignores a win32 assign that does not hide the menu bar" {
	# One character from the anchor: autoHideMenuBar:!1 instead of !0.
	cat > "$FIX" <<'JS'
var t={};
"win32"===process.platform&&Object.assign(t,{titleBarStyle:"hidden",frame:!1,autoHideMenuBar:!1});
JS
	run bash "$PATCH_DIR/linux-window-frame.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_FRAMELESS' "$FIX"
}

# =============================================================================
# linux-hub-focusable.sh
# =============================================================================

@test "hub-focusable: rewrites the Hub focusable:!1, leaves overlays alone" {
	cat > "$FIX" <<'JS'
const t={title:"Flow Hub",center:!0,show:!1,webPreferences:{preload:require("path").resolve(__dirname,"../renderer","hub","preload.js"),devTools:"development"===_.M0||(0,N.Pv)(d.RA.prefs?.user.email||"")},focusable:!1};_.tD?Object.assign(t,{frame:!1,titleBarStyle:"hidden"}):Object.assign(t,{frame:!1,autoHideMenuBar:!0});
const ov=new r.BrowserWindow({show:!1,transparent:!0,frame:!1,hasShadow:!1,focusable:!1,skipTaskbar:!0});
JS
	run bash "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -q 'WISPR_LINUX_HUB_FOCUSABLE' "$FIX"
	# the Hub site now gates focusable on the platform
	grep -qF 'focusable:/*WISPR_LINUX_HUB_FOCUSABLE*/"linux"===process.platform}' "$FIX"
	# the overlay's intentional focusable:!1 is untouched (exactly one remains)
	[[ "$(grep -c 'focusable:!1' "$FIX")" -eq 1 ]]
	grep -qF 'hasShadow:!1,focusable:!1,skipTaskbar:!0' "$FIX"
	node_check "$FIX"
}

@test "hub-focusable: tolerates keys between preload and devTools (1.6.1264+)" {
	cat > "$FIX" <<'JS'
const t={title:"Flow Hub",show:!1,webPreferences:{...A.g,preload:require("path").resolve(__dirname,"../renderer","hub","preload.js"),webviewTag:(0,x.qK)(),devTools:"development"===w.M0||(0,N.Pv)(p.RA.prefs?.user.email||"")},focusable:!1};
const ov=new r.BrowserWindow({show:!1,transparent:!0,frame:!1,hasShadow:!1,focusable:!1,skipTaskbar:!0});
JS
	run bash "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'webviewTag:(0,x.qK)(),devTools:' "$FIX"
	grep -qF 'focusable:/*WISPR_LINUX_HUB_FOCUSABLE*/"linux"===process.platform}' "$FIX"
	[[ "$(grep -c 'focusable:!1' "$FIX")" -eq 1 ]]
	node_check "$FIX"
}

@test "hub-focusable: never spans a nested object after the preload (near-miss)" {
	# `[^{}]*` is what keeps the match inside webPreferences now that the
	# anchor no longer names devTools; a brace in between must stop it.
	cat > "$FIX" <<'JS'
const t={title:"Flow Hub",webPreferences:{preload:require("path").resolve(__dirname,"../renderer","hub","preload.js"),extra:{x:1},devTools:!1},focusable:!1};
JS
	run bash "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_HUB_FOCUSABLE' "$FIX"
}

@test "hub-focusable: idempotent on second run" {
	cat > "$FIX" <<'JS'
const t={title:"Flow Hub",center:!0,show:!1,webPreferences:{preload:require("path").resolve(__dirname,"../renderer","hub","preload.js"),devTools:"development"===_.M0},focusable:!1};
JS
	bash "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
}

@test "hub-focusable: bails non-zero when the Hub anchor is absent" {
	cat > "$FIX" <<'JS'
const ov=new r.BrowserWindow({show:!1,transparent:!0,frame:!1,hasShadow:!1,focusable:!1,skipTaskbar:!0});
JS
	run bash "$PATCH_DIR/linux-hub-focusable.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_HUB_FOCUSABLE' "$FIX"
}

# =============================================================================
# linux-renderer-treat-as-windows.sh
# =============================================================================

@test "treat-as-windows: widens the isWindows bind to include linux, honest bridge" {
	cat > "$FIX" <<'JS'
const y="undefined"!=typeof window?window.electron:void 0,$=y?.platform?.isMacOS??!1,x=y?.platform?.isWindows??!1,k="2025-03-01";
const na=x?Yi:Li,delay=x?500:100;
JS
	run bash "$PATCH_DIR/linux-renderer-treat-as-windows.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -q 'WISPR_LINUX_RENDERER_ISWIN' "$FIX"
	# the bind is widened, reusing the SAME window.electron local (y) for the OS check
	grep -qF 'x=((y?.platform?.isWindows??!1)||"linux"===y?.platform?.os)/*WISPR_LINUX_RENDERER_ISWIN*/' "$FIX"
	# isMacOS bind is untouched; the bridge property name itself is never flipped
	grep -qF '$=y?.platform?.isMacOS??!1' "$FIX"
	# downstream consumers (na, delay) are left exactly as-is -- they ride on x
	grep -qF 'na=x?Yi:Li' "$FIX"
	grep -qF 'delay=x?500:100' "$FIX"
	node_check "$FIX"
}

@test "treat-as-windows: idempotent on second run" {
	cat > "$FIX" <<'JS'
const y=window.electron,$=y?.platform?.isMacOS??!1,x=y?.platform?.isWindows??!1;
JS
	bash "$PATCH_DIR/linux-renderer-treat-as-windows.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-renderer-treat-as-windows.sh" "$FIX"
}

@test "treat-as-windows: bails non-zero when the renderer has no isWindows bind" {
	cat > "$FIX" <<'JS'
const y=window.electron,$=y?.platform?.isMacOS??!1;
JS
	run bash "$PATCH_DIR/linux-renderer-treat-as-windows.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_RENDERER_ISWIN' "$FIX"
}

# =============================================================================
# mac-gates.sh
# =============================================================================

@test "mac-gates: gates the Applications-folder guard to darwin" {
	cat > "$FIX" <<'JS'
const i={app:{getAppPath:()=>""}},c={H8:!1};
const w=()=>{if(c.H8)return!1;const e=i.app.getAppPath();return e};
JS
	run bash "$PATCH_DIR/mac-gates.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'w=()=>{if(c.H8)return!1;if("darwin"!==process.platform)return!1;const e=' "$FIX"
	node_check "$FIX"
}

@test "mac-gates: gates the async guard (1.6.1264+)" {
	cat > "$FIX" <<'JS'
const i={app:{getAppPath:()=>""}},l={H8:!1};
const C=async()=>{if(l.H8)return!1;const e=i.app.getAppPath();return e};
JS
	run bash "$PATCH_DIR/mac-gates.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'C=async()=>{if(l.H8)return!1;if("darwin"!==process.platform)return!1;const e=' "$FIX"
	node_check "$FIX"
}

@test "mac-gates: idempotent on second run" {
	cat > "$FIX" <<'JS'
const i={app:{getAppPath:()=>""}},l={H8:!1};
const C=async()=>{if(l.H8)return!1;const e=i.app.getAppPath();return e};
JS
	bash "$PATCH_DIR/mac-gates.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/mac-gates.sh" "$FIX"
}

@test "mac-gates: leaves a getAppPath() site without the early-out alone" {
	# Near-miss: the other getAppPath() callers have no `if(<flag>)return!1;`
	# right before the call, so the anchor must not take them.
	cat > "$FIX" <<'JS'
const i={app:{getAppPath:()=>""}};
const u=async()=>{const e=i.app.getAppPath();return e};
JS
	run bash "$PATCH_DIR/mac-gates.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'darwin' "$FIX"
}

# =============================================================================
# linux-deeplink.sh
# =============================================================================

@test "deeplink: widens the cold-start win32 argv guard to include linux" {
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
if(f.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e)}
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -q 'WISPR_LINUX_DEEPLINK' "$FIX"
	grep -qF 'if(f.H8||"linux"===process.platform){' "$FIX"
	node_check "$FIX"
}

@test "deeplink: widens the guard when it ends a comma sequence (1.6.1264+)" {
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}let t;
if(t=app.setAsDefaultProtocolClient("wispr-flow"),app.on("open-url",(e,t)=>{L(t)}),A.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e)}
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF ',A.H8||"linux"===process.platform){/*WISPR_LINUX_DEEPLINK*/' "$FIX"
	node_check "$FIX"
}

@test "deeplink: refuses a negated guard (near-miss for the anchor)" {
	# `if(!f.H8)` is a different condition; widening it with `||linux` would
	# invert the meaning, so the anchor must not take it.
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
if(!f.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e)}
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_DEEPLINK' "$FIX"
}

@test "deeplink: refuses a guard that ends an && chain (near-miss for the lead)" {
	# `if(a&&f.H8)` widened to `a&&f.H8||linux` would skip `a` on Linux:
	# only `if(` and `,` are safe leads.
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}var a=!0;
if(a&&f.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e)}
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_DEEPLINK' "$FIX"
}

@test "deeplink: refuses a while( guard (near-miss for the if( lead)" {
	# A bare `(` lead would widen this into valid but different JS.
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
while(f.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e);break}
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_DEEPLINK' "$FIX"
}

@test "deeplink: a parameter list after a comma fails loudly, file restored" {
	# `,e){` also ends a parameter list; the rewrite there does not parse, so
	# the syntax check must reject it and restore the original bytes.
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
function q(a,e){const t=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));t&&L(t)}
JS
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	cmp -s "$FIX" "$FIX.before"
}

@test "deeplink: idempotent on second run" {
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
if(f.H8){const e=B(process.argv.find(e=>e.startsWith("wispr-flow:")||e.startsWith("wispr-flow/")));e&&L(e)}
JS
	bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-deeplink.sh" "$FIX"
}

@test "deeplink: leaves the cross-platform second-instance handler untouched" {
	# second-instance scans r.find(...), NOT process.argv.find(...) -- the anchor
	# must not match it, so the patch must bail (0 cold-start guards present).
	cat > "$FIX" <<'JS'
function L(x){}function B(x){return x}
app.on("second-instance",(e,r)=>{if(f.H8){const u=B(r.find(e=>e.startsWith("wispr-flow:")));u&&L(u)}});
JS
	run bash "$PATCH_DIR/linux-deeplink.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_DEEPLINK' "$FIX"
}

# =============================================================================
# linux-early-singleton.sh
# =============================================================================

@test "early-singleton: guard lands after the license banner, before the IIFE" {
	cat > "$FIX" <<'JS'
/*! For license information please see index.js.LICENSE.txt */
!function(){console.log("app init")}()
JS
	run bash "$PATCH_DIR/linux-early-singleton.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	# License banner stays line 1.
	[[ "$(head -1 "$FIX")" == '/*! For license information please see index.js.LICENSE.txt */' ]]
	# Guard is line 2 and keys on the real Electron API, not a minified name.
	grep -qF 'WISPR_LINUX_EARLY_SINGLETON_V1' "$FIX"
	grep -qF 'require("electron").app' "$FIX"
	grep -qF 'requestSingleInstanceLock' "$FIX"
	grep -qF 'process.exit(0)' "$FIX"
	# Nothing but the banner precedes the guard.
	[[ "$(grep -nF 'WISPR_LINUX_EARLY_SINGLETON_V1' "$FIX" | cut -d: -f1)" -eq 2 ]]
	node_check "$FIX"
}

@test "early-singleton: guard at byte 0 when there is no banner" {
	printf '!function(){console.log("app init")}()' > "$FIX"
	run bash "$PATCH_DIR/linux-early-singleton.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ "$(grep -nF 'WISPR_LINUX_EARLY_SINGLETON_V1' "$FIX" | cut -d: -f1)" -eq 1 ]]
	node_check "$FIX"
}

@test "early-singleton: idempotent on second run" {
	printf '!function(){console.log("app init")}()' > "$FIX"
	bash "$PATCH_DIR/linux-early-singleton.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-early-singleton.sh" "$FIX"
}

@test "early-singleton: keeps a backup of the pre-patch bundle" {
	printf '!function(){console.log("app init")}()' > "$FIX"
	run bash "$PATCH_DIR/linux-early-singleton.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ -f "$FIX.earlysingleton.orig" ]]
	cmp -s "$FIX.earlysingleton.orig" <(printf '!function(){console.log("app init")}()')
}

# =============================================================================
# helper-env.sh
# =============================================================================

@test "helper-env: spreads process.env into the inline spawn env (<=1.6.7)" {
	cat > "$FIX" <<'JS'
var s="h",o={spawn:function(){}},f={kL:"",M0:""};
o.spawn(s,{stdio:["pipe","pipe","pipe","pipe"],env:{sentryDSN:f.kL,environment:f.M0}});
JS
	run bash "$PATCH_DIR/helper-env.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'env:{/*WISPR_LINUX_HELPER_ENV*/...process.env,sentryDSN:f.kL,environment:f.M0}' "$FIX"
	node_check "$FIX"
}

@test "helper-env: spreads process.env into the hoisted env factory (>=1.6.774)" {
	# Shipped 1.6.897 shape: the object lives in a factory the spawn calls.
	cat > "$FIX" <<'JS'
var a={app:{isPackaged:!0}},f={kL:"",M0:"",iP:!1},o={spawn:function(){}},s="h";
const N=(e=a.app.isPackaged)=>({sentryDSN:f.kL,environment:f.M0,sentryLocalDebug:f.iP?"true":"",developmentFileLogging:e?"false":"true"});
o.spawn(s,{stdio:["pipe","pipe","pipe","pipe"],env:N()});
JS
	run bash "$PATCH_DIR/helper-env.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF '=>({/*WISPR_LINUX_HELPER_ENV*/...process.env,sentryDSN:f.kL,' "$FIX"
	# the spawn site itself is untouched
	grep -qF 'stdio:["pipe","pipe","pipe","pipe"],env:N()' "$FIX"
	node_check "$FIX"
}

@test "helper-env: idempotent on second run" {
	cat > "$FIX" <<'JS'
var a={app:{isPackaged:!0}},f={kL:""},o={spawn:function(){}},s="h";
const N=(e=a.app.isPackaged)=>({sentryDSN:f.kL});
o.spawn(s,{stdio:["pipe","pipe","pipe","pipe"],env:N()});
JS
	bash "$PATCH_DIR/helper-env.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/helper-env.sh" "$FIX"
}

@test "helper-env: rewrites an upstream spread to the marked shape, once" {
	# If upstream ever spreads process.env itself the fix is a no-op in effect,
	# but the marker must still land so verify-patches.sh keeps its fingerprint.
	cat > "$FIX" <<'JS'
var f={kL:""},o={spawn:function(){}},s="h";
o.spawn(s,{stdio:["pipe","pipe","pipe","pipe"],env:{...process.env,sentryDSN:f.kL}});
JS
	run bash "$PATCH_DIR/helper-env.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'env:{/*WISPR_LINUX_HELPER_ENV*/...process.env,sentryDSN:f.kL}' "$FIX"
	[[ $(grep -o 'process.env' "$FIX" | wc -l) -eq 1 ]]
	node_check "$FIX"
}

@test "helper-env: bails when the env object has no 4-pipe spawn beside it" {
	# Near-miss: `{sentryDSN:` present, but the fd-3 helper spawn is not. The
	# object is then not the helper env and must not be touched.
	cat > "$FIX" <<'JS'
var f={kL:""},o={spawn:function(){}},s="h";
const T={sentryDSN:f.kL};
o.spawn(s,{stdio:["pipe","pipe","pipe"],env:T});
JS
	run bash "$PATCH_DIR/helper-env.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_HELPER_ENV' "$FIX"
}

@test "helper-env: bails when the env object anchor is not unique" {
	cat > "$FIX" <<'JS'
var f={kL:""},o={spawn:function(){}},s="h";
const A={sentryDSN:f.kL},B={sentryDSN:f.kL};
o.spawn(s,{stdio:["pipe","pipe","pipe","pipe"],env:A});
JS
	run bash "$PATCH_DIR/helper-env.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_HELPER_ENV' "$FIX"
}

# =============================================================================
# linux-disable-pill-drag.sh
# =============================================================================

@test "pill-drag: forces the handler's flag false on Linux, leaves the blackout site alone" {
	# Shipped 1.6.897 bytes: the drag-overlay handler opens with `let t,n;if(`
	# and the sibling blackout-overlay handler beside it has the same log
	# shape with a different developer string and no `let` prelude.
	cat > "$FIX" <<'JS'
var i={globalShortcut:{isRegistered:()=>!1,register:()=>!0,unregister:()=>{}}},o=()=>({info(){},warn(){}}),Y,Z,ke=()=>{};
const Ie=(e,t)=>{o().info(`[Blackout Overlay]: Setting blackout overlay state to ${e} (source: ${t})`),Y=e,ke()},Le=e=>{let t,n;if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e?i.globalShortcut.isRegistered("Escape")||i.globalShortcut.register("Escape",()=>Le(!1)):i.globalShortcut.isRegistered("Escape")&&i.globalShortcut.unregister("Escape"),ke(),e){t=1,n=2}};
JS
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'Le=e=>{let t,n;if(/*WISPR_LINUX_DISABLE_PILL_DRAG*/"linux"===process.platform){e=!1}if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,' "$FIX"
	# exactly one insertion; the blackout handler is untouched
	[[ "$(grep -o 'WISPR_LINUX_DISABLE_PILL_DRAG' "$FIX" | wc -l)" -eq 1 ]]
	grep -qF 'const Ie=(e,t)=>{o().info(`[Blackout Overlay]' "$FIX"
	node_check "$FIX"
}

@test "pill-drag: matches a handler with no declaration prelude (if( right after the brace)" {
	# The prelude is the minifier's hoisted `let`, not part of the shape;
	# a bundle that drops it must still patch, with the gate in the same place.
	cat > "$FIX" <<'JS'
var o=()=>({info(){}}),Z;
const Le=e=>{if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){}};
JS
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'Le=e=>{if(/*WISPR_LINUX_DISABLE_PILL_DRAG*/"linux"===process.platform){e=!1}if(o().info(`[Drag Overlay]' "$FIX"
	node_check "$FIX"
}

@test "pill-drag: reproduces a reshaped prelude verbatim (split declarations)" {
	cat > "$FIX" <<'JS'
var o=()=>({info(){}}),Z;
const Le=e=>{let t;var n;if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){t=1,n=2}};
JS
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'Le=e=>{let t;var n;if(/*WISPR_LINUX_DISABLE_PILL_DRAG*/"linux"===process.platform){e=!1}if(o().info(`[Drag Overlay]' "$FIX"
	node_check "$FIX"
}

@test "pill-drag: the prelude fence stops at a nested block (near miss)" {
	# A brace inside the prelude is a structural boundary the bounded run must
	# not cross, so the anchor finds nothing and the patch fails closed for a
	# re-audit rather than injecting past an unknown statement.
	cat > "$FIX" <<'JS'
var o=()=>({info(){}}),Z;
const Le=e=>{let t={};if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){t=1}};
JS
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'found 0'* ]]
	run grep -q 'WISPR_LINUX_DISABLE_PILL_DRAG' "$FIX"
	[[ "$status" -ne 0 ]]
}

@test "pill-drag: the prelude budget is 80 characters (near miss at 81)" {
	local pad80 pad81
	pad80="let $(printf 'a%.0s' {1..75});"
	pad81="let $(printf 'a%.0s' {1..76});"
	[[ ${#pad80} -eq 80 && ${#pad81} -eq 81 ]]
	printf 'var o=()=>({info(){}}),Z;\nconst Le=e=>{%sif(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){}};\n' "$pad80" > "$FIX"
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	printf 'var o=()=>({info(){}}),Z;\nconst Le=e=>{%sif(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){}};\n' "$pad81" > "$FIX"
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'found 0'* ]]
}

@test "pill-drag: idempotent on second run" {
	cat > "$FIX" <<'JS'
var o=()=>({info(){}}),Z;
const Le=e=>{let t,n;if(o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),Z=e,e){t=1,n=2}};
JS
	bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
}

@test "pill-drag: bails non-zero when the log string is present but the handler shape is not" {
	# The 1.5.789 shape: same developer string, but the handler is a comma
	# expression with no `if(` at all. A decoy with the literal but not the
	# call shape must not be patched.
	cat > "$FIX" <<'JS'
var o=()=>({info(){}}),R;
const U=e=>{o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`),R=e};
JS
	run bash "$PATCH_DIR/linux-disable-pill-drag.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_DISABLE_PILL_DRAG' "$FIX"
}

# =============================================================================
# linux-status-picker-anchor.sh
# =============================================================================

# The shipped 1.6.957 handlers, with the fetch-link picker replaced by the
# 1.6.1689 live meeting hover. Stubs stand in for Electron and meeting state.
write_picker_fixture() {
	cat > "$FIX" <<'JS'
var g={Z4:(c,f,h)=>{H[c]=h},Bn:(w,c,p)=>{S.push({w,c,p})}},Wr=g,v={f:()=>!1,e:()=>{}},b={QW:()=>!1,Wi:async()=>!1},Xi={sd:()=>{},L2:()=>{}},C=()=>{},rr=o;
const z={getState:()=>({meetingRecorder:{currentMeeting:{phase:"recording",meetingId:"m"}}})},N=()=>!0,Y=()=>{},R=r=>r?.width===12&&r?.height===6,Z=(w,r)=>S.push({w,c:"keep-open",p:{screenX:r.x,screenY:r.y}});
const $live=e=>{const{phase:t,meetingId:n}=z.getState().meetingRecorder.currentMeeting,r=A.RA.contextMenuWindow,i=A.RA.isContextMenuOpen&&!!r;if(!N()||i||!R(e.hoverKeepOpenRect))return!1;o().info("Showing live meeting hover"),Y(!1,"non-diff");const $w=A.RA.contextMenuWindow;return Z($w,e.hoverKeepOpenRect),(0,g.Bn)($w,d.qM.ShowLiveMeetingHover,e),!0};
(0,g.Z4)(d.qM.ShowLiveMeetingHover,!0,$live);
const k=()=>{o().info("Context menu window is destroyed, skipping hide context menu"),(0,g.Bn)(A.RA.statusWindow,d.qM.DidHide,{cursorScreenPoint:i.screen.getCursorScreenPoint()}),o().info("Finished hiding context menu window")};
(0,g.Z4)(d.qM.ShowAutoPolishPicker,!1,e=>{o().info("Showing auto polish picker"),C(),(0,g.Bn)(A.RA.contextMenuWindow,d.qM.ShowAutoPolishPicker,e)}),(0,g.Z4)(d.qM.HideAutoPolishPicker,!1,()=>{k(),(0,g.Bn)(A.RA.statusWindow,d.qM.HideAutoPolishPicker)}),(0,g.Z4)(d.qM.ShowShortcutJoinDrawer,!0,e=>(0,v.f)()?((0,v.e)(e.source),!1):(o().info("Showing shortcut join drawer"),queueMicrotask(()=>{(async e=>{const t=(0,b.QW)();C(!1);const n=t?e.calendarConnected??await(0,b.Wi)(0):"unavailable",r="boolean"==typeof n?n:null;(0,g.Bn)(A.RA.contextMenuWindow,d.qM.ShowShortcutJoinDrawer,{...e,calendarConnected:r,calendarAvailable:t})})(e).catch(e=>{o().error("Failed to show shortcut join drawer",{customAttributes:{error:String(e)}}),(0,g.Bn)(A.RA.statusWindow,d.qM.DidHide,{cursorScreenPoint:i.screen.getCursorScreenPoint()})})}),!0)),(0,g.Z4)(d.qM.HideShortcutJoinDrawer,!1,()=>{k(),(0,g.Bn)(A.RA.statusWindow,d.qM.HideShortcutJoinDrawer)});
new class{registerContextMenuListeners(){(0,Wr.Z4)(pr.qM.ShowExtensionContextMenu,!1,e=>{rr().info("Showing extension context menu",{customAttributes:{bubbleId:e.bubbleId,extensionName:e.extensionName}}),(0,Xi.sd)(),(0,Wr.Bn)(Gr.RA.contextMenuWindow,pr.qM.ShowExtensionContextMenu,e)}),(0,Wr.Z4)(pr.qM.HideExtensionContextMenu,!1,()=>{(0,Xi.L2)(),(0,Wr.Bn)(Gr.RA.statusWindow,pr.qM.HideExtensionContextMenu)})}}().registerContextMenuListeners();
JS
}

# Run the fixture as a function body with a fake electron and window registry,
# fire every Show/Hide handler once, and print what main forwarded. $1 is the
# ozone-platform switch value, $2 the WAYLAND_DISPLAY to set ('' = unset).
run_picker_fixture() {
	local ozone="$1" wayland="$2"
	OZONE="$ozone" WL="$wayland" node -e '
const fs = require("fs");
if (process.env.WL) process.env.WAYLAND_DISPLAY = process.env.WL;
else delete process.env.WAYLAND_DISPLAY;
const H = {}, S = [];
const ch = new Proxy({}, {get: (_, k) => k});
const d = {qM: ch}, pr = d;
const win = (n) => ({n, isDestroyed: () => !1, focus() {},
	setFocusable() {}, getBounds: () => ({x: 1200, y: 1000})});
const A = {RA: {statusWindow: win("status"), contextMenuWindow: win("menu")}};
const Gr = A;
const i = {screen: {getCursorScreenPoint: () => ({x: 1250, y: 1030})}};
const o = () => ({info() {}, error() {}});
const fake = (m) => m === "electron" ? {app: {commandLine:
	{getSwitchValue: () => process.env.OZONE}}} : require(m);
new Function("require", "H", "S", "d", "pr", "A", "Gr", "i", "o",
	fs.readFileSync(process.argv[1], "utf8"))(fake, H, S, d, pr, A, Gr, i, o);
const pt = {screenX: 30, screenY: 12};
H.ShowAutoPolishPicker(pt);
H.ShowLiveMeetingHover({...pt, hoverKeepOpenRect: {x: 24, y: 8, width: 12, height: 6}});
H.ShowExtensionContextMenu({...pt, bubbleId: "b", extensionName: "x"});
H.ShowShortcutJoinDrawer({...pt, source: "s"});
H.HideAutoPolishPicker();
setTimeout(() => {
	for (const s of S) {
		const p = s.p || {}, q = p.cursorScreenPoint;
		console.log(s.w.n + " " + s.c + " " + (q ? q.x + "," + q.y
			: p.screenX !== undefined ? p.screenX + "," + p.screenY : "-"));
	}
}, 10);
' "$FIX"
}

@test "picker-anchor: wraps three forwards, the live hover payload and both DidHide points" {
	write_picker_fixture
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ "$(grep -o 'WISPR_LINUX_PICKER_ANCHOR' "$FIX" | wc -l)" -eq 6 ]]
	grep -qF '(0,g.Bn)(A.RA.contextMenuWindow,d.qM.ShowAutoPolishPicker,/*WISPR_LINUX_PICKER_ANCHOR*/(((p,b)=>b&&p?{...p,screenX:(p.screenX??0)+b.x,screenY:(p.screenY??0)+b.y}:p)(e,"linux"===process.platform&&!!process.env.WAYLAND_DISPLAY&&"x11"!==require("electron").app.commandLine.getSwitchValue("ozone-platform")&&!A.RA.statusWindow?.isDestroyed?.()&&A.RA.statusWindow?.getBounds())))})' "$FIX"
	grep -qF 'e=/*WISPR_LINUX_PICKER_ANCHOR*/' "$FIX"
	grep -qF '(0,Wr.Bn)(Gr.RA.contextMenuWindow,pr.qM.ShowExtensionContextMenu,/*WISPR_LINUX_PICKER_ANCHOR*/' "$FIX"
	grep -qF '&&!Gr.RA.statusWindow?.isDestroyed?.()&&Gr.RA.statusWindow?.getBounds())))})' "$FIX"
	grep -qF 'd.qM.ShowShortcutJoinDrawer,{.../*WISPR_LINUX_PICKER_ANCHOR*/' "$FIX"
	[[ "$(grep -o 'DidHide,{cursorScreenPoint:/\*WISPR_LINUX_PICKER_ANCHOR\*/(((p,b)=>b&&p?{x:p.x-b.x,y:p.y-b.y}:p)(i.screen.getCursorScreenPoint(),' "$FIX" | wc -l)" -eq 2 ]]
	# the Hide* forwards to the status window carry no point and stay as shipped
	grep -qF '(0,g.Bn)(A.RA.statusWindow,d.qM.HideAutoPolishPicker)}' "$FIX"
	grep -qF '(0,Wr.Bn)(Gr.RA.statusWindow,pr.qM.HideExtensionContextMenu)}' "$FIX"
	node_check "$FIX"
}

@test "picker-anchor: on native Wayland the pickers land at the pill" {
	command -v node >/dev/null || skip 'node not installed'
	[[ "$(uname -s)" == Linux ]] || skip 'the gate is linux-only'
	write_picker_fixture
	bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	run run_picker_fixture '' 'wayland-0'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'menu ShowAutoPolishPicker 1230,1012'* ]]
	[[ "$output" == *'menu ShowLiveMeetingHover 1230,1012'* ]]
	[[ "$output" == *'menu keep-open 1224,1008'* ]]
	[[ "$output" == *'menu ShowExtensionContextMenu 1230,1012'* ]]
	[[ "$output" == *'menu ShowShortcutJoinDrawer 1230,1012'* ]]
	# the cursor goes back in the status window's own frame
	[[ "$output" == *'status DidHide 50,30'* ]]
}

@test "picker-anchor: X11, XWayland and the unpatched bundle forward as shipped" {
	command -v node >/dev/null || skip 'node not installed'
	write_picker_fixture
	run run_picker_fixture '' 'wayland-0'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'menu ShowAutoPolishPicker 30,12'* ]]
	[[ "$output" == *'status DidHide 1250,1030'* ]]
	bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	# WISPR_USE_X11=1: a Wayland session, but the app runs on XWayland
	run run_picker_fixture 'x11' 'wayland-0'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'menu ShowAutoPolishPicker 30,12'* ]]
	[[ "$output" == *'menu ShowShortcutJoinDrawer 30,12'* ]]
	[[ "$output" == *'status DidHide 1250,1030'* ]]
	# a plain X11 session has no WAYLAND_DISPLAY
	run run_picker_fixture '' ''
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'menu ShowLiveMeetingHover 30,12'* ]]
	[[ "$output" == *'menu keep-open 24,8'* ]]
	[[ "$output" == *'status DidHide 1250,1030'* ]]
}

# Grow the drawer's async body by a statement of exactly $1 characters, after
# the calendar lookup's C(!1); call, the way 1.6.1209 grew it.
pad_drawer_body() {
	local n="$1" pad
	pad=$(printf 'x%.0s' $(seq "$((n - 13))"))
	sed -i "s/const t=(0,b.QW)();C(!1);/&o().info(\"$pad\");/" "$FIX"
}

@test "picker-anchor: site D reaches a drawer forward 469 characters past its log line (1.6.1209)" {
	command -v node >/dev/null || skip 'node not installed'
	[[ "$(uname -s)" == Linux ]] || skip 'the gate is linux-only'
	write_picker_fixture
	# 149 characters on 1.6.957, 469 on 1.6.1209 and 1.6.1264
	pad_drawer_body 320
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'd.qM.ShowShortcutJoinDrawer,{.../*WISPR_LINUX_PICKER_ANCHOR*/' "$FIX"
	run run_picker_fixture '' 'wayland-0'
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'menu ShowShortcutJoinDrawer 1230,1012'* ]]
}

@test "picker-anchor: site D's budget is 1000 characters past the log line (near miss at 1001)" {
	write_picker_fixture
	pad_drawer_body 852
	cp "$FIX" "$TEST_TMP/before.js"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"'D shortcut-join drawer' site(s), found 0"* ]]
	cmp -s "$FIX" "$TEST_TMP/before.js"
}

@test "picker-anchor: idempotent on second run" {
	write_picker_fixture
	bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
}

@test "picker-anchor: bails and writes nothing when one site is missing" {
	write_picker_fixture
	sed -i 's/"Showing extension context menu"/"Opening extension context menu"/' "$FIX"
	cp "$FIX" "$TEST_TMP/before.js"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"'C extension bubble menu' site(s), found 0"* ]]
	cmp -s "$FIX" "$TEST_TMP/before.js"
}

@test "picker-anchor: bails when a DidHide sender is added or dropped" {
	write_picker_fixture
	printf '%s\n' 'const k2=()=>{(0,g.Bn)(A.RA.statusWindow,d.qM.DidHide,{cursorScreenPoint:i.screen.getCursorScreenPoint()})};' >> "$FIX"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"'E DidHide cursor point' site(s), found 3"* ]]
	write_picker_fixture
	sed -i 's/,(0,g.Bn)(A.RA.statusWindow,d.qM.DidHide,{cursorScreenPoint:i.screen.getCursorScreenPoint()})})}),!0))/})}),!0))/' "$FIX"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"found 1"* ]]
	run grep -q 'WISPR_LINUX_PICKER_ANCHOR' "$FIX"
	[[ "$status" -ne 0 ]]
}

@test "picker-anchor: a forward whose payload is not the handler's parameter is not a site" {
	# Near miss: the log line and forward are there, but the handler forwards
	# a different value, so the point it sends did not come from the renderer.
	write_picker_fixture
	sed -i 's/d.qM.ShowAutoPolishPicker,e)}/d.qM.ShowAutoPolishPicker,{})}/' "$FIX"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"'A auto-polish picker' site(s), found 0"* ]]
	write_picker_fixture
	sed -i 's/d.qM.ShowLiveMeetingHover,e)/d.qM.ShowLiveMeetingHover,{})/' "$FIX"
	run bash "$PATCH_DIR/linux-status-picker-anchor.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *"'B live meeting hover' site(s), found 0"* ]]
}

# =============================================================================
# linux-main-shortcut-defaults.sh
# =============================================================================

# The shipped 1.6.897 shape, trimmed: webpack module 28889 defines the Windows
# chord map (`re`, ctrl+win+space Popo) and the macOS one (`Te`, fn+space  # codespell:ignore te
# Popo), selects between them with `r.H8?re:Te`, and reads `r.H8` at two more  # codespell:ignore te
# ternary sites (the display accessor and the modifier default). `lr.H8` in the same module is a DIFFERENT module-local (the
# left-boundary decoy from the patch's own audit) and module 95001 reads
# `r.H8` non-ternarily, which is outside the shortcuts module and must be
# left alone.
write_shortcut_fixture() {
	cat > "$FIX" <<'JS'
var lr={H8:!0};
({0:1,28889(e,t,n){"use strict";var r={H8:!1},y={Ptt:1,Popo:2,Lens:3,PasteLastText:4,CopyLastText:5,Dismiss:6},s={ctrl:1,win:2,space:3,alt:4,shift:5,z:6,x:7,esc:8,fn:9,cmd:10,c:11,v:12},O=e=>e.join("+");const te=O([s.ctrl,s.win]),re={[te]:y.Ptt,[O([s.ctrl,s.win,s.space])]:y.Popo,[O([s.ctrl,s.win,s.alt])]:y.Lens,[O([s.shift,s.alt,s.z])]:y.PasteLastText,[O([s.shift,s.alt,s.x])]:y.CopyLastText,[O([s.esc])]:y.Dismiss},Ce=O([s.fn]),Te={[Ce]:y.Ptt,[O([s.fn,s.space])]:y.Popo,[O([s.fn,s.ctrl])]:y.Lens,[O([s.cmd,s.ctrl,s.v])]:y.PasteLastText,[O([s.cmd,s.ctrl,s.c])]:y.CopyLastText,[O([s.esc])]:y.Dismiss},ae=O([s.alt]),Ne=O([s.cmd]),H=e=>{const t=r.H8?te:Ce;return e||t},Pe=r.H8?re:Te,Qe=r.H8?ae:Ne,Re=lr.H8?1:2;t.x=[H,Pe,Qe,Re]},95001(e,t,n){"use strict";var r={H8:!1};if(r.H8)t.q=1}});// codespell:ignore te,Te
JS
}

@test "shortcut-defaults: widens every r.H8 ternary in the shortcuts module, leaves the rest" {
	write_shortcut_fixture
	run bash "$PATCH_DIR/linux-main-shortcut-defaults.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ "$output" == *'widened at 3 chord-selection site(s)'* ]]
	# the marker sits on the first widened read, and the other two are widened too
	grep -qF '(r.H8||"linux"===process.platform)/*WISPR_LINUX_MAIN_SHORTCUT_DEFAULTS*/?te:Ce' "$FIX" # codespell:ignore te
	grep -qF 'Pe=(r.H8||"linux"===process.platform)?re:Te' "$FIX" # codespell:ignore te
	grep -qF 'Qe=(r.H8||"linux"===process.platform)?ae:Ne' "$FIX"
	[[ "$(grep -o '(r.H8||"linux"===process.platform)' "$FIX" | wc -l)" -eq 3 ]]
	[[ "$(grep -o 'WISPR_LINUX_MAIN_SHORTCUT_DEFAULTS' "$FIX" | wc -l)" -eq 1 ]]
	# the lr.H8 decoy and the neighbouring module's r.H8 are untouched
	grep -qF 'Re=lr.H8?1:2' "$FIX"
	grep -qF '95001(e,t,n){"use strict";var r={H8:!1};if(r.H8)t.q=1}' "$FIX"
	node_check "$FIX"
}

@test "shortcut-defaults: idempotent on second run" {
	write_shortcut_fixture
	bash "$PATCH_DIR/linux-main-shortcut-defaults.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-main-shortcut-defaults.sh" "$FIX"
}

@test "shortcut-defaults: bails non-zero when the chord maps are absent" {
	cat > "$FIX" <<'JS'
({0:1,28889(e,t,n){"use strict";var r={H8:!1};t.x=r.H8?1:2}});
JS
	run bash "$PATCH_DIR/linux-main-shortcut-defaults.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	! grep -q 'WISPR_LINUX_MAIN_SHORTCUT_DEFAULTS' "$FIX"
}

@test "shortcut-defaults: bails non-zero when a read in the module is not a ternary" {
	# Near miss: same maps and selector, plus one `if(r.H8)` inside the module.
	# That is the OS-API gate shape the patch must refuse to widen.
	write_shortcut_fixture
	sed -i 's/Re=lr\.H8?1:2;/Re=lr.H8?1:2;if(r.H8)t.w=1;/' "$FIX"
	grep -qF 'if(r.H8)t.w=1;t.x=' "$FIX"
	run bash "$PATCH_DIR/linux-main-shortcut-defaults.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'NOT ternary selections'* ]]
	! grep -q 'WISPR_LINUX_MAIN_SHORTCUT_DEFAULTS' "$FIX"
}

# =============================================================================
# helper-resolver.sh
# =============================================================================
#
# Fixtures are the shipped ternary with the template paths shortened. The
# inline shape is 1.6.897's (the ternary is a `const s=` in the spawn
# function, followed by the existsSync guard); the exported shape is
# 1.6.937's (the same ternary is the body of `const l=()=>`). The anchor is
# the ternary head, so both must patch to the same Linux case.

# Evaluate the patched fixture under node with process.platform forced to $1
# and process.resourcesPath set, then print what the resolver returns. The
# fixtures derive their isMac flag from process.platform so the forced value
# reaches the upstream arms. Callers guard on node being present.
resolver_result() {
	local platform="$1" expr="$2"
	node -e "
		Object.defineProperty(process,'platform',{value:'$platform'});
		process.resourcesPath='/res';
		$(cat "$FIX")
		console.log($expr);"
}

@test "helper-resolver: prepends the Linux case to the inline ternary (<=1.6.897)" {
	cat > "$FIX" <<'JS'
var a={app:{isPackaged:!0}},f={tD:"darwin"===process.platform},E={ty:{isHelperProcessRunningManually:!1}},S={ZI:"/r"},l=function(){return{info:function(){},error:function(){}}},d=function(){return{existsSync:function(){return!0}}};
const s=f.tD?E.ty.isHelperProcessRunningManually?(l().info("Running Dev Mac Helper service"),`${S.ZI}/swift-helper-app/DerivedData/Wispr Flow`):(l().info("Running packaged Mac Helper service"),`${S.ZI}/swift-helper-app-dist/Wispr Flow`):E.ty.isHelperProcessRunningManually||!a.app.isPackaged?(l().info("Running Dev Windows Helper service"),`${S.ZI}\\windows-helper-app\\Wispr Flow Helper.exe`):(l().info("Running packaged Windows Helper service"),`${S.ZI}\\Release\\Wispr Flow Helper.exe`);if(!d().existsSync(s))l().error("Helper service script path not found",{customAttributes:{serviceScriptPath:s}});
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'const s="linux"===process.platform/*WISPR_LINUX_HELPER_BRANCH*/?(l().info("Running packaged Linux Helper service"),require("path").join(process.resourcesPath,"Release","wispr-flow-linux-helper")):f.tD?E.ty.isHelperProcessRunningManually?(l().info("Running Dev Mac Helper service")' "$FIX"
	# the guard after the ternary is untouched
	grep -qF ';if(!d().existsSync(s))l().error("Helper service script path not found"' "$FIX"
	node_check "$FIX"
	# behaviour: linux takes the new arm, win32 still lands on the packaged
	# Windows path (the upstream arms are not rewritten)
	if command -v node >/dev/null; then
		[[ $(resolver_result linux s) == '/res/Release/wispr-flow-linux-helper' ]]
		[[ $(resolver_result win32 s) == '/r\Release\Wispr Flow Helper.exe' ]]
	fi
}

@test "helper-resolver: prepends the Linux case to the exported arrow resolver (>=1.6.937)" {
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:"darwin"===process.platform},a={ty:{isHelperProcessRunningManually:!1}},c={ZI:"/r"},s=function(){return{info:function(){}}};
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),`${c.ZI}/swift-helper-app/DerivedData/Wispr Flow`):(s().info("Running packaged Mac Helper service"),`${c.ZI}/swift-helper-app-dist/Wispr Flow`):a.ty.isHelperProcessRunningManually||!r.app.isPackaged?(s().info("Running Dev Windows Helper service"),`${c.ZI}\\windows-helper-app\\Wispr Flow Helper.exe`):(s().info("Running packaged Windows Helper service"),`${c.ZI}\\Release\\Wispr Flow Helper.exe`);
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'const l=()=>"linux"===process.platform/*WISPR_LINUX_HELPER_BRANCH*/?(s().info("Running packaged Linux Helper service"),require("path").join(process.resourcesPath,"Release","wispr-flow-linux-helper")):o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service")' "$FIX"
	node_check "$FIX"
	if command -v node >/dev/null; then
		[[ $(resolver_result linux 'l()') == '/res/Release/wispr-flow-linux-helper' ]]
		[[ $(resolver_result darwin 'l()') == '/r/swift-helper-app-dist/Wispr Flow' ]]
	fi
}

@test "helper-resolver: matches the log lines under any string delimiter" {
	# A bundler swap can re-emit every "literal" as a `literal` (the sibling
	# project lost four anchors that way). Both developer strings the anchor
	# keys on are backticked here; the patch must still find the one site.
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:!1},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info(`Running Dev Mac Helper service`),`m1`):(s().info(`Running packaged Mac Helper service`),`m2`):a.ty.isHelperProcessRunningManually||!r.app.isPackaged?(s().info(`Running Dev Windows Helper service`),`w1`):(s().info(`Running packaged Windows Helper service`),`w2`);
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'const l=()=>"linux"===process.platform/*WISPR_LINUX_HELPER_BRANCH*/?(s().info("Running packaged Linux Helper service"),require("path").join(process.resourcesPath,"Release","wispr-flow-linux-helper")):o.tD?a.ty.isHelperProcessRunningManually?(s().info(`Running Dev Mac Helper service`)' "$FIX"
	node_check "$FIX"
}

@test "helper-resolver: idempotent on second run" {
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:!1},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):(s().info("Running packaged Mac Helper service"),"m2"):a.ty.isHelperProcessRunningManually||!r.app.isPackaged?(s().info("Running Dev Windows Helper service"),"w1"):(s().info("Running packaged Windows Helper service"),"w2");
JS
	bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/helper-resolver.sh" "$FIX"
}

@test "helper-resolver: a bare Dev-Mac log line elsewhere is not a second site" {
	# Near-miss decoy: the developer string without the ternary head around
	# it. The count must stay one and the decoy must be left alone.
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:!1},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
function decoy(){s().info("Running Dev Mac Helper service");return"x"}
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):(s().info("Running packaged Mac Helper service"),"m2"):a.ty.isHelperProcessRunningManually||!r.app.isPackaged?(s().info("Running Dev Windows Helper service"),"w1"):(s().info("Running packaged Windows Helper service"),"w2");
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ $(grep -o 'WISPR_LINUX_HELPER_BRANCH' "$FIX" | wc -l) -eq 1 ]]
	grep -qF 'function decoy(){s().info("Running Dev Mac Helper service");return"x"}' "$FIX"
	grep -qF 'const l=()=>"linux"===process.platform/*WISPR_LINUX_HELPER_BRANCH*/' "$FIX"
}

@test "helper-resolver: bails when the ternary head is not unique" {
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:!1},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):"m2":"w";
const m=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):"m2":(s().info("Running packaged Windows Helper service"),"w2");
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'expected exactly 1 helper-resolver ternary head, found 2'* ]]
	run grep -q 'WISPR_LINUX_HELPER_BRANCH' "$FIX"
	[[ "$status" -ne 0 ]]
}

@test "helper-resolver: bails when the isMac test is a call, not a member (shape near-miss)" {
	# The anchor is bound to `a.b?c.d.isHelperProcessRunningManually?(`. A
	# re-emitted `(0,o.tD)()?` is one character away and must fail closed,
	# not patch a wrong site.
	cat > "$FIX" <<'JS'
var r={app:{isPackaged:!0}},o={tD:function(){return!1}},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
const l=()=>(0,o.tD)()?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):"m2":(s().info("Running packaged Windows Helper service"),"w2");
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'expected exactly 1 helper-resolver ternary head, found 0'* ]]
	run grep -q 'WISPR_LINUX_HELPER_BRANCH' "$FIX"
	[[ "$status" -ne 0 ]]
}

@test "helper-resolver: bails when the logger cannot be derived" {
	# No "Running packaged Windows Helper service" line: the logger symbol
	# has nothing to be read from, so the patch must not guess one.
	cat > "$FIX" <<'JS'
var o={tD:!1},a={ty:{isHelperProcessRunningManually:!1}},s=function(){return{info:function(){}}};
const l=()=>o.tD?a.ty.isHelperProcessRunningManually?(s().info("Running Dev Mac Helper service"),"m1"):"m2":"w2";
JS
	run bash "$PATCH_DIR/helper-resolver.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'could not uniquely derive logger symbol'* ]]
	run grep -q 'WISPR_LINUX_HELPER_BRANCH' "$FIX"
	[[ "$status" -ne 0 ]]
}

# =============================================================================
# linux-xdg-data-dir.sh
# =============================================================================

# The platform-consts module as shipped in 1.6.897 and 1.6.937 (identifiers
# from 1.6.937), plus the pre-rename "Flow" dir from its sibling module,
# made loadable: the interop getters return the real path and os modules so
# the patched joins can be evaluated, not just grepped.
_xdg_fixture() {
	cat > "$FIX" <<'JS'
var o=()=>require("path"),i=()=>require("os"),a=o,s=i,u="win32"===process.platform;
const m=u?o().join(i().homedir(),"AppData","Roaming","Wispr Flow","Logs"):o().join(i().homedir(),"Library","Logs","Wispr Flow"),f=(u?o().join(i().homedir(),"AppData","Roaming","Wispr Flow","session.json"):o().join(i().homedir(),"Library","Application Support","Wispr Flow","session.json"),u?o().join(process.env.APPDATA||"","Wispr Flow"):o().join(i().homedir(),"Library","Application Support","Wispr Flow"));
const l=u?a().join(process.env.APPDATA||"","Flow"):a().join(s().homedir(),"Library","Application Support","Flow");
module.exports={m,f,l};
JS
}

# Print the fixture's data, logs and Flow dirs, one per line, as node
# resolves them under the current HOME / XDG_CONFIG_HOME.
_xdg_eval() {
	node -e 'const r=require(process.argv[1]);console.log(r.f);console.log(r.m);console.log(r.l)' "$FIX"
}

@test "xdg-data-dir: wraps the data and logs joins, leaves session.json and Flow alone" {
	_xdg_fixture
	run bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF ':("linux"===process.platform/*WISPR_LINUX_XDG_DATA_DIR*/?o().join(process.env.XDG_CONFIG_HOME||o().join(i().homedir(),".config"),"Wispr Flow"):o().join(i().homedir(),"Library","Application Support","Wispr Flow")))' "$FIX"
	grep -qF ':("linux"===process.platform/*WISPR_LINUX_XDG_DATA_DIR*/?o().join(process.env.XDG_CONFIG_HOME||o().join(i().homedir(),".config"),"Wispr Flow","logs"):o().join(i().homedir(),"Library","Logs","Wispr Flow"))' "$FIX"
	[[ "$(grep -o 'WISPR_LINUX_XDG_DATA_DIR' "$FIX" | wc -l)" -eq 2 ]]
	grep -qF ':o().join(i().homedir(),"Library","Application Support","Wispr Flow","session.json"),u?' "$FIX"
	grep -qF ':a().join(s().homedir(),"Library","Application Support","Flow");' "$FIX"
	node_check "$FIX"
}

@test "xdg-data-dir: the patched dirs are the launcher's wispr_config_dir on Linux" {
	command -v node >/dev/null || skip 'node not installed'
	_xdg_fixture
	bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	local launcher="$SCRIPT_DIR/../scripts/launcher-common.sh" want
	export HOME="$TEST_TMP/home"

	export XDG_CONFIG_HOME="$TEST_TMP/cfg"
	want=$(bash -c 'source "$1"; wispr_config_dir' _ "$launcher")
	[[ $want == "$TEST_TMP/cfg/Wispr Flow" ]]
	run _xdg_eval
	[[ "$status" -eq 0 ]]
	[[ "${lines[0]}" == "$want" ]]
	[[ "${lines[1]}" == "$want/logs" ]]
	[[ "${lines[2]}" == "$HOME/Library/Application Support/Flow" ]]

	# empty counts as unset on both sides
	export XDG_CONFIG_HOME=''
	want=$(bash -c 'source "$1"; wispr_config_dir' _ "$launcher")
	[[ $want == "$HOME/.config/Wispr Flow" ]]
	run _xdg_eval
	[[ "${lines[0]}" == "$want" ]]
	[[ "${lines[1]}" == "$want/logs" ]]
}

@test "xdg-data-dir: the unpatched module puts both dirs under ~/Library (the bug)" {
	command -v node >/dev/null || skip 'node not installed'
	_xdg_fixture
	export HOME="$TEST_TMP/home" XDG_CONFIG_HOME="$TEST_TMP/cfg"
	run _xdg_eval
	[[ "${lines[0]}" == "$HOME/Library/Application Support/Wispr Flow" ]]
	[[ "${lines[1]}" == "$HOME/Library/Logs/Wispr Flow" ]]
}

@test "xdg-data-dir: matches any string delimiter and the (0,x.join) callee shape" {
	cat > "$FIX" <<'JS'
var o={join:(...a)=>a.join("/")},i={homedir:()=>"/h"},u=!1;
const m=u?"":(0,o.join)((0,i.homedir)(),`Library`,`Logs`,`Wispr Flow`),f=u?"":(0,o.join)((0,i.homedir)(),'Library','Application Support','Wispr Flow');
JS
	run bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	grep -qF 'u?"":("linux"===process.platform/*WISPR_LINUX_XDG_DATA_DIR*/?(0,o.join)(process.env.XDG_CONFIG_HOME||(0,o.join)((0,i.homedir)(),".config"),"Wispr Flow","logs"):(0,o.join)((0,i.homedir)(),`Library`,`Logs`,`Wispr Flow`))' "$FIX"
	grep -qF "u?\"\":(\"linux\"===process.platform/*WISPR_LINUX_XDG_DATA_DIR*/?(0,o.join)(process.env.XDG_CONFIG_HOME||(0,o.join)((0,i.homedir)(),\".config\"),\"Wispr Flow\"):(0,o.join)((0,i.homedir)(),'Library','Application Support','Wispr Flow'))" "$FIX"
	node_check "$FIX"
}

@test "xdg-data-dir: idempotent on second run" {
	_xdg_fixture
	bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
}

@test "xdg-data-dir: the session.json and Flow joins alone are not a data dir (near miss)" {
	# One argument past the anchor, and one literal short of it: neither may
	# stand in for the data-dir join.
	cat > "$FIX" <<'JS'
var o=()=>require("path"),i=()=>require("os"),u=!1;
const m=u?"":o().join(i().homedir(),"Library","Logs","Wispr Flow"),f=u?"":o().join(i().homedir(),"Library","Application Support","Wispr Flow","session.json"),l=u?"":o().join(i().homedir(),"Library","Application Support","Flow");
JS
	cp "$FIX" "$TEST_TMP/before.js"
	run bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'app data join, found 0'* ]]
	cmp -s "$FIX" "$TEST_TMP/before.js"
}

@test "xdg-data-dir: bails when the logs join is missing, and writes nothing" {
	cat > "$FIX" <<'JS'
var o=()=>require("path"),i=()=>require("os"),u=!1;
const f=u?"":o().join(i().homedir(),"Library","Application Support","Wispr Flow");
JS
	cp "$FIX" "$TEST_TMP/before.js"
	run bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'logs join, found 0'* ]]
	cmp -s "$FIX" "$TEST_TMP/before.js"
}

@test "xdg-data-dir: bails when the data-dir join is not unique" {
	cat > "$FIX" <<'JS'
var o=()=>require("path"),i=()=>require("os"),u=!1;
const m=u?"":o().join(i().homedir(),"Library","Logs","Wispr Flow"),f=u?"":o().join(i().homedir(),"Library","Application Support","Wispr Flow"),g=o().join(i().homedir(),"Library","Application Support","Wispr Flow");
JS
	run bash "$PATCH_DIR/linux-xdg-data-dir.sh" "$FIX"
	[[ "$status" -ne 0 ]]
	[[ "$output" == *'app data join, found 2'* ]]
	run grep -q 'WISPR_LINUX_XDG_DATA_DIR' "$FIX"
	[[ "$status" -ne 0 ]]
}

# =============================================================================
# linux-autostart.sh (+ linux-autostart.js)
# =============================================================================

# A bundle whose only job is to hand back electron's app after the shim ran,
# and a stand-in electron module whose own getter returns what stock
# Electron does on Linux (plus a field the shim must pass through).
_as_setup() {
	command -v node >/dev/null || skip 'node not installed'
	mkdir -p "$TEST_TMP/nm/electron" "$TEST_TMP/home"
	cat > "$TEST_TMP/nm/electron/index.js" <<'JS'
module.exports={app:{getLoginItemSettings(){return{openAtLogin:false,wasOpenedAtLogin:false,launchItems:["stock"]}},setLoginItemSettings(){}}};
JS
	printf '%s\n' '/*! For license information please see index.js.LICENSE.txt */' \
		'module.exports=require("electron").app;' > "$FIX"
	export NODE_PATH="$TEST_TMP/nm" HOME="$TEST_TMP/home"
	export XDG_CONFIG_HOME="$TEST_TMP/cfg"
	unset APPIMAGE APPDIR
	ENTRY="$XDG_CONFIG_HOME/autostart/wispr-flow.desktop"
	bash "$PATCH_DIR/linux-autostart.sh" "$FIX" >/dev/null
}

# _as_trust_appimage <path>: the AppImage runtime's env as this Electron
# (node, in the tests) sees it when it runs from inside the mount.
_as_trust_appimage() {
	export APPIMAGE="$1"
	APPDIR="$(dirname "$(node -p 'require("fs").realpathSync(process.execPath)')")"
	export APPDIR
}

# _as_node <js> [argv...]: load the patched bundle as `app` in a fresh
# process (so once-per-launch state starts clean) and run <js>.
_as_node() {
	local js="$1"
	shift
	node -e "const app=require(process.env.FIX);$js" -- "$@"
}

@test "autostart: injects the shim after the license banner, once" {
	printf '%s\n' '/*! For license information please see index.js.LICENSE.txt */' \
		'!function(){var e=1}();' > "$FIX"
	run bash "$PATCH_DIR/linux-autostart.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ "$(head -1 "$FIX")" == '/*! For license information please see index.js.LICENSE.txt */' ]]
	[[ "$(sed -n 2p "$FIX")" == '/*WISPR_LINUX_AUTOSTART*/' ]]
	[[ "$(tail -1 "$FIX")" == '!function(){var e=1}();' ]]
	[[ "$(grep -c 'WISPR_LINUX_AUTOSTART' "$FIX")" -eq 1 ]]
	node_check "$FIX"
}

@test "autostart: injects at byte 0 when there is no banner" {
	printf '%s\n' '!function(){var e=1}();' > "$FIX"
	run bash "$PATCH_DIR/linux-autostart.sh" "$FIX"
	[[ "$status" -eq 0 ]]
	[[ "$(head -1 "$FIX")" == '/*WISPR_LINUX_AUTOSTART*/' ]]
	node_check "$FIX"
}

@test "autostart: idempotent on second run" {
	printf '%s\n' '/*! banner */' '!function(){}();' > "$FIX"
	bash "$PATCH_DIR/linux-autostart.sh" "$FIX"
	assert_idempotent "$PATCH_DIR/linux-autostart.sh" "$FIX"
}

@test "autostart: the toggle writes and removes the entry" {
	_as_setup
	_as_node 'app.setLoginItemSettings({openAtLogin:true})'
	[[ -f $ENTRY ]]
	grep -qx 'Exec=wispr-flow --hidden' "$ENTRY"
	grep -qx 'TryExec=wispr-flow' "$ENTRY"
	grep -qx 'X-Wispr-Flow-Linux-Autostart=true' "$ENTRY"
	grep -qx 'X-GNOME-Autostart-enabled=true' "$ENTRY"
	_as_node 'app.setLoginItemSettings({openAtLogin:false})'
	[[ ! -e $ENTRY ]]
}

@test "autostart: the getter is Electron's, with wasOpenedAtLogin from --hidden" {
	_as_setup
	run _as_node 'const s=app.getLoginItemSettings();console.log(s.wasOpenedAtLogin,s.openAtLogin,s.launchItems[0])'
	[[ "$output" == 'false false stock' ]]
	run _as_node 'console.log(app.getLoginItemSettings().wasOpenedAtLogin)' --hidden
	[[ "$output" == 'true' ]]
}

@test "autostart: an AppImage path is quoted per the Desktop Entry spec" {
	_as_setup
	_as_trust_appimage '/opt/My Apps/a"b$c%d\e.AppImage'
	_as_node 'app.setLoginItemSettings({openAtLogin:true})'
	grep -qxF 'Exec="/opt/My Apps/a\\"b\\$c%%d\\\\e.AppImage" --hidden' "$ENTRY"
	grep -qxF 'TryExec=/opt/My Apps/a"b$c%d\\e.AppImage' "$ENTRY"
}

@test "autostart: APPIMAGE leaked from another AppImage is not trusted" {
	_as_setup
	export APPIMAGE='/home/u/Apps/Other.AppImage'
	_as_node 'app.setLoginItemSettings({openAtLogin:true})'
	grep -qx 'Exec=wispr-flow --hidden' "$ENTRY"
	# the other AppImage's APPDIR leaks too, and this Electron is not in it
	mkdir -p "$TEST_TMP/other-mount"
	export APPDIR="$TEST_TMP/other-mount"
	_as_node 'app.setLoginItemSettings({openAtLogin:true})'
	grep -qx 'Exec=wispr-flow --hidden' "$ENTRY"
}

@test "autostart: repairs a gone TryExec= target, keeps the user's disable" {
	_as_setup
	mkdir -p "${ENTRY%/*}"
	printf '%s\n' '[Desktop Entry]' 'Exec="/old/wispr.AppImage" --hidden' \
		'TryExec=/old/wispr.AppImage' 'X-GNOME-Autostart-enabled=false' \
		'X-Wispr-Flow-Linux-Autostart=true' > "$ENTRY"
	_as_trust_appimage '/new/wispr.AppImage'
	_as_node 'app.getLoginItemSettings()'
	grep -qxF 'Exec="/new/wispr.AppImage" --hidden' "$ENTRY"
	grep -qxF 'TryExec=/new/wispr.AppImage' "$ENTRY"
	grep -qx 'X-GNOME-Autostart-enabled=false' "$ENTRY"
	[[ "$(grep -c '^Exec=' "$ENTRY")" -eq 1 ]]
	[[ "$(grep -c '^TryExec=' "$ENTRY")" -eq 1 ]]
}

@test "autostart: a TryExec= target that exists is left alone" {
	_as_setup
	# a PATH of its own, so an installed wispr-flow cannot answer for it
	mkdir -p "${ENTRY%/*}" "$TEST_TMP/bin"
	ln -s "$(command -v node)" "$TEST_TMP/bin/node"
	printf '#!/bin/sh\n' > "$TEST_TMP/bin/wispr-flow"
	chmod +x "$TEST_TMP/bin/wispr-flow"
	printf '%s\n' '[Desktop Entry]' 'Exec=wispr-flow --hidden' \
		'TryExec=wispr-flow' 'X-Wispr-Flow-Linux-Autostart=true' > "$ENTRY"
	cp "$ENTRY" "$TEST_TMP/before"
	_as_trust_appimage '/opt/wispr.AppImage'
	PATH="$TEST_TMP/bin" _as_node 'app.getLoginItemSettings()'
	cmp -s "$ENTRY" "$TEST_TMP/before"
	# near miss: with the deb gone from PATH, the AppImage takes it over
	rm "$TEST_TMP/bin/wispr-flow"
	PATH="$TEST_TMP/bin" _as_node 'app.getLoginItemSettings()'
	grep -qxF 'Exec="/opt/wispr.AppImage" --hidden' "$ENTRY"
}

@test "autostart: leaves an entry it did not write alone" {
	_as_setup
	mkdir -p "${ENTRY%/*}"
	printf '%s\n' '[Desktop Entry]' 'Exec=/usr/local/bin/my-wispr' > "$ENTRY"
	cp "$ENTRY" "$TEST_TMP/before"
	_as_node 'app.getLoginItemSettings()'
	cmp -s "$ENTRY" "$TEST_TMP/before"
	_as_node 'app.setLoginItemSettings({openAtLogin:true})'
	cmp -s "$ENTRY" "$TEST_TMP/before"
	_as_node 'app.setLoginItemSettings({openAtLogin:false})'
	cmp -s "$ENTRY" "$TEST_TMP/before"
}

@test "autostart: an existing profile with the preference on gets no entry" {
	_as_setup
	mkdir -p "$XDG_CONFIG_HOME/Wispr Flow"
	printf '{"prefs":{"user":{"openAtLogin":true}}}' \
		> "$XDG_CONFIG_HOME/Wispr Flow/config.json"
	_as_node 'app.getLoginItemSettings()'
	[[ ! -e $ENTRY ]]
	[[ -z "$(ls -A "$XDG_CONFIG_HOME/Wispr Flow" | grep -v '^config.json$')" ]]
}

@test "autostart: loading the bundle writes nothing until the getter runs" {
	_as_setup
	mkdir -p "${ENTRY%/*}"
	printf '%s\n' '[Desktop Entry]' 'Exec="/old/wispr.AppImage" --hidden' \
		'TryExec=/old/wispr.AppImage' 'X-Wispr-Flow-Linux-Autostart=true' \
		> "$ENTRY"
	cp "$ENTRY" "$TEST_TMP/before"
	_as_trust_appimage '/new/wispr.AppImage'
	# a second instance exits before the Hub launch decision calls the getter
	_as_node 'app.setLoginItemSettings'
	cmp -s "$ENTRY" "$TEST_TMP/before"
}

@test "autostart: off Linux the stock methods are left in place" {
	_as_setup
	run node -e 'Object.defineProperty(process,"platform",{value:"darwin"});const app=require(process.env.FIX);app.setLoginItemSettings({openAtLogin:true});console.log(JSON.stringify(app.getLoginItemSettings()))'
	[[ "$output" == '{"openAtLogin":false,"wasOpenedAtLogin":false,"launchItems":["stock"]}' ]]
	[[ ! -e $ENTRY ]]
}

# =============================================================================
# linux-status-compact.sh
# =============================================================================

# The ordinary caller and the full/compact visibility latch as shipped in
# 1.6.1689, with stubbed dependencies and $-bearing identifiers.
status_compact_main() {
	cat <<'JS'
let phase="idle", $idle=null, generation=4, requests=0;
const w={R0:{Idle:"idle"}}, H={jL:{getState:()=>({meetingRecorder:{currentMeeting:{phase}}})}};
const Q={RA:{dockInfo:{},statusWindow:{webContents:{}}}}, v={tD:false,H8:false};
const resolveEdge=({meetingHoldsBar})=>"bottom";
const p={R1:614,yM:512,Du:{width:490,height:1144},s2:(e,t,n,r,s,o=320,a={},l=440)=>{const{x:d,y:p,width:h,height:m}=e.workArea;if("left"===n)return{x:d,y:p,width:a.width,height:m};return{x:d+(h-l)/2,y:p+m-o,width:l,height:o}}};
const re=()=>Q.RA.statusWindow, Ze=()=>v.tD&&$idle===re();
const De=()=>resolveEdge({configuredEdge:"bottom",meetingHoldsBar:H.jL.getState().meetingRecorder.currentMeeting.phase!==w.R0.Idle}),$xe=e=>(0,p.s2)(e,Q.RA.dockInfo,De(),v.tD,v.H8,p.R1,p.Du,p.yM);
const it=e=>Ze()?(0,p.s2)(e,Q.RA.dockInfo,De(),v.tD,v.H8,72,{},120):$xe(e);
const display={workArea:{x:0,y:0,width:1920,height:1040}};
let latest, handler;
const ct=()=>{latest=it(display)}, S={EB:{ContentVisibilityChanged:"visibility",RequestContentVisibilityReport:"request"}}, L={Qt:(name,async,fn)=>{handler=fn},Bn:()=>{requests++}};
(0,L.Qt)(S.EB.ContentVisibilityChanged,!1,(e,t)=>{const n=re();if(!v.tD||!n||e!==n.webContents||!(e=>"object"==typeof e&&null!==e&&"boolean"==typeof e.needsFullWindow&&"number"==typeof e.generation)(t))return;const{needsFullWindow:r,generation:i}=t;if(!r&&i!==generation)return void(0,L.Bn)(n,S.EB.RequestContentVisibilityReport,{generation});const s=Ze();$idle=r?null:n,s!==Ze()&&ct()});
module.exports={box:()=>it(display), latest:()=>latest, phase:value=>{phase=value}, mac:()=>{v.tD=true}, requests:()=>requests, report:(full,gen=4,sender=re().webContents)=>handler(sender,{needsFullWindow:full,generation:gen})};
JS
}

@test "status-compact: only an idle report shrinks Linux bounds, never during a meeting" {
	command -v node >/dev/null || skip 'node not installed'
	status_compact_main > "$FIX"
	bash "$PATCH_DIR/linux-status-compact.sh" "$FIX"
	node - "$FIX" <<'JS'
const assert = require("node:assert/strict");
const status = require(process.argv[2]);
const full = {x:704,y:426,width:512,height:614};
const compact = {x:860,y:930,width:200,height:110};
assert.deepEqual(status.box(), full);
status.report(false, 4, {});
assert.equal(status.latest(), undefined);
status.report(false, 3);
assert.equal(status.requests(), 1);
assert.deepEqual(status.box(), full);
status.report(false);
assert.deepEqual(status.latest(), compact);
status.phase("recording");
assert.deepEqual(status.box(), full);
status.phase("idle");
assert.deepEqual(status.box(), compact);
status.report(true);
assert.deepEqual(status.latest(), full);
Object.defineProperty(process, "platform", {value:"win32"});
status.report(false);
assert.deepEqual(status.box(), full);
Object.defineProperty(process, "platform", {value:"darwin"});
status.mac();
status.report(false);
assert.deepEqual(status.box(), {x:900,y:968,width:120,height:72});
status.report(true);
assert.deepEqual(status.box(), full);
JS
	assert_idempotent "$PATCH_DIR/linux-status-compact.sh" "$FIX"
}

@test "status-compact: rejects a bottom box whose width differs from the centring value" {
	status_compact_main | sed 's/width:l,height:o/width:a.width,height:o/' > "$FIX"
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-status-compact.sh" "$FIX"
	[[ $status -ne 0 ]]
	[[ $output == *'expected 1 bottom status-bounds anchor, found 0'* ]]
	cmp -s "$FIX" "$FIX.before"
}

@test "status-compact: rejects duplicate bounds anchors" {
	{ status_compact_main; status_compact_main; } > "$FIX"
	run bash "$PATCH_DIR/linux-status-compact.sh" "$FIX"
	[[ $status -ne 0 ]]
	[[ $output == *'expected 1 bottom status-bounds anchor, found 2'* ]]
}

@test "status-compact: renderer reports and observes on Linux even with feature flag off" {
	command -v node >/dev/null || skip 'node not installed'
	cat > "$FIX" <<'JS'
module.exports=(os,hydrated,flag,mac)=>{global.window={electron:{platform:{os}}};let hits=[];const Po={tD:mac},full=true,root={};((e,t,o,n)=>{const report=()=>{if(e)hits.push("Failed to report status window content visibility")};const send=()=>{if(!Po.tD||!t)return;hits.push(e)};const observe=()=>{const e=o;if(!Po.tD||!t||!e)return;hits.push("observing")};send();observe()})(full,hydrated&&flag,root,()=>({barNeedsFullWindow:true}));return hits};
JS
	bash "$PATCH_DIR/linux-status-compact.sh" "$FIX" renderer
	node - "$FIX" <<'JS'
const assert = require("node:assert/strict");
const run = require(process.argv[2]);
assert.deepEqual(run("linux",true,false,false),[true,"observing"]);
assert.deepEqual(run("linux",false,true,false),[]);
assert.deepEqual(run("darwin",true,true,true),[true,"observing"]);
assert.deepEqual(run("darwin",true,false,true),[]);
assert.deepEqual(run("win32",true,true,false),[]);
JS
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-status-compact.sh" "$FIX" renderer
	[[ $status -eq 0 && $output == *'Already patched'* ]]
	cmp -s "$FIX" "$FIX.before"
}

# =============================================================================
# linux-cursor-kwin.sh
# =============================================================================

kwin_cursor_bundle() {
	cat <<'JS'
!function(){try{var $e={};false&&($e._sentryDebugIdIdentifier="sentry-dbid-decoy")}catch($err){}}();
!function(){try{var $e={};true&&($e._sentryDebugIdIdentifier='sentry-dbid-1a2b')}catch($err){}}(),(()=>{throw new Error("Extract probe before running")})();
JS
}

@test "cursor-kwin: inserts once after Sentry and leaves the webpack body intact" {
	kwin_cursor_bundle > "$FIX"
	bash "$PATCH_DIR/linux-cursor-kwin.sh" "$FIX"
	[[ $(grep -cF '/*WISPR_LINUX_CURSOR_KWIN*/' "$FIX") -eq 1 ]]
	grep -qF "'sentry-dbid-1a2b')}catch(\$err){}}();" "$FIX"
	grep -qF '(()=>{throw new Error("Extract probe before running")})();' "$FIX"
	assert_idempotent "$PATCH_DIR/linux-cursor-kwin.sh" "$FIX"
}

@test "cursor-kwin: rejects a near-miss or duplicate preamble without writing" {
	kwin_cursor_bundle | sed '$d' > "$FIX"
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-cursor-kwin.sh" "$FIX"
	[[ $status -ne 0 && $output == *'expected 1 Sentry-to-webpack anchor, found 0'* ]]
	cmp -s "$FIX" "$FIX.before"
	{ kwin_cursor_bundle; kwin_cursor_bundle; } > "$FIX"
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-cursor-kwin.sh" "$FIX"
	[[ $status -ne 0 && $output == *'expected 1 Sentry-to-webpack anchor, found 2'* ]]
	cmp -s "$FIX" "$FIX.before"
}

@test "cursor-kwin: follows active outputs, preserves real points and falls back safely" {
	local node
	node=$(command -v node) || skip 'node not installed'
	kwin_cursor_bundle > "$FIX"
	bash "$PATCH_DIR/linux-cursor-kwin.sh" "$FIX"
	sed -n '/^\/\*WISPR_LINUX_CURSOR_KWIN\*\//,/END_KWIN_CURSOR/p' "$FIX" \
		> "$TEST_TMP/cursor.js"
	mkdir -p "$TEST_TMP/bin" "$TEST_TMP/node_modules/electron"
	cat > "$TEST_TMP/node_modules/electron/index.js" <<'JS'
const {EventEmitter} = require("node:events");
const screen = new EventEmitter();
screen.point = {x:862,y:1079};
screen.getCursorScreenPoint = function () { return screen.point; };
screen.displays = [{bounds:{x:1920,y:0,width:1920,height:1080}},
                   {bounds:{x:0,y:0,width:1920,height:1080}}];
screen.getAllDisplays = () => screen.displays;
exports.screen = screen;
exports.app = {whenReady: () => Promise.resolve()};
JS
	cat > "$TEST_TMP/bin/busctl" <<'SH'
#!/bin/sh
case "$*" in
	'--user call org.kde.KWin /KWin org.kde.KWin activeOutputName')
		read -r output < "$TEST_TMP/active"
		[ "$output" != fail ] || exit 1
		printf 's "%s"\n' "$output"
		;;
	'--user --json=short call org.kde.KWin /KWin org.kde.KWin supportInformation')
		printf '%s\n' '{"type":"s","data":["Number of Screens: 2\n\nScreen 0:\n---------\nName: eDP-1\nEnabled: 1\nGeometry: 1920,0,1920x1080\n\nScreen 1:\n---------\nName: HDMI-A-5\nEnabled: 1\nGeometry: 0,0,1920x1080\n"]}'
		;;
	*) exit 2 ;;
esac
SH
	cat > "$TEST_TMP/bin/kscreen-doctor" <<'SH'
#!/bin/sh
[ "$*" = -j ] || exit 2
printf '.\n' >> "$TEST_TMP/geometry-calls"
read -r width < "$TEST_TMP/width"
printf '{"outputs":[{"enabled":true,"name":"HDMI-A-5","pos":{"x":0,"y":0},"size":{"width":1920,"height":1080},"scale":1},{"enabled":true,"name":"eDP-1","pos":{"x":1920,"y":0},"size":{"width":%s,"height":1080},"scale":1}]}\n' "$width"
SH
	chmod +x "$TEST_TMP/bin/busctl" "$TEST_TMP/bin/kscreen-doctor"
	cat > "$TEST_TMP/probe.js" <<'JS'
const assert = require("node:assert/strict");
const fs = require("node:fs");
const {setTimeout: delay} = require("node:timers/promises");
const {screen} = require("electron");
const raw = screen.getCursorScreenPoint;
const warnings = [];
console.warn = msg => warnings.push(msg);
const save = (file, value) => fs.writeFileSync(`${__dirname}/${file}`, `${value}\n`);
const point = (x,y) => ({x,y});
async function until(check) {
  for (let i=0; i<200; i++) {
    if (check()) return;
    await delay(15);
  }
  assert.fail(`Timed out; last point ${JSON.stringify(screen.getCursorScreenPoint())}`);
}
const active = output => save("active", output);
const at = x => until(() => screen.getCursorScreenPoint().x === x);
async function check(mode) {
  active("eDP-1");
  save("width", 1920);
  require("./cursor.js");
  if (mode === "off" || mode === "no-busctl") {
    await delay(mode === "off" ? 20 : 600);
    assert.equal(screen.getCursorScreenPoint, raw);
    assert.equal(screen.getCursorScreenPoint(), screen.point);
    assert.equal(warnings.length, mode === "off" ? 0 : 1);
    return;
  }
  await at(2880);
  assert.deepEqual(screen.getCursorScreenPoint(), point(2880,540));
  screen.point = point(2100,100);
  assert.equal(screen.getCursorScreenPoint(), screen.point);
  active("HDMI-A-5");
  await at(960);
  assert.deepEqual(screen.getCursorScreenPoint(), point(960,540));
  active("eDP-1");
  await at(2100);
  screen.point = point(862,1079);
  if (mode === "fallback") {
    screen.displays = screen.displays.slice(0,1);
    screen.emit("display-removed");
    await until(() => warnings.length === 1);
    assert.equal(screen.getCursorScreenPoint(), screen.point);
  } else {
    assert.equal(fs.readFileSync(`${__dirname}/geometry-calls`,"utf8"), ".\n");
    save("width", 1600);
    screen.emit("display-metrics-changed");
    await at(2720);
    active("fail");
    await at(862);
    assert.equal(warnings.length, 1);
  }
}
check(process.argv[2]).catch(error => { console.error(error); process.exitCode=1; });
JS
	run env PATH="$TEST_TMP/bin" XDG_CURRENT_DESKTOP='KDE:Plasma' \
		WAYLAND_DISPLAY=wayland-1 "$node" "$TEST_TMP/probe.js" normal
	[[ $status -eq 0 ]] || { printf '%s\n' "$output"; return 1; }
	rm "$TEST_TMP/bin/kscreen-doctor"
	run env PATH="$TEST_TMP/bin" XDG_CURRENT_DESKTOP=KDE WAYLAND_DISPLAY=wayland-1 \
		"$node" "$TEST_TMP/probe.js" fallback
	[[ $status -eq 0 ]] || { printf '%s\n' "$output"; return 1; }
	rm "$TEST_TMP/bin/busctl"
	PATH="$TEST_TMP/bin" XDG_CURRENT_DESKTOP=KDE WAYLAND_DISPLAY=wayland-1 \
		"$node" "$TEST_TMP/probe.js" no-busctl
	PATH="$TEST_TMP/bin" XDG_CURRENT_DESKTOP=GNOME WAYLAND_DISPLAY=wayland-1 \
		"$node" "$TEST_TMP/probe.js" off
	PATH="$TEST_TMP/bin" XDG_CURRENT_DESKTOP=KDE WAYLAND_DISPLAY= \
		"$node" "$TEST_TMP/probe.js" off
}

# =============================================================================
# linux-dock-kwin.sh
# =============================================================================

kwin_dock_handler() {
	cat <<'JS'
["DockInfoUpdate",$event=>{const $update=$event.DockInfoUpdate;if(!$update)throw new Error("DockInfoUpdate is undefined");const $prev=$v.$RA.dockInfo;return $v.$RA.dockInfo=$update.payload,(0,$a.isEqual)($prev.autoHideDock,$update.payload.autoHideDock)||(0,$M.$wR)(),$prev.isVisible!==$update.payload.isVisible&&(0,$M.$wK)().catch(e=>{i().warn("Dock visibility relayout failed",{customAttributes:{error:String(e)}})}),$ack($event.uuid)}]
JS
}

@test "dock-kwin: patches once at handler and preserves original entry" {
	local handler decoy
	handler=$(kwin_dock_handler)
	decoy=${handler//'.uuid'/'.requestId'}
	printf 'new Map([%s,\n%s]);\n' "$decoy" "$handler" > "$FIX"
	bash "$PATCH_DIR/linux-dock-kwin.sh" "$FIX"
	[[ $(grep -cF '/*WISPR_LINUX_DOCK_KWIN*/' "$FIX") -eq 1 ]]
	grep -qF -- "$handler" "$FIX"
	grep -qF -- "$decoy" "$FIX"
	grep -qF '() => [$v.$RA, (0,$a.isEqual), (0,$M.$wR), (0,$M.$wK)]' "$FIX"
	assert_idempotent "$PATCH_DIR/linux-dock-kwin.sh" "$FIX"
}

@test "dock-kwin: rejects near-miss and duplicate handlers without writing" {
	local handler
	handler=$(kwin_dock_handler)
	printf 'new Map([%s]);\n' "${handler//'.uuid'/'.requestId'}" > "$FIX"
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-dock-kwin.sh" "$FIX"
	[[ $status -ne 0 && $output == *'expected 1 DockInfoUpdate handler, found 0'* ]]
	cmp -s "$FIX" "$FIX.before"
	printf 'new Map([%s,%s]);\n' "$handler" "$handler" > "$FIX"
	cp "$FIX" "$FIX.before"
	run bash "$PATCH_DIR/linux-dock-kwin.sh" "$FIX"
	[[ $status -ne 0 && $output == *'expected 1 DockInfoUpdate handler, found 2'* ]]
	cmp -s "$FIX" "$FIX.before"
}

@test "dock-kwin: tracks bottom docks, gates transport and cleans up" {
	local node mode path desktop wayland stale live
	node=$(command -v node) || skip 'node not installed'
	printf 'new Map([%s]);\n' "$(kwin_dock_handler)" > "$FIX"
	bash "$PATCH_DIR/linux-dock-kwin.sh" "$FIX"
	sed -n '/^\/\*WISPR_LINUX_DOCK_KWIN\*\//,/END_KWIN_DOCK/p' "$FIX" \
		> "$TEST_TMP/dock.js"
	mkdir -p "$TEST_TMP/bin" "$TEST_TMP/node_modules/electron"
	ln -s "$(command -v rm)" "$(command -v rmdir)" "$TEST_TMP/bin/"
	cat > "$TEST_TMP/node_modules/electron/index.js" <<'JS'
const {EventEmitter} = require("node:events");
exports.app = Object.assign(new EventEmitter(), {whenReady: async () => {}});
JS
	cat > "$TEST_TMP/bin/busctl" <<'SH'
#!/bin/sh
exec "$TEST_NODE" "$TEST_TMP/busctl.js" "$@"
SH
	chmod +x "$TEST_TMP/bin/busctl"
	cat > "$TEST_TMP/busctl.js" <<'JS'
const fs = require("node:fs");
const vm = require("node:vm");
const path = name => `${process.env.XDG_RUNTIME_DIR}/${name}`;
const save = (name, value) => fs.writeFileSync(path(name), String(value));
const read = name => fs.existsSync(path(name)) && fs.readFileSync(path(name), "utf8");
const args = process.argv.slice(2);
const at = name => args.indexOf(name) + 1;
if (args.includes("NameHasOwner")) {
  const name = args.at(-1);
  if (name === "org.kde.KWin") console.log('{"type":"b","data":[true]}');
  else save("ready", name);
} else if (args.includes("loadScript")) {
  save("loading", JSON.stringify(args.slice(-2)));
  console.log("i 42");
} else if (args.includes("unloadScript")) {
  fs.appendFileSync(path("unloads"), args.at(-1) + "\n");
  console.log("b true");
} else if (args.at(-1) === "run" && args.includes("/Scripting/Script42")) {
  save("running", "yes");
} else if (args.at(-1) === "monitor") {
  const assert = require("node:assert/strict");
  save("monitorPid", process.pid);
  const emit = value => console.log(JSON.stringify({member:"NameHasOwner",
    payload:{type:"s",data:[value]}}));
  const signal = () => ({connect(fn) { this.fn = fn; }, fire() { this.fn?.(); }});
  const a = {name:"A",geometry:{x:-1920,y:0,width:1920,height:1080}};
  const b = {name:"B",geometry:{x:0,y:0,width:1920,height:1080}};
  const window = (output,x,y) => ({dock:true,output,hidden:false,minimized:false,
    frameGeometry:{x,y,width:639,height:72},hiddenChanged:signal(),
    minimizedChanged:signal(),frameGeometryChanged:signal(),outputChanged:signal()});
  const left = window(a,-1280.5,1008), right = window(b,640.5,1008);
  const side = window(a,-1920,0);
  side.frameGeometry = {x:-1920,y:0,width:48,height:1080};
  const workspace = {windowList:() => [window(a,-1280.5,0),side,left,right],activeScreen:a,
    cursorPosChanged:signal(),windowAdded:signal(),windowRemoved:signal(),
    screensChanged:signal(),windowActivated:signal()};
  let ready, started, last, event;
  setInterval(() => {
    if (!ready && (ready = read("ready"))) {
      assert(args.some(arg => arg.includes(`arg0='${ready}'`)));
      emit(ready);
    }
    if (!started && ready && read("running")) {
      const [file] = JSON.parse(read("loading"));
      vm.runInNewContext(fs.readFileSync(file,"utf8"), {workspace,
        QTimer:class { timeout = signal(); start() { this.timeout.fire(); } },
        callDBus(service, path, iface, method, payload) {
          assert.equal(service,"org.freedesktop.DBus");
          assert.equal(path,"/org/freedesktop/DBus");
          assert.equal(iface,service);
          assert.equal(method,"NameHasOwner");
          assert(args.some(arg => arg.includes("sender='org.kde.KWin'") &&
            arg.includes(`arg0namespace='${ready.replace(/\.Ready$/, "")}'`)));
          emit(last = payload);
        }});
      started = true;
    }
    const next = read("event");
    if (!started || !next || next === event) return;
    event = next;
    if (event === "hide") { left.hidden = true; left.hiddenChanged.fire(); }
    if (event === "flip") { workspace.activeScreen = b; workspace.cursorPosChanged.fire(); }
    if (event === "repeat") { emit(last); emit(last.replace(/\d+$/, "0")); save("repeated", "yes"); }
    if (event === "disconnect") process.exit(0);
  }, 10);
} else process.exit(2);
JS
	cat > "$TEST_TMP/probe.js" <<'JS'
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const {isDeepStrictEqual} = require("node:util");
const {setTimeout: delay} = require("node:timers/promises");
const {app} = require("electron");
const path = name => `${process.env.XDG_RUNTIME_DIR}/${name}`;
const initial = {isVisible:true,x:0,y:0};
const state = {dockInfo:initial};
const layouts = [];
let received = 0, visibility = 0;
const compare = (a,b) => { received++; return isDeepStrictEqual(a,b); };
const rect = x => ({edge:"bottom",x,y:1008,width:639,height:72});
async function until(check, label) {
  for (let i=0; i<250; i++) {
    if (check()) return;
    await delay(20);
  }
  assert.fail(`Timed out: ${label}`);
}
function alive(pid) {
  try { process.kill(pid,0); return true; }
  catch (e) { if (e.code === "ESRCH") return false; throw e; }
}
async function check(mode) {
  vm.runInThisContext(`(function(require,$v,$a,$M) {${fs.readFileSync(`${__dirname}/dock.js`,"utf8")}\n})`)(
    require, {$RA:state}, {isEqual:compare},
    {$wR:()=>layouts.push(state.dockInfo), $wK:async()=>{ visibility++; }});
  if (!["quit", "disconnect"].includes(mode)) {
    await delay(200);
    assert.equal(state.dockInfo, initial);
    assert.equal(received,0);
    assert.deepEqual(fs.readdirSync(path(".")), []);
    return;
  }
  try {
    await until(() => layouts.length >= 1, "shown");
    assert.deepEqual(layouts, [{...initial,autoHideDock:rect(-1280.5)}]);
    fs.writeFileSync(path("event"), "hide");
    await until(() => layouts.length >= 2, "hidden");
    assert.deepEqual(layouts[1],initial);
    fs.writeFileSync(path("event"), "flip");
    await until(() => layouts.length >= 3, "active output changes");
    assert.deepEqual(layouts[2],{...initial,autoHideDock:rect(640.5)});
    fs.writeFileSync(path("event"), "repeat");
    await until(() => received >= 4, "unchanged snapshot reaches comparison");
    await delay(50);
    assert.equal(received,4);
    assert.equal(layouts.length,3);
    assert.equal(visibility,0);
    const [, name] = JSON.parse(fs.readFileSync(path("loading"),"utf8"));
    const pid = Number(fs.readFileSync(path("monitorPid"),"utf8"));
    if (mode === "quit") {
      assert.deepEqual(fs.readdirSync(path(".")).filter(n => n.startsWith("wispr-flow-dock-")).sort(),
        [name,process.env.KEEP_PLUGIN].sort());
      app.emit("before-quit");
      app.emit("will-quit");
    } else {
      fs.writeFileSync(path("event"), "disconnect");
      await until(() => layouts.length === 4, "reset on monitor failure");
      assert.deepEqual(layouts[3], initial);
    }
    await until(() => !alive(pid) && !fs.existsSync(path(name)), "transport teardown");
    const unloads = fs.readFileSync(path("unloads"),"utf8").trim().split("\n");
    assert.deepEqual(unloads, mode === "quit" ? [process.env.STALE_PLUGIN,name] : [name]);
  } finally {
    app.emit("will-quit");
  }
}
check(process.argv[2]).catch(e => { console.error(e); process.exitCode=1; });
JS
	stale='wispr-flow-dock-2147483647-aabbccddeeff'
	live="wispr-flow-dock-$$-aabbccddeeff"
	for mode in quit disconnect no-busctl non-kde non-wayland; do
		path="$TEST_TMP/bin" desktop=KDE:Plasma wayland=wayland-1
		mkdir -m 700 "$TEST_TMP/$mode"
		case "$mode" in
			quit) mkdir "$TEST_TMP/$mode/$stale" "$TEST_TMP/$mode/$live" ;;
			no-busctl) path="$TEST_TMP/missing" ;;
			non-kde) desktop=GNOME ;;
			non-wayland) wayland= ;;
		esac
		run env PATH="$path" TEST_NODE="$node" XDG_RUNTIME_DIR="$TEST_TMP/$mode" \
			XDG_CURRENT_DESKTOP="$desktop" WAYLAND_DISPLAY="$wayland" \
			STALE_PLUGIN="$stale" KEEP_PLUGIN="$live" \
			"$node" "$TEST_TMP/probe.js" "$mode"
		[[ $status -eq 0 ]] || { printf '%s: %s\n' "$mode" "$output"; return 1; }
	done
}
