#!/usr/bin/env python3
"""System tray backend for the Serpantinum bar.

  tray.py host                      StatusNotifierHost daemon: keeps the tray items in
                                    $XDG_RUNTIME_DIR/serp-tray.json (read by the plasmoid)
  tray.py activate SVC PATH X Y     left click   (exit 2 = app has no Activate -> show menu)
  tray.py secondary SVC PATH X Y    middle click
  tray.py scroll SVC PATH DELTA     mouse wheel
  tray.py contextmenu SVC PATH X Y  let the app show its own menu (items without DBusMenu)
  tray.py menu SVC MENUPATH         print the DBusMenu layout as JSON
  tray.py event SVC MENUPATH ID     click a DBusMenu entry
"""
import glob
import hashlib
import json
import os
import sys
import time

import dbus

WATCHER = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
SNI = "org.kde.StatusNotifierItem"
DBUSMENU = "com.canonical.dbusmenu"
OUT = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "serp-tray.json")
CACHE = os.path.expanduser("~/.cache/serpantinum-kde-bar/tray")


def split_key(key):
    """':1.57/StatusNotifierItem' -> (':1.57', '/StatusNotifierItem')"""
    i = key.find("/")
    return (key, "/StatusNotifierItem") if i < 0 else (key[:i], key[i:])


# ------------------------------------------------------------------ icons
def pixmap_to_png(pixmaps):
    """IconPixmap a(iiay), ARGB32 in network byte order -> cached PNG path."""
    if not pixmaps:
        return ""
    best = None
    for w, h, data in pixmaps:
        w, h = int(w), int(h)
        if w <= 0 or h <= 0 or len(data) < w * h * 4:
            continue
        # closest to 64px (crisp at 18px on HiDPI)
        if best is None or abs(w - 64) < abs(best[0] - 64):
            best = (w, h, bytes(data))
    if best is None:
        return ""
    w, h, raw = best
    digest = hashlib.sha1(raw).hexdigest()[:16]
    path = os.path.join(CACHE, f"{digest}.png")
    if not os.path.exists(path):
        from PIL import Image
        os.makedirs(CACHE, exist_ok=True)
        img = Image.frombytes("RGBA", (w, h), raw, "raw", "ARGB")
        tmp = path + ".tmp"
        img.save(tmp, "PNG")
        os.replace(tmp, path)
    return "file://" + path


def find_in_theme_path(name, theme_path):
    for ext in ("svg", "png", "svgz", "xpm"):
        hits = glob.glob(os.path.join(theme_path, "**", f"{name}.{ext}"), recursive=True)
        if hits:
            hits.sort(key=lambda p: (os.path.getsize(p) if ext == "png" else 0), reverse=True)
            return "file://" + hits[0]
    return ""


def resolve_icon(props):
    attention = str(props.get("Status", "")) == "NeedsAttention"
    name = str((attention and props.get("AttentionIconName")) or props.get("IconName", "") or "")
    pixmap = pixmap_to_png((attention and props.get("AttentionIconPixmap")) or props.get("IconPixmap"))
    icon = ""
    if name:
        if os.path.isabs(name) and os.path.exists(name):
            icon = "file://" + name
        elif props.get("IconThemePath"):
            icon = find_in_theme_path(name, str(props["IconThemePath"])) or name
        else:
            icon = name
    return icon, pixmap


def describe(key, props):
    svc, path = split_key(key)
    tip = props.get("ToolTip")
    tip_title = str(tip[2]) if tip and len(tip) >= 4 else ""
    tip_sub = str(tip[3]) if tip and len(tip) >= 4 else ""
    icon, pixmap = resolve_icon(props)
    return {
        "key": key,
        "service": svc,
        "path": path,
        "id": str(props.get("Id", "")),
        "title": str(props.get("Title", "")),
        "tooltip": tip_title,
        "tooltipSub": tip_sub,
        "icon": icon,
        "pixmap": pixmap,
        "status": str(props.get("Status", "Active")),
        "menu": str(props.get("Menu", "")),
        "itemIsMenu": bool(props.get("ItemIsMenu", False)),
    }


