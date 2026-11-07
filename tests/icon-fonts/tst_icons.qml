import QtQuick
import QtTest
import "../../package/contents/ui" as Bar

Item {
    width: 400; height: 100
    QtObject {
        id: theme
        property string font: "Iosevka Nerd Font"
        property int radius: 10
        property color mauve: "#aaaaac"
        property color surface1: "#292a2f"
        property color base: "#0d0e13"
        property color subtext0: "#d4d5dd"
        function px(n) { return n; }
    }
    Bar.Pill { id: pill; th: theme; text: "All the Things She Said"; anchors.centerIn: parent }
    TestCase {
        name: "IconFonts"
        when: windowShown
        function test_text_font_does_not_change_icon_data() {
            return [{tag:"music",glyph:0xF001}, {tag:"cpu",glyph:0xF4BC},
                    {tag:"volume",glyph:0xF0581}, {tag:"pin",glyph:0xF0403}];
        }
        function test_text_font_does_not_change_icon(data) {
            verify(Qt.fontFamilies().indexOf("Iosevka Nerd Font") >= 0, "Install Iosevka Nerd Font for icons");
            theme.font = "Iosevka Nerd Font";
            pill.icon = String.fromCodePoint(data.glyph);
            wait(700);
            const icon = findChild(pill, "pill-icon"), label = findChild(pill, "pill-label");
            verify(icon !== null); verify(label !== null);
            const original = grabImage(icon);
            for (const family of ["Open Sans", "DejaVu Sans", "serif"]) {
                theme.font = family;
                wait(100);
                compare(label.font.family, family);
                verify(original.equals(grabImage(icon)), "Icon changed with text font " + family);
            }
        }
    }
}
