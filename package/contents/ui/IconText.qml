import QtQuick

// Private-use glyphs must keep their Nerd Font mapping when the user changes
// the text font: a text-font fallback can map U+F001 to the "fi" ligature.
Text {
    font.family: "Iosevka Nerd Font"
    textFormat: Text.PlainText
}
