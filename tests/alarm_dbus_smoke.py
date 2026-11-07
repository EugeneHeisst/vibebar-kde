"""Run with dbus-run-session: real KClock CRUD, private config, no ringing."""
import datetime
import configparser
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import time

import dbus

spec = importlib.util.spec_from_file_location("clock", Path(__file__).parents[1] / "package/contents/code/timerstatus.py")
clock = importlib.util.module_from_spec(spec)
spec.loader.exec_module(clock)
import json

assert "/run/user/" not in os.environ.get("DBUS_SESSION_BUS_ADDRESS", ""), "Use a private dbus-run-session"
with tempfile.TemporaryDirectory(prefix="serp-alarm-test-") as temp:
    env = dict(os.environ, XDG_CONFIG_HOME=temp, XDG_DATA_HOME=temp + "/data",
               XDG_CACHE_HOME=temp + "/cache", QT_QPA_PLATFORM="offscreen", ALSOFT_DRIVERS="null")
    env["KDE_DEBUG"] = "1"
    bus = dbus.SessionBus()
    daemon = None
    log = open(temp + "/daemon.log", "w+")

    def start():
        # Hold the empty/disabled-only daemon alive long enough to acquire the
        # same keepAlive lease as its normal GUI, without opening a GUI or ringing.
        config = configparser.ConfigParser(interpolation=None)
        config.optionxform = str
        path = Path(temp) / "kclockdrc"
        config.read(path)
        if not config.has_section("Alarms"):
            config.add_section("Alarms")
        seed = "{eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee}"
        config.set("Alarms", seed, json.dumps(dict(uuid=seed, enabled=True, hours=(datetime.datetime.now().hour+12)%24,
            minutes=0, name="Private keepalive", daysOfWeek=0, audioPath=clock.ALARM_SOUND,
            ringDuration=5, snoozeDuration=5, snoozedLength=0)))
        with path.open("w") as file:
            config.write(file, space_around_delimiters=False)
        process = subprocess.Popen(["kclockd", "--no-powerdevil"], env=env,
                                   stdout=log, stderr=subprocess.STDOUT)
        for _ in range(80):
            if bus.name_has_owner(clock.SERVICE):
                # KDBusService owns its name before the model objects are ready.
                time.sleep(.3)
                utility = dbus.Interface(bus.get_object(clock.SERVICE, "/Utility"), "org.kde.PowerManagement")
                utility.keepAlive(timeout=1)
                clock.perform_action(bus, "alarm-delete", "e"*32)
                return process
            if process.poll() is not None:
                raise RuntimeError("Private KClock daemon exited")
            time.sleep(.05)
        process.terminate()
        raise RuntimeError("Private daemon did not start")

    try:
        daemon = start()
        assert clock.read_status(bus)["alarms"] == []
        hour = (datetime.datetime.now().hour + 12) % 24
        clock.perform_action(bus, "alarm-create", json.dumps(dict(hours=hour, minutes=17, days=0, label="Private test")))
        alarm = clock.read_status(bus)["alarms"][0]
        identifier = alarm["id"]
        assert alarm["enabled"] and alarm["nextRing"] > time.time() + 3600
        clock.perform_action(bus, "alarm-toggle", identifier)
        clock.perform_action(bus, "alarm-update", json.dumps(dict(id=identifier, hours=hour, minutes=18, days=31, label="Persisted")))
        assert not clock.read_status(bus)["alarms"][0]["enabled"]
        daemon.terminate()
        daemon.wait(timeout=5)
        daemon = start()
        alarm = clock.read_status(bus)["alarms"][0]
        assert alarm["id"] == identifier and alarm["label"] == "Persisted"
        assert alarm["days"] == 31 and alarm["minutes"] == 18 and not alarm["enabled"]
        clock.perform_action(bus, "alarm-toggle", identifier)
        assert clock.read_status(bus)["alarmCount"] == 1
        clock.perform_action(bus, "alarm-delete", identifier)
        assert clock.read_status(bus)["alarms"] == []
        daemon.terminate()
        daemon.wait(timeout=5)
        daemon = None
        dbus.Interface(bus.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus"), "org.freedesktop.DBus").UpdateActivationEnvironment(
            {key: env[key] for key in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "QT_QPA_PLATFORM", "ALSOFT_DRIVERS", "KDE_DEBUG")})
        clock.perform_action(bus, "activate", "")
        assert clock.read_status(bus)["alarms"] == []
        dbus.Interface(bus.get_object(clock.SERVICE, "/Utility"), "org.kde.PowerManagement").canExit(timeout=1)
        print("PASS real KClock: create, disable, edit, restart/persist, enable, canonical-UUID delete, empty-daemon activation; private bus/config, no ringing")
    except BaseException:
        log.flush()
        log.seek(0)
        print(log.read()[-5000:])
        raise
    finally:
        if daemon is not None and daemon.poll() is None:
            daemon.terminate()
            daemon.wait(timeout=5)
        log.close()
