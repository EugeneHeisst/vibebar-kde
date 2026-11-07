#!/usr/bin/env bash
# Start Spotify in the background (no window), used when the music popout opens and Spotify isn't running.
# Spotify ignores --minimized and un-minimizes itself, but with ui.minimize_to_tray=true closing its
# window only hides it to the tray. So: a KWin script makes the window invisible the moment it appears,
# and once Spotify is up (MPRIS name on the bus) the window is closed -> Spotify keeps running in the tray.
pgrep -x spotify >/dev/null && exit 0
lock="${XDG_RUNTIME_DIR:-/tmp}/serp-spotify-bg.lock"
exec 9>"$lock"; flock -n 9 || exit 0

kwin() {   # kwin <name> <js>: run a KWin script; leaves it loaded (caller unloads)
    local f="${XDG_RUNTIME_DIR:-/tmp}/$1.js"; printf '%s\n' "$2" > "$f"
    local id; id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$f" "$1")
    qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null 2>&1; rm -f "$f"
}
unload() { qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$1" >/dev/null 2>&1; }
IS_SP='String(w.resourceClass).toLowerCase() === "spotify" && w.normalWindow'

# 1) hide any Spotify window as soon as it is mapped (no flash on screen / in the task manager)
# 1b) it must not steal focus either: the bar popout closes when it loses focus, so give it back
kwin serp-sp-hide "const prev = workspace.activeWindow;
workspace.windowAdded.connect(w => { if ($IS_SP) { w.opacity = 0; w.skipTaskbar = true; w.skipSwitcher = true; w.skipPager = true; } });
workspace.windowActivated.connect(w => { if (w && $IS_SP && prev && prev !== w) workspace.activeWindow = prev; });"
trap 'unload serp-sp-hide' EXIT

setsid -f spotify >/dev/null 2>&1

# 2) wait until Spotify is ready (MPRIS registered, i.e. the tray/app is up), then close its window
for _ in $(seq 60); do
    busctl --user list 2>/dev/null | /usr/bin/grep -q 'org.mpris.MediaPlayer2.spotify' && break
    sleep 0.5
done
sleep 1.5
kwin serp-sp-close "for (const w of workspace.windowList()) if ($IS_SP) w.closeWindow();"
sleep 0.5; unload serp-sp-close