# ------------------------------------------------------------------- host
def host():
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    host_name = f"org.kde.StatusNotifierHost-{os.getpid()}"
    bus.request_name(host_name)

    items = {}          # key -> description (insertion order = tray order)
    matches = {}        # key -> signal match
    pending = {"write": False, "refresh": set()}

    def write():
        pending["write"] = False
        data = [d for d in items.values() if d]
        tmp = OUT + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f)
        os.replace(tmp, OUT)
        return False

    def schedule_write():
        if not pending["write"]:
            pending["write"] = True
            GLib.timeout_add(80, write)

    def refresh(key):
        pending["refresh"].discard(key)
        if key not in items:
            return False
        svc, path = split_key(key)
        try:
            obj = bus.get_object(svc, path, introspect=False)
            props = obj.GetAll(SNI, dbus_interface=dbus.PROPERTIES_IFACE, timeout=3)
        except dbus.DBusException:
            return False
        items[key] = describe(key, props)
        schedule_write()
        return False

    def schedule_refresh(key):
        # apps (Discord, Telegram…) fire bursts of NewIcon/NewToolTip: coalesce them
        if key not in pending["refresh"]:
            pending["refresh"].add(key)
            GLib.timeout_add(150, refresh, key)

    def add(key):
        key = str(key)
        if key in items:
            return
        items[key] = None
        svc, path = split_key(key)
        matches[key] = bus.add_signal_receiver(
            lambda *args, k=key: schedule_refresh(k),
            dbus_interface=SNI, bus_name=svc, path=path)
        refresh(key)

    def remove(key):
        key = str(key)
        items.pop(key, None)
        m = matches.pop(key, None)
        if m:
            m.remove()
        schedule_write()

    def load_watcher(owner=""):
        if not owner:
            return
        try:
            watcher = bus.get_object(WATCHER, WATCHER_PATH, introspect=False)
            watcher.RegisterStatusNotifierHost(host_name, dbus_interface=WATCHER)
            registered = watcher.Get(WATCHER, "RegisteredStatusNotifierItems",
                                     dbus_interface=dbus.PROPERTIES_IFACE)
        except dbus.DBusException:
            return
        for key in list(items):
            if key not in registered:
                remove(key)
        for key in registered:
            add(key)

    bus.add_signal_receiver(add, "StatusNotifierItemRegistered", WATCHER, path=WATCHER_PATH)
    bus.add_signal_receiver(remove, "StatusNotifierItemUnregistered", WATCHER, path=WATCHER_PATH)
    bus.watch_name_owner(WATCHER, load_watcher)   # also fires immediately
    write()
    GLib.MainLoop().run()


# -------------------------------------------------------------------- CLI
def item(svc, path):
    return dbus.SessionBus().get_object(svc, path, introspect=False)


def activate(method, svc, path, x, y):
    try:
        getattr(item(svc, path), method)(dbus.Int32(int(x)), dbus.Int32(int(y)),
                                         dbus_interface=SNI, timeout=3)
    except dbus.DBusException as e:
        if "UnknownMethod" in e.get_dbus_name() or "NotSupported" in e.get_dbus_name() \
                or "not supported" in str(e).lower():
            sys.exit(2)
        sys.exit(1)


def menu_node(obj, node):
    mid, props, children = node
    label = str(props.get("label", ""))
    label = label.replace("__", "\0").replace("_", "").replace("\0", "_")   # drop mnemonics
    is_sub = str(props.get("children-display", "")) == "submenu"
    kids = [menu_node(obj, c) for c in children]
    if is_sub and not kids:
        # lazily populated submenus (Electron/Qt): ask for them explicitly
        try:
            obj.AboutToShow(dbus.Int32(int(mid)), dbus_interface=DBUSMENU, timeout=2)
            _, sub = obj.GetLayout(dbus.Int32(int(mid)), -1, dbus.Array([], signature="s"),
                                   dbus_interface=DBUSMENU, timeout=3)
            kids = [menu_node(obj, c) for c in sub[2]]
        except dbus.DBusException:
            pass
    return {
        "id": int(mid),
        "label": label,
        "enabled": bool(props.get("enabled", True)),
        "visible": bool(props.get("visible", True)),
        "separator": str(props.get("type", "standard")) == "separator",
        "toggle": str(props.get("toggle-type", "")),
        "checked": int(props.get("toggle-state", -1)) == 1,
        "icon": str(props.get("icon-name", "")),
        "children": kids,
    }


def menu(svc, mpath):
    obj = item(svc, mpath)
    try:
        obj.AboutToShow(dbus.Int32(0), dbus_interface=DBUSMENU, timeout=2)
    except dbus.DBusException:
        pass
    _, layout = obj.GetLayout(0, -1, dbus.Array([], signature="s"),
                              dbus_interface=DBUSMENU, timeout=3)
    print(json.dumps(menu_node(obj, layout)["children"]))


def event(svc, mpath, mid):
    item(svc, mpath).Event(dbus.Int32(int(mid)), "clicked", dbus.Int32(0, variant_level=1),
                           dbus.UInt32(int(time.time())), dbus_interface=DBUSMENU, timeout=3)


def main(argv):
    if not argv:
        sys.exit(__doc__)
    cmd, args = argv[0], argv[1:]
    if cmd == "host":
        host()
    elif cmd == "activate":
        activate("Activate", *args)
    elif cmd == "secondary":
        activate("SecondaryActivate", *args)
    elif cmd == "contextmenu":
        activate("ContextMenu", *args)
    elif cmd == "scroll":
        svc, path, delta = args
        item(svc, path).Scroll(dbus.Int32(int(delta)), "vertical", dbus_interface=SNI, timeout=3)
    elif cmd == "menu":
        menu(*args)
    elif cmd == "event":
        event(*args)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
