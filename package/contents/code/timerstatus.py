#!/usr/bin/env python3
"""KClock snapshots and explicit actions for the bar's timer popup."""

import argparse
import json
import re
import time
import xml.etree.ElementTree as ET

import dbus


SERVICE = "org.kde.kclockd"
TIMER_INTERFACE = "org.kde.kclock.Timer"
ALARM_INTERFACE = "org.kde.kclock.Alarm"
ALARM_MODEL = "org.kde.kclock.AlarmModel"
ALARM_SOUND = "/usr/share/sounds/freedesktop/stereo/phone-incoming-call.oga"
DAYS = ("Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс")


def idle_status():
    return {"running": False, "text": "", "label": "", "count": 0, "timers": [],
            "alarms": [], "alarmCount": 0, "nextAlarm": None}


def repeat_text(mask):
    if mask == 0:
        return "Один раз"
    if mask == 127:
        return "Каждый день"
    if mask == 31:
        return "По будням"
    if mask == 96:
        return "По выходным"
    return ", ".join(day for index, day in enumerate(DAYS) if mask & (1 << index))


def read_alarms(bus):
    # AlarmModel does not expose an alarms() method. Its D-Bus child objects
    # are the authoritative inventory, including disabled alarms.
    model = bus.get_object(SERVICE, "/Alarms")
    xml = dbus.Interface(model, dbus.INTROSPECTABLE_IFACE).Introspect(timeout=1)
    alarms = []
    for node in ET.fromstring(str(xml)).findall("node"):
        identifier = node.get("name", "")
        if not re.fullmatch(r"[0-9a-fA-F]{32}", identifier):
            continue
        try:
            alarm = bus.get_object(SERVICE, "/Alarms/" + identifier)
            props = dbus.Interface(alarm, dbus.PROPERTIES_IFACE).GetAll(ALARM_INTERFACE, timeout=1)
            hours, minutes = int(props["hours"]), int(props["minutes"])
            days = int(props["daysOfWeek"])
            alarms.append({"id": identifier, "label": str(props["name"]),
                           "hours": hours, "minutes": minutes, "time": f"{hours:02d}:{minutes:02d}",
                           "days": days, "repeat": repeat_text(days),
                           "enabled": bool(props["enabled"]), "ringing": bool(props["ringing"]),
                           "nextRing": int(props["nextRingTime"]),
                           "snoozeMinutes": int(props.get("snoozeDuration", 5)),
                           "snoozed": int(props["snoozedLength"]) > 0})
        except dbus.DBusException:
            continue
    return sorted(alarms, key=lambda a: (not a["ringing"], not a["enabled"],
                                       a["nextRing"] or float("inf"), a["time"], a["id"]))


def format_remaining(seconds):
    seconds = max(0, int(seconds))
    hours, seconds = divmod(seconds, 3600)
    minutes, seconds = divmod(seconds, 60)
    if hours:
        return f"{hours}:{minutes:02d}:{seconds:02d}"
    return f"{minutes:02d}:{seconds:02d}"


def read_status(bus):
    idle = idle_status()
    if not bus.name_has_owner(SERVICE):
        return idle
    model = dbus.Interface(bus.get_object(SERVICE, "/Timers"), "org.kde.kclock.TimerModel")
    active = []
    timers = []
    for uuid in model.timers(timeout=1):
        try:
            timer = bus.get_object(SERVICE, "/Timers/" + str(uuid).strip("{}").replace("-", ""))
            props = dbus.Interface(timer, dbus.PROPERTIES_IFACE).GetAll(TIMER_INTERFACE, timeout=1)
            elapsed = dbus.Interface(timer, TIMER_INTERFACE).elapsed(timeout=1)
            remaining = max(0, int(props["length"]) - int(elapsed))
            label = str(props["label"])
            timers.append({"id": str(uuid).strip("{}").replace("-", ""),
                           "label": label, "length": int(props["length"]),
                           "remaining": remaining, "text": format_remaining(remaining),
                           "running": bool(props["running"]), "ringing": bool(props["ringing"]),
                           "looping": bool(props["looping"])})
            if props["running"] and not props["ringing"]:
                active.append((remaining, label))
        except dbus.DBusException:
            # A timer may be deleted while this snapshot is being read.
            continue
    idle["timers"] = timers
    try:
        idle["alarms"] = read_alarms(bus)
    except (dbus.DBusException, ET.ParseError):
        pass
    enabled = [alarm for alarm in idle["alarms"] if alarm["enabled"]]
    idle["alarmCount"] = len(enabled)
    upcoming = [alarm for alarm in enabled if alarm["nextRing"] > 0]
    idle["nextAlarm"] = min(upcoming, key=lambda a: a["nextRing"]) if upcoming else None
    if not active:
        return idle
    remaining, label = min(active)
    return dict(idle, running=True, text=format_remaining(remaining), label=label, count=len(active))


def alarm_fields(target, editing=False):
    try:
        data = json.loads(target)
        if not isinstance(data, dict):
            raise ValueError()
        values = [data.get(key) for key in ("hours", "minutes", "days")]
        if any(type(value) is not int for value in values):
            raise ValueError()
        hours, minutes, days = values
        if not (0 <= hours <= 23 and 0 <= minutes <= 59 and 0 <= days <= 127):
            raise ValueError()
        label = data.get("label", "Будильник")
        if not isinstance(label, str) or len(label) > 120:
            raise ValueError()
        identifier = data.get("id", "")
        if editing and (not isinstance(identifier, str) or not re.fullmatch(r"[0-9a-fA-F]{32}", identifier)):
            raise ValueError()
        return identifier, label.strip(), hours, minutes, days
    except (ValueError, TypeError, KeyError) as exc:
        raise ValueError("Укажите время 00:00–23:59 и дни повтора") from exc


