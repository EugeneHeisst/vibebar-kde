import importlib.util
from pathlib import Path
import unittest
import json
from unittest.mock import Mock, patch


spec = importlib.util.spec_from_file_location(
    "timerstatus", Path(__file__).parents[1] / "package/contents/code/timerstatus.py")
timerstatus = importlib.util.module_from_spec(spec)
spec.loader.exec_module(timerstatus)


class TimerStatusTests(unittest.TestCase):
    def setUp(self):
        self.bus = Mock()
        self.model = Mock()
        self.timer = Mock()
        self.props = Mock()
        self.alarm_model = Mock()
        self.alarm_model.Introspect.return_value = "<node/>"
        self.alarm = Mock()
        self.alarm_props = Mock()
        self.bus.get_object.side_effect = lambda service, path: path
        self.interfaces = patch.object(timerstatus.dbus, "Interface", side_effect=self.interface)
        self.interfaces.start()
        self.addCleanup(self.interfaces.stop)

    def interface(self, obj, name):
        if obj == "/Timers":
            return self.model
        if obj == "/Alarms":
            return self.alarm_model
        if obj.startswith("/Alarms/"):
            return self.alarm_props if name == timerstatus.dbus.PROPERTIES_IFACE else self.alarm
        return self.props if name == timerstatus.dbus.PROPERTIES_IFACE else self.timer

    def test_formats_hours_and_clamps_elapsed(self):
        self.assertEqual([timerstatus.format_remaining(n) for n in (-3, 0, 61, 3661)],
                         ["00:00", "00:00", "01:01", "1:01:01"])

    def test_absent_daemon_is_not_started(self):
        self.bus.name_has_owner.return_value = False
        self.assertEqual(timerstatus.read_status(self.bus), timerstatus.idle_status())
        self.bus.get_object.assert_not_called()

    def test_snapshot_includes_paused_but_pill_uses_nearest_running(self):
        self.model.timers.return_value = ["1" * 32, "2" * 32, "3" * 32, "4" * 32]
        self.props.GetAll.side_effect = [
            dict(length=1200, label="Long", running=True, ringing=False, looping=False),
            dict(length=120, label="Short", running=True, ringing=False, looping=True),
            dict(length=60, label="Paused", running=False, ringing=False, looping=False),
            dict(length=30, label="Done", running=False, ringing=True, looping=False),
        ]
        self.timer.elapsed.return_value = 19
        status = timerstatus.read_status(self.bus)
        self.assertEqual((status["label"], status["text"], status["count"]), ("Short", "01:41", 2))
        self.assertEqual(len(status["timers"]), 4)
        self.assertFalse(status["timers"][2]["running"])
        self.assertTrue(status["timers"][3]["ringing"])

    def test_create_starts_non_looping_timer_without_command(self):
        timerstatus.perform_action(self.bus, "create", "300")
        self.model.addTimer.assert_called_once_with(300, "Таймер", False, "", True, timeout=1)

    def test_rejects_invalid_duration_and_timer_id(self):
        for duration in ("0", "-1", "604801", "oops"):
            with self.assertRaises(ValueError):
                timerstatus.perform_action(self.bus, "create", duration)
        with self.assertRaises(ValueError):
            timerstatus.perform_action(self.bus, "toggle", "../../Timers")
        self.bus.get_object.assert_not_called()

    def test_controls_use_expected_dbus_methods(self):
        for action, method in [("toggle", "toggleRunning"), ("loop", "toggleLooping"),
                               ("dismiss", "dismiss")]:
            timerstatus.perform_action(self.bus, action, "1" * 32)
            getattr(self.timer, method).assert_called_once_with(timeout=1)

    def test_reset_dismisses_ringing_before_reset(self):
        self.props.Get.return_value = True
        timerstatus.perform_action(self.bus, "reset", "1" * 32)
        self.assertEqual([c[0] for c in self.timer.method_calls], ["dismiss", "reset"])

    def test_add_minute_preserves_elapsed_and_running(self):
        self.props.Get.return_value = 1200
        timerstatus.perform_action(self.bus, "add-minute", "1" * 32)
        self.props.Set.assert_called_once_with(timerstatus.TIMER_INTERFACE, "length", 1260, timeout=1)
        self.timer.toggleRunning.assert_not_called()
        self.timer.reset.assert_not_called()

    def test_alarm_inventory_uses_dbus_children_and_finds_nearest_enabled(self):
        self.model.timers.return_value = []
        self.alarm_model.Introspect.return_value = '<node><node name="' + '1'*32 + '"/><node name="' + '2'*32 + '"/><node name="bad"/></node>'
        self.alarm_props.GetAll.side_effect = [
            dict(name="Утро", hours=7, minutes=5, daysOfWeek=31, enabled=True,
                 ringing=False, nextRingTime=1000, snoozedLength=0, snoozeDuration=10),
            dict(name="Выключен", hours=6, minutes=30, daysOfWeek=0, enabled=False,
                 ringing=False, nextRingTime=0, snoozedLength=0)]
        status = timerstatus.read_status(self.bus)
        self.assertEqual(status["alarmCount"], 1)
        self.assertEqual(status["nextAlarm"]["time"], "07:05")
        self.assertEqual(status["nextAlarm"]["repeat"], "По будням")
        self.assertEqual(status["nextAlarm"]["snoozeMinutes"], 10)
        self.assertEqual(len(status["alarms"]), 2)

    def test_create_alarm_has_sound_and_default_snooze(self):
        payload = json.dumps(dict(hours=7, minutes=30, days=96, label="Утро"))
        timerstatus.perform_action(self.bus, "alarm-create", payload)
        self.alarm_model.addAlarm.assert_called_once_with("Утро", 7, 30, 96, timerstatus.ALARM_SOUND, 5, 5, timeout=1)

    def test_alarm_validation_rejects_bad_time_repeat_and_id_before_dbus(self):
        for values in [dict(hours=24, minutes=0, days=0), dict(hours=7, minutes=60, days=0),
                       dict(hours=7, minutes=0, days=128), dict(hours=True, minutes=0, days=0),
                       dict(hours="7", minutes=0, days=0), [7, 0, 0]]:
            with self.assertRaises(ValueError):
                timerstatus.perform_action(self.bus, "alarm-create", json.dumps(values))
        with self.assertRaises(ValueError):
            timerstatus.perform_action(self.bus, "alarm-update", json.dumps(dict(id="../../", hours=7, minutes=0, days=0)))
        with self.assertRaises(ValueError):
            timerstatus.perform_action(self.bus, "alarm-delete", "../../")
        self.bus.get_object.assert_not_called()

    def test_alarm_toggle_is_persisted_and_delete_uses_canonical_uuid(self):
        self.alarm_props.Get.return_value = False
        timerstatus.perform_action(self.bus, "alarm-toggle", "1"*32)
        self.alarm_props.Set.assert_called_once_with(timerstatus.ALARM_INTERFACE, "enabled", True, timeout=1)
        self.alarm.save.assert_called_once_with(timeout=1)
        self.alarm.uuid.return_value = "{11111111-1111-1111-1111-111111111111}"
        timerstatus.perform_action(self.bus, "alarm-delete", "1"*32)
        self.alarm_model.removeAlarm.assert_called_once_with(self.alarm.uuid.return_value, timeout=1)

    def test_edit_preserves_disabled_state_and_sound_settings(self):
        self.alarm_props.GetAll.return_value = dict(name="Old", hours=5, minutes=10, daysOfWeek=0, enabled=False)
        timerstatus.perform_action(self.bus, "alarm-update", json.dumps(dict(id="1"*32, hours=8, minutes=45, days=127, label="New")))
        calls = self.alarm_props.Set.call_args_list
        self.assertEqual([call.args[1] for call in calls], ["enabled", "name", "hours", "minutes", "daysOfWeek", "enabled"])
        self.assertEqual(bool(calls[-1].args[2]), False)
        self.alarm.save.assert_called_once_with(timeout=1)

    def test_alarm_repeat_labels_and_ringing_controls(self):
        self.assertEqual([timerstatus.repeat_text(i) for i in [0,31,96,127,65]],
                         ["Один раз", "По будням", "По выходным", "Каждый день", "Пн, Вс"])
        timerstatus.perform_action(self.bus, "alarm-dismiss", "1"*32)
        timerstatus.perform_action(self.bus, "alarm-snooze", "1"*32)
        self.alarm.dismiss.assert_called_once_with(timeout=1)
        self.alarm.snooze.assert_called_once_with(timeout=1)


if __name__ == "__main__":
    unittest.main()
