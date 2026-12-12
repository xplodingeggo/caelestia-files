#!/bin/bash
# Remove Caelestia Files and put the previous file dialog back.
set -euo pipefail

config=${XDG_CONFIG_HOME:-$HOME/.config}
data=${XDG_DATA_HOME:-$HOME/.local/share}
key=org.freedesktop.impl.portal.FileChooser
previous=$data/caelestia-files/previous-filechooser
conf=$config/xdg-desktop-portal/hyprland-portals.conf

systemctl --user disable --now caelestia-files-portal.service 2>/dev/null || true
if [ -f "$conf" ] && grep -q "^$key *= *caelestia-files" "$conf"; then
    sed -i "/^$key *=/d" "$conf"
    if [ -s "$previous" ]; then
        sed -i "/^\[preferred\]/a $key = $(cat "$previous")" "$conf"
    fi
fi
qs -c caelestia-files kill >/dev/null 2>&1 || true
rm -rf -- "$config/quickshell/caelestia-files" "$data/caelestia-files"
rm -f -- "$HOME/.local/bin/caelestia-files" \
    "$HOME/.local/libexec/caelestia-files-portal" \
    "$data/applications/caelestia-files.desktop" \
    "$data/dbus-1/services/org.freedesktop.impl.portal.desktop.caelestiafiles.service" \
    "$data/xdg-desktop-portal/portals/caelestia-files.portal" \
    "$config/systemd/user/caelestia-files-portal.service"
systemctl --user daemon-reload 2>/dev/null || true
systemctl --user restart xdg-desktop-portal.service 2>/dev/null || true
echo "Removed. Delete any Super+E line you added to your Hyprland config."