def alarm_action(bus, action, target):
    if action in ("alarm-create", "alarm-update"):
        identifier, label, hours, minutes, days = alarm_fields(target, action == "alarm-update")
        if action == "alarm-create":
            model = dbus.Interface(bus.get_object(SERVICE, "/Alarms"), ALARM_MODEL)
            model.addAlarm(label, hours, minutes, days, ALARM_SOUND, 5, 5, timeout=1)
            return
    else:
        identifier = target
    if not re.fullmatch(r"[0-9a-fA-F]{32}", identifier):
        raise ValueError("Некорректный будильник")
    alarm = bus.get_object(SERVICE, "/Alarms/" + identifier)
    control = dbus.Interface(alarm, ALARM_INTERFACE)
    props = dbus.Interface(alarm, dbus.PROPERTIES_IFACE)
    if action == "alarm-delete":
        model = dbus.Interface(bus.get_object(SERVICE, "/Alarms"), ALARM_MODEL)
        model.removeAlarm(control.uuid(timeout=1), timeout=1)
    elif action in ("alarm-dismiss", "alarm-snooze"):
        getattr(control, "dismiss" if action == "alarm-dismiss" else "snooze")(timeout=1)
    elif action == "alarm-toggle":
        enabled = bool(props.Get(ALARM_INTERFACE, "enabled", timeout=1))
        props.Set(ALARM_INTERFACE, "enabled", dbus.Boolean(not enabled), timeout=1)
        control.save(timeout=1)
    elif action == "alarm-update":
        before = props.GetAll(ALARM_INTERFACE, timeout=1)
        fields = {"name": dbus.String(label), "hours": dbus.Int32(hours),
                  "minutes": dbus.Int32(minutes), "daysOfWeek": dbus.Int32(days)}
        try:
            # Avoid scheduling intermediate hour/minute combinations while editing.
            props.Set(ALARM_INTERFACE, "enabled", dbus.Boolean(False), timeout=1)
            for key, value in fields.items():
                props.Set(ALARM_INTERFACE, key, value, timeout=1)
            props.Set(ALARM_INTERFACE, "enabled", dbus.Boolean(before["enabled"]), timeout=1)
            control.save(timeout=1)
        except dbus.DBusException:
            for key in fields:
                props.Set(ALARM_INTERFACE, key, before[key], timeout=1)
            props.Set(ALARM_INTERFACE, "enabled", dbus.Boolean(before["enabled"]), timeout=1)
            control.save(timeout=1)
            raise


def activate(bus):
    # The normal KClock GUI takes this lease too. An empty/disabled-only daemon
    # may otherwise exit between D-Bus activation and the first model request.
    for attempt in range(5):
        try:
            utility = bus.get_object(SERVICE, "/Utility", introspect=False)
            dbus.Interface(utility, "org.kde.PowerManagement").keepAlive(timeout=1)
            return
        except dbus.DBusException:
            if attempt == 4:
                raise
            time.sleep(.03)


def perform_action(bus, action, target):
    if action == "activate":
        activate(bus)
        return
    if action.startswith("alarm-"):
        alarm_action(bus, action, target)
        return
    if action == "create":
        seconds = int(target)
        if not 1 <= seconds <= 604800:
            raise ValueError("Укажите время от 1 секунды до 7 дней")
        model = dbus.Interface(bus.get_object(SERVICE, "/Timers"), "org.kde.kclock.TimerModel")
        model.addTimer(seconds, "Таймер", False, "", True, timeout=1)
        return
    if not re.fullmatch(r"[0-9a-fA-F]{32}", target):
        raise ValueError("Некорректный таймер")
    timer = bus.get_object(SERVICE, "/Timers/" + target)
    control = dbus.Interface(timer, TIMER_INTERFACE)
    if action == "add-minute":
        props = dbus.Interface(timer, dbus.PROPERTIES_IFACE)
        length = props.Get(TIMER_INTERFACE, "length", timeout=1)
        props.Set(TIMER_INTERFACE, "length", dbus.Int32(int(length) + 60), timeout=1)
    else:
        if action == "reset":
            props = dbus.Interface(timer, dbus.PROPERTIES_IFACE)
            if props.Get(TIMER_INTERFACE, "ringing", timeout=1):
                control.dismiss(timeout=1)
        method = {"toggle": "toggleRunning", "reset": "reset",
                  "loop": "toggleLooping", "dismiss": "dismiss"}[action]
        getattr(control, method)(timeout=1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", default="status",
                        choices=["status", "activate", "create", "toggle", "reset", "add-minute", "loop", "dismiss",
                                 "alarm-create", "alarm-update", "alarm-toggle", "alarm-delete", "alarm-dismiss", "alarm-snooze"])
    parser.add_argument("target", nargs="?", default="")
    args = parser.parse_args()
    try:
        bus = dbus.SessionBus()
        if args.action != "status":
            perform_action(bus, args.action, args.target)
        status = read_status(bus)
    except (dbus.DBusException, ValueError) as exc:
        status = idle_status()
        if args.action != "status":
            status["error"] = str(exc)
    print(json.dumps(status, ensure_ascii=False))
