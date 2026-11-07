#!/usr/bin/env bash
# Install the lyrics bridge extension without restarting the Spotify player.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
if ! command -v spicetify >/dev/null; then
    echo "Spotify lyrics require Spicetify." >&2
    exit 1
fi
spice_dir="$(dirname "$(spicetify -c)")"
mkdir -p "$spice_dir/Extensions"
cp package/contents/code/spotify-lyrics.js "$spice_dir/Extensions/spotify-lyrics.js"
spicetify config extensions spotify-lyrics.js
spicetify -n apply
echo "Spotify lyrics extension installed; it loads on the next Spotify start."
