#!/usr/bin/env bash
# Keep the legacy applet ID so existing panels and layouts are upgraded in place.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
ID=org.serpantinum.bar
for app in python3 kpackagetool6 qdbus6; do
    command -v "$app" >/dev/null || { echo "Required command missing: $app" >&2; exit 1; }
done
if [[ "${1:-}" == --remove ]]; then
    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "panels().forEach(p => { if(p.widgets('$ID').length) p.remove(); });"
    kpackagetool6 -t Plasma/Applet -r "$ID"
    exit
fi
# No private settings, account tokens, or CLI conversations are copied.
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$ID"
if kpackagetool6 -t Plasma/Applet -s "$ID" >/dev/null 2>&1; then
    kpackagetool6 -t Plasma/Applet -u package
else
    kpackagetool6 -t Plasma/Applet -i package
fi
# The optional native terminal is loaded locally; this works without modifying
# Plasma's global import paths or installing anything as root.
TERM_MODULE="${VIBEBAR_QMLTERM_DIR:-/usr/lib/qt6/qml/QMLTermWidget}"
if [[ ! -f "$TERM_MODULE/libqmltermwidget.so" && -f "$HOME/.local/share/vibebar-kde/deps/usr/lib/qt6/qml/QMLTermWidget/libqmltermwidget.so" ]]; then
    TERM_MODULE="$HOME/.local/share/vibebar-kde/deps/usr/lib/qt6/qml/QMLTermWidget"
fi
if [[ -f "$TERM_MODULE/libqmltermwidget.so" ]]; then
    cp -a "$TERM_MODULE/." "$DEST/contents/nativeqml/QMLTermWidget/"
    cp -a package/contents/nativeqml/QMLTermWidget/. "$DEST/contents/nativeqml/QMLTermWidget/"
else
    echo 'QMLTermWidget is missing. Install qmltermwidget for embedded AI terminals.' >&2
fi
if ! command -v tmux >/dev/null; then echo 'tmux is missing. Install it for embedded AI sessions.' >&2; fi
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
var have={}; panels().forEach(function(p){if(p.widgets('$ID').length) have[p.screen]=true;});
for(var s=0;s<screenCount;s++){if(have[s])continue;var p=new Panel;p.screen=s;p.location='top';p.height=40;p.floating=false;p.hiding='none';p.lengthMode='fill';p.addWidget('$ID');}"
if [[ " $* " == *' --spotify-lyrics '* ]]; then bash ./install-spotify-lyrics.sh; fi
if [[ " $* " == *' --reload '* ]]; then python3 tools/reload-plasma.py; fi
printf 'Vibebar KDE installed. Settings: system monitor → gear.\n'
