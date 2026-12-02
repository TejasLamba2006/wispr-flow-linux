#!/usr/bin/env bash
# linux-status-compact.sh -- shrink only the bottom-docked, pill-only window.
# Large transparent windows swallow clicks on native Wayland, but shrinking
# the shared bounds return also clipped meetings and other expanded content.
# In 1.6.1689, Ze() means macOS has approval to shrink, not that it needs full
# bounds. Linux takes xe() for creation and ordinary layout (512x614 at bottom).
# Keep upstream's macOS/side/drag/blackout layouts. On Linux, listen for the
# status renderer's existing ContentVisibilityChanged report and pass 200x110
# to xe()'s bounds helper only after an idle report and outside a meeting.
#
# Usage: linux-status-compact.sh <main/index.js>
#        linux-status-compact.sh <renderer/status/index.js> renderer
set -uo pipefail

# shellcheck source=scripts/patches/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
case ${2:-main} in
	main) patch_begin 'WISPR_LINUX_STATUS_COMPACT_V2' "${1:-}" || exit 1 ;;
	renderer) patch_begin 'WISPR_LINUX_STATUS_VISIBILITY' "${1:-}" || exit 1 ;;
	*) echo 'ERROR: expected main or renderer' >&2; exit 2 ;;
esac

python3 -I - "$BUNDLE" "$MARKER" "${2:-main}" <<'PY' || exit 1
import re, sys
from pathlib import Path

path, marker, mode = sys.argv[1:]
bundle = Path(path)
src = bundle.read_bytes().decode('utf-8', 'surrogateescape')
ID = r'[\w$]+'
REF = rf'{ID}(?:\.{ID})*'
LINUX = '"linux"===process.platform'
RENDERER_LINUX = '"linux"===window.electron.platform.os'


def match(pattern, label, text):
    ms = list(re.finditer(pattern, text))
    if len(ms) != 1:
        sys.exit(f'ERROR: expected 1 {label} anchor, found {len(ms)}. '
                 'Re-audit the status visibility and bounds paths.')
    return ms[0]


if mode == 'main':
    match(rf'return\{{x:{ID}\+\({ID}-({ID})\)/2,y:{ID}\+{ID}-({ID}),'
          r'width:\1,height:\2\}', 'bottom status-bounds', src)
    caller = match(
        rf'meetingHoldsBar:(?P<meeting>{REF}\.getState\(\)\.meetingRecorder'
        rf'\.currentMeeting\.phase!=={REF}\.Idle)\}}\),{ID}=(?P<param>{ID})=>'
        rf'(?P<call>\(0,{REF}\)\((?P=param),(?P<reg>{REF})\.dockInfo,'
        rf'{ID}\(\),{REF},{REF},(?P<height>{REF}),{REF},(?P<width>{REF})\))',
        'normal status-bounds caller', src)
    report = match(
        rf'\.ContentVisibilityChanged,!1,[^{{}}]{{1,100}}\{{const {ID}={ID}\(\);'
        rf'if\((?P<gate>!{REF})\|\|[^;]{{1,320}}needsFullWindow[^;]{{1,160}};'
        rf'const\{{needsFullWindow:(?P<full>{ID}),generation:{ID}\}}={ID};'
        rf'if\([^;]{{1,200}}\.RequestContentVisibilityReport,[^;]{{1,100}};'
        rf'const {ID}={ID}\(\);(?P<latch>{ID})=(?P=full)\?null:{ID},'
        rf'(?P<resize>{ID}!=={ID}\(\))&&{ID}\(\)',
        'status visibility IPC handler', src)
    # Existing status-window identity and generation checks remain in force.
    latch, win = report['latch'], caller['reg'] + '.statusWindow'
    compact = f'/*{marker}*/{LINUX}&&{latch}&&{latch}==={win}&&!({caller["meeting"]})'
    call = caller['call']
    for arg, size in [('width', 200), ('height', 110)]:
        start, end = (i-caller.start('call') for i in caller.span(arg))
        call = call[:start] + f'__wisprCompact?{size}:{caller[arg]}' + call[end:]
    edits = [(*caller.span('call'),
              '{const __wisprCompact=' + compact + ';return ' + call + '}'),
             (*report.span('gate'), f'({report["gate"]}&&!({LINUX}))'),
             (*report.span('resize'), f'({LINUX}||{report["resize"]})')]
else:
    # Fence the two macOS gates to the hook that sends the visibility IPC.
    hook = match(
        rf'Failed to report status window content visibility[^\n]{{0,2000}}?'
        rf'(?P<report>if\(!(?P<mac>{REF})\|\|!{ID}\))'
        rf'[^\n]{{0,2400}}?(?P<observe>if\(!(?P=mac)\|\|!{ID}\|\|!{ID}\))'
        rf'[^\n]{{0,700}}?\}}\)\({ID},(?P<hydrated>{ID})&&(?P<flag>{ID}),'
        rf'{ID},\(\)=>\(\{{[^{{}}]{{0,200}}barNeedsFullWindow:',
        'status visibility renderer hook', src)
    gate = f'!({hook["mac"]}||{RENDERER_LINUX})'
    edits = [(*hook.span(name), hook[name].replace('!'+hook['mac'], gate, 1))
             for name in ('report', 'observe')]
    edits.append((*hook.span('flag'), f'(/*{marker}*/{RENDERER_LINUX}||{hook["flag"]})'))

for start, end, text in sorted(edits, reverse=True):
    src = src[:start] + text + src[end:]
bundle.write_bytes(src.encode('utf-8', 'surrogateescape'))
PY

patch_verify_marker
patch_finish "Linux status visibility and bounds patched ($BUNDLE)"
