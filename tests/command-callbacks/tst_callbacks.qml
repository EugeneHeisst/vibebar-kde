import QtQuick
import QtTest
import "../../package/contents/code/CommandCallbacks.js" as Callbacks

TestCase {
    name: "CommandCallbacks"

    function test_polling_churn() {
        const pending = Callbacks.create();
        const periods = [1, 1, 2, 3, 5, 5, 30, 30, 300, 900];
        let completed = 0, expected = 0;
        // Match overlapping bar polls, including 3-second preferences polling.
        // The former object/delete registry segfaults on laptop Qt 6.11.1.
        for (let tick = 0; tick < 50000; ++tick) {
            for (let i = 0; i < periods.length; ++i) {
                if (tick % periods[i]) continue;
                verify(Callbacks.begin(pending, "command " + i, () => ++completed));
                ++expected;
                verify(!Callbacks.begin(pending, "command " + i, () => fail("duplicate")));
            }
            for (let i = periods.length - 1; i >= 0; --i) {
                if (tick % periods[i]) continue;
                const callback = Callbacks.take(pending, "command " + i);
                verify(typeof callback === "function");
                callback();
            }
            if (tick % 100 === 0) wait(1);
        }
        compare(completed, expected);
        compare(pending.size, 0);
    }

    function test_no_callback_and_reentry() {
        const pending = Callbacks.create();
        verify(Callbacks.begin(pending, "constructor"));
        verify(!Callbacks.begin(pending, "constructor"));
        compare(Callbacks.take(pending, "constructor"), null);
        verify(Callbacks.begin(pending, "constructor", () => {
            verify(Callbacks.begin(pending, "constructor"));
        }));
        Callbacks.take(pending, "constructor")();
        compare(pending.size, 1);
        Callbacks.take(pending, "constructor");
        compare(pending.size, 0);
        compare(Callbacks.take(pending, "missing"), undefined);
        compare(Callbacks.create().size, 0);
    }
}
