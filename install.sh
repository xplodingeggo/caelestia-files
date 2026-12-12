#!/bin/bash
# Install Caelestia Files for the current user. No root needed.
# usage: ./install.sh [--portal]
#   --portal   also make it the system "open file" dialog
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")" && pwd)
caelestia=${CAELESTIA_DIR:-/etc/xdg/quickshell/caelestia}
config=${XDG_CONFIG_HOME:-$HOME/.config}
data=${XDG_DATA_HOME:-$HOME/.local/share}
shell=$config/quickshell/caelestia-files
bin=$HOME/.local/bin
libexec=$HOME/.local/libexec
bus_name=org.freedesktop.impl.portal.desktop.caelestiafiles
key=org.freedesktop.impl.portal.FileChooser
previous=$data/caelestia-files/previous-filechooser

portal=0
for arg in "$@"; do
    case $arg in
        --portal) portal=1 ;;
        *) echo "usage: ./install.sh [--portal]" >&2; exit 2 ;;
    esac
done

missing=()
for tool in qs python3 ffmpeg wl-copy wl-paste bsdtar gio udisksctl lsblk; do
    command -v "$tool" >/dev/null || missing+=("$tool")
done
python3 -c 'import gi' 2>/dev/null || missing+=("python-gobject")
[ -d "$caelestia/components" ] || missing+=("caelestia-shell (looked in $caelestia)")
if ((${#missing[@]})); then
    printf 'Missing: %s\n' "${missing[@]}" >&2
    exit 1
fi

# Our QML sits next to links into the installed Caelestia, so theming follows it.
rm -rf -- "$shell"
mkdir -p "$shell/components" "$bin" "$libexec"
for part in assets modules services utils; do
    ln -s "$caelestia/$part" "$shell/$part"
done
for part in "$caelestia"/components/*; do
    [ "${part##*/}" = filedialog ] || ln -s "$part" "$shell/components/"
done
cp -r "$repo/shell/filedialog" "$shell/components/filedialog"
cp -r "$repo/shell/scripts" "$shell/scripts"
rm -rf "$shell"/scripts/test_*.py "$shell"/scripts/__pycache__
cp "$repo/shell/shell.qml" "$shell/shell.qml"

install -m755 "$repo/bin/caelestia-files" "$bin/caelestia-files"
install -m755 "$repo/portal/caelestia-files-portal" "$libexec/caelestia-files-portal"

mkdir -p "$data/applications" "$data/dbus-1/services" "$data/xdg-desktop-portal/portals" "$config/systemd/user"
install -m644 "$repo/portal/caelestia-files.portal" "$data/xdg-desktop-portal/portals/"
cat > "$data/applications/caelestia-files.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Caelestia Files
Exec="$bin/caelestia-files" %f
Icon=system-file-manager
MimeType=inode/directory;
Categories=System;FileTools;FileManager;
DESKTOP
cat > "$data/dbus-1/services/$bus_name.service" <<SERVICE
[D-BUS Service]
Name=$bus_name
Exec=$libexec/caelestia-files-portal
SystemdService=caelestia-files-portal.service
SERVICE
cat > "$config/systemd/user/caelestia-files-portal.service" <<UNIT
[Unit]
Description=Caelestia Files FileChooser portal backend
PartOf=graphical-session.target
After=graphical-session.target

[Service]
Type=dbus
BusName=$bus_name
ExecStart=$libexec/caelestia-files-portal
Restart=on-failure

[Install]
WantedBy=graphical-session.target
UNIT

if ((portal)); then
    conf=$config/xdg-desktop-portal/hyprland-portals.conf
    mkdir -p "$(dirname "$conf")" "$(dirname "$previous")"
    [ -f "$conf" ] || printf '[preferred]\ndefault = hyprland;gtk\n' > "$conf"
    old=$(sed -n "s/^$key *= *//p" "$conf")
    # Keep the first answer, so reinstalling does not forget what to restore.
    [ -f "$previous" ] || [ "$old" = caelestia-files ] || printf '%s' "$old" > "$previous"
    sed -i "/^$key *=/d" "$conf"
    sed -i "/^\[preferred\]/a $key = caelestia-files" "$conf"
    systemctl --user daemon-reload
    systemctl --user enable caelestia-files-portal.service
    systemctl --user restart caelestia-files-portal.service xdg-desktop-portal.service
    echo "Caelestia Files is now the system file dialog."
else
    systemctl --user daemon-reload 2>/dev/null || true
    # An earlier --portal install keeps working with the new files.
    systemctl --user try-restart caelestia-files-portal.service 2>/dev/null || true
fi

# A running copy still has the old files loaded.
qs -c caelestia-files kill >/dev/null 2>&1 || true

cat <<DONE
Installed. Run: caelestia-files
To open it with Super+E, add one of these to your Hyprland config:
  hyprland.conf:  bind = SUPER, E, exec, $bin/caelestia-files
  hyprland.lua:   hl.unbind("SUPER + E"); hl.bind("SUPER + E", hl.dsp.exec_cmd("$bin/caelestia-files"))
DONE
