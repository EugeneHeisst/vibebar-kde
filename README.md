# Vibebar KDE

A customizable top bar for **KDE Plasma 6 on Wayland**, based on the Serpantinum bar. The legacy applet ID `org.serpantinum.bar` is retained so existing panels are upgraded in place.

Music, workspaces, weather, audio, network/Bluetooth, an animated tray, timers/alarms, embedded AI CLI terminals and system monitoring share the same popup style. A popup's pin keeps it open.

## Install

On Arch Linux, install these dependencies using your normal package manager:

```sh
sudo pacman -S plasma-workspace plasma-nm plasma-pa bluedevil kirigami qt6-declarative python python-dbus python-gobject jq curl tmux qmltermwidget kclock
```

Install **Iosevka Nerd Font** for the icon glyphs. Icons keep this font independently of the text font selected in settings, so ordinary fonts such as Open Sans work for labels and titles. Install and log into your preferred music applications and AI CLIs separately.

```sh
./install.sh --reload
```

This upgrades or installs the applet and adds a top panel only on screens without this applet. The panel reload preserves applications started from Plasma. `./install.sh --remove` removes the panels and applet; personal preferences remain. `VIBEBAR_QMLTERM_DIR=/path/to/QMLTermWidget` selects a user-local terminal module. With no terminal module or tmux, the rest of the bar is usable but embedded AI terminals require those optional dependencies.

Spotify lyrics require Spotify Desktop and Spicetify. Once both are configured:

```sh
./install.sh --spotify-lyrics --reload
```

The extension uses the current Spotify session inside Spotify; no login tokens are exported. It loads on the next Spotify start. This option does not restart playback.

## Customize

Open the **system monitor at the right end → gear button**.

- **Appearance:** choose from the fonts installed on this computer, with a live sample; text size, corner radius, background/accent colours, clock format and module visibility. Font names in the dropdown are rendered in their own typeface. **Отступ от часов · px** (`appearance.centerGap`, default `12`, range `0–200`) reserves a gap on both sides of the centered clock. Side modules automatically shrink to fit their available space, including while the tray expands.
- **Music:** add/remove or enable/disable MPRIS players. Presets include Spotify, VLC, Elisa and Volna. A custom player needs its MPRIS desktop identifier and optionally a launch command. Only enabled players appear in the music module. Spotify is the sole default player.
- **AI CLI:** add/remove or enable/disable Codex, Claude, OpenCode, Gemini CLI or a custom executable with arguments. Commands run as the local user inside a persistent tmux terminal. They do not run just because they are added. Authentication remains with each CLI. Quota reporting is provided for Codex/Claude; other CLIs have no inferred cloud quota.

The gear opens a separate, resizable settings window with standard window controls. It stays open when switching to other windows or bar modules. Clicking the gear again raises the existing window and preserves unsaved changes; it also restores a minimized window. Closing the window or clicking **Cancel** discards unsaved changes.

Click **Apply** to save and close the window. Changes apply across the user's screens without a shell restart. Preferences are stored in `$XDG_CONFIG_HOME/vibebar-kde/settings.json` (normally `~/.config/vibebar-kde/settings.json`). Settings are local to each computer and are not part of this repository.

Removing a CLI from the menu does not terminate a running agent. Its tmux session is preserved. These sessions can be inspected with `tmux -L serpantinum-ai list-sessions`. Existing Serpantinum colours/location are read when available; the bar also works without the original Serpantinum checkout.

## Development and validation

```sh
python3 -m unittest discover -s tests -p 'test_barsettings.py' -v
python3 -m unittest discover -s tests -p 'test_timerstatus.py' -v
python3 -m unittest discover -s tests -p 'test_spotify_lyrics.py' -v
node tests/test_spotify_lyrics.js
node tests/test_media_selection.js
./tools/test-ui.sh
./tools/test-soak.sh 360
```

Qt UI checks use Qt 6 `qmltestrunner`, a hidden Xvfb display and `QT_QUICK_BACKEND=software`; no real timers, playback, CLI conversations or account credentials are needed. Source files live in `package/contents/ui` and `package/contents/code`.

The command-callback suite stresses overlapping polling schedules, duplicate requests and callback reentry. Keep pending callbacks in `Map`: repeatedly adding/deleting properties on a long-lived JavaScript object reproduces a QV4 segfault on Qt 6.11.1 (including the 3-second settings poll), although the same code passes on Qt 6.11.2. Check compatibility on the older supported Qt as well as the development machine.

The soak check also requires `plasmoidviewer` and `dbus-run-session`. It loads the complete staged applet with real polling on a hidden display and a separate session bus, configuration and cache. It verifies polling continues through the entire duration; it does not just compile the QML. Status helpers may read local CLI account information, but no conversations, playback or timer actions are started. The live Plasma panel is untouched.

Do not commit personal preferences, account credentials, generated caches, chat histories or shared-library binaries. QMLTermWidget is a separate GPL-2.0 terminal plugin supplied by the distribution; its runtime resources retain their upstream notices. The bar is GPL-3.0. See [THIRD_PARTY.md](THIRD_PARTY.md).
