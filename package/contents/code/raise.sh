#!/usr/bin/env bash
# Bring the window of an MPRIS player to the front (KWin script: match by pid, then by class).
#   raise.sh <pid> <desktop-entry> [--dry-run]
# Exit 0 if a window was found; 1 otherwise (the caller then falls back to MPRIS Raise()).
pid="${1:-0}"; entry="${2:-}"; dry="${3:-}"
js="${XDG_RUNTIME_DIR:-/tmp}/serp-raise-$$.js"
cat > "$js" <<JS
const pid = $((pid + 0)), entry = "$(printf '%s' "$entry" | tr -cd 'A-Za-z0-9._-' | tr 'A-Z' 'a-z')";
let best = null;
for (const w of workspace.windowList()) {
    if (!w.normalWindow || w.skipTaskbar) continue;
    const cls = String(w.resourceClass).toLowerCase(), df = String(w.desktopFileName).toLowerCase();
    const score = (pid > 0 && w.pid === pid) ? 3 : (entry && (df === entry || cls === entry)) ? 2
                : (entry && (cls.indexOf(entry) >= 0 || df.indexOf(entry) >= 0)) ? 1 : 0;
    if (score > (best ? best.s : 0)) best = { w: w, s: score };
}
if (best) {
    print("SERPRAISE found " + best.w.resourceClass + " | " + best.w.caption);
    if (!$([ "$dry" = --dry-run ] && echo true || echo false)) {
        if (best.w.minimized) best.w.minimized = false;
        if (best.w.desktops && best.w.desktops.length && best.w.desktops.indexOf(workspace.currentDesktop) < 0)
            workspace.currentDesktop = best.w.desktops[0];
        workspace.activeWindow = best.w;
    }
} else print("SERPRAISE none");
JS
name="serpraise$$"
since=$(date '+%Y-%m-%d %H:%M:%S')
id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$js" "$name")
qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null 2>&1
sleep 0.3
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$name" >/dev/null
rm -f "$js"
res=$(journalctl --user --since "$since" --no-pager -o cat 2>/dev/null | /usr/bin/grep -a "SERPRAISE" | tail -1)
echo "$res"
[[ "$res" == *found* ]]
