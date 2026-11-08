#!/usr/bin/env bash
# Run the complete QML checks on a hidden display without touching desktop state.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
module="${VIBEBAR_QMLTERM_DIR:-/usr/lib/qt6/qml/QMLTermWidget}"
if [[ ! -f "$module/libqmltermwidget.so" ]]; then
    module="$HOME/.local/share/vibebar-kde/deps/usr/lib/qt6/qml/QMLTermWidget"
fi
[[ -f "$module/libqmltermwidget.so" ]] || { echo 'QMLTermWidget is required for native terminal UI checks.' >&2; exit 1; }
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
cp -a package tests "$tmpdir/"
cp -a "$module/." "$tmpdir/package/contents/nativeqml/QMLTermWidget/"
cp -a package/contents/nativeqml/QMLTermWidget/. "$tmpdir/package/contents/nativeqml/QMLTermWidget/"
# Separate invocations keep test suites independent.
for suite in command-callbacks icon-fonts settings-window timer-popup bar-layout ai-popup; do
 env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=org.kde.desktop \
 xvfb-run -a -s '-screen 0 1280x720x24' /usr/lib/qt6/bin/qmltestrunner -input "$tmpdir/tests/$suite"
done
