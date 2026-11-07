#!/usr/bin/env bash
# Instantiate the complete applet on a hidden display, beyond the 4-minute crash.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
seconds="${1:-360}"
[[ "$seconds" =~ ^[0-9]+$ && "$seconds" -ge 15 ]] || { echo 'Duration must be at least 15 seconds.' >&2; exit 1; }
module="${VIBEBAR_QMLTERM_DIR:-/usr/lib/qt6/qml/QMLTermWidget}"
if [[ ! -f "$module/libqmltermwidget.so" ]]; then
    module="$HOME/.local/share/vibebar-kde/deps/usr/lib/qt6/qml/QMLTermWidget"
fi
[[ -f "$module/libqmltermwidget.so" ]] || { echo 'QMLTermWidget is required.' >&2; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -a package "$stage/package"
cp -a "$module/." "$stage/package/contents/nativeqml/QMLTermWidget/"
cp -a package/contents/nativeqml/QMLTermWidget/. "$stage/package/contents/nativeqml/QMLTermWidget/"
mkdir -p "$stage/data/plasma/plasmoids" "$stage/config/vibebar-kde"
# The ID must resolve to the staged package, not an older installed applet.
ln -s "$stage/package" "$stage/data/plasma/plasmoids/org.serpantinum.bar"
settings="${XDG_CONFIG_HOME:-$HOME/.config}/vibebar-kde/settings.json"
if [[ -f "$settings" ]]; then cp "$settings" "$stage/config/vibebar-kde/"; fi
python3 - "$stage" <<'PY'
from pathlib import Path
import sys
stage = Path(sys.argv[1])
helper = stage/'package/contents/code/barsettings.py'
text = helper.read_text()
text = text.replace("if __name__=='__main__':", "if __name__=='__main__':\n    import time\n    with open(" + repr(str(stage/'polls')) + ", 'a') as probe: probe.write(str(time.time()) + '\\n')", 1)
helper.write_text(text)
# Read status only; do not start a persistent tray host for this test.
main = stage/'package/contents/ui/main.qml'
main.write_text('\n'.join(line for line in main.read_text().split('\n') if 'run("pgrep -f' not in line))
PY
set +e
env -u WAYLAND_DISPLAY -u VIBEBAR_CONFIG_HOME \
    XDG_DATA_HOME="$stage/data" XDG_CONFIG_HOME="$stage/config" XDG_CACHE_HOME="$stage/cache" \
    QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=org.kde.desktop \
    xvfb-run -a dbus-run-session -- timeout --signal=TERM "$seconds" \
    plasmoidviewer -a org.serpantinum.bar -f horizontal -l topedge -s 1280x600 > "$stage/output.log" 2>&1
result=$?
set -e
if [[ "$result" -ne 124 ]]; then
    tail -n 30 "$stage/output.log" >&2
    echo "Full-bar soak exited early: $result" >&2
    exit 1
fi
python3 - "$stage/polls" "$seconds" <<'PY'
from pathlib import Path
import sys
polls = [float(x) for x in Path(sys.argv[1]).read_text().splitlines()]
duration = int(sys.argv[2])
assert len(polls) >= duration//3 - 3, f'Only {len(polls)} settings polls; applet did not keep running'
assert polls[-1] - polls[0] >= duration - 10, 'Applet stopped polling before the test ended'
print(f'Full applet survived {duration}s; {len(polls)} real settings polls completed.')
PY
