# Caelestia Files

A file explorer and "open file" dialog for [Caelestia](https://github.com/caelestia-dots/shell)
on Hyprland. It is built from the shell's own buttons, text styles and colour
scheme, so it matches the rest of your desktop.

This is an unofficial project. The Caelestia authors did not make it or endorse
it. It started as a copy of the file dialog in their shell.

![Grid view with image and video thumbnails](screenshots/grid.png)

![List view with the right-click menu open](screenshots/menu.png)

![The dialog other apps get, with two files selected](screenshots/picker.png)

## What it does

You can browse in a grid or a list and sort by name, date, size or type. Drives
sit in the sidebar, and clicking an unmounted one mounts it. Search looks through
subfolders, and clicking the empty part of the path bar lets you type a path.
Each time you run it you get a new window, and you can copy, paste and drag
between them.

You can pin folders to Quick access in the sidebar, from the right-click menu or
by dragging them there. Opening an executable binary runs it straight away, with
no confirmation, from the folder it is in.

Copying and moving show a progress bar you can cancel, and Ctrl+Z undoes the last
operation. Nothing gets overwritten: if a name is taken, the new file gets
`(copy)` added to it. Deleted files go to the trash, where you can restore them.
Permanent deletion asks first.

Drag and drop works in both directions with other apps, and so does copy and
paste. There is also Open With, archive extraction, a properties window and
thumbnails for images and videos.

The right-click menu can compress the selection to `.tar.gz` or `.zip`. A small
submenu picks the level: fast, normal or best. One item is named after itself and
lands beside it; several items become `Archive.tar.gz` or `Archive.zip` in the
current folder. Existing archives are never overwritten.

If you install with `--portal`, other apps use it when they ask you to open a
file, including apps that take several files at once.

## Requirements

You need Hyprland with `caelestia-shell` installed. On Arch, the rest is:

    sudo pacman -S --needed python-gobject ffmpeg wl-clipboard libarchive glib2 udisks2 gvfs xdg-desktop-portal-gtk

`xdg-desktop-portal-gtk` is only needed for `--portal`, and `gvfs` for the trash
view.

## Install

    git clone https://github.com/xplodingeggo/caelestia-files
    cd caelestia-files
    ./install.sh            # just the explorer
    ./install.sh --portal   # also use it as the system file dialog

The installer puts everything in your home folder and needs no root. To update,
run `git pull` and then the installer again. `./uninstall.sh` removes it and puts
your previous file dialog back.

Your Hyprland config is left alone. The installer prints the line to add if you
want Super+E to open the explorer.

## Keys

| Key | Action |
| --- | --- |
| Arrows, Home, End | Move (Shift extends the selection) |
| Letters | Jump to a name; press the same letter again to cycle matches |
| Enter, Backspace | Open, go up |
| Alt+Left, Alt+Right | Back, forward |
| Ctrl+L, Ctrl+F | Type a path, search |
| Ctrl+C, Ctrl+X, Ctrl+V, Ctrl+Z | Copy, cut, paste, undo |
| F2, Delete, Shift+Delete | Rename, move to trash, delete |
| Ctrl+H, Ctrl+Shift+N, Alt+Enter | Hidden files, new folder, properties |
| Alt+Shift+F4 | Open a terminal in the current folder |

## Limits

- Save dialogs and folder pickers are still the GTK ones.
- If you cut a file here and paste it in another file manager, you get a copy and
  the original stays.
- There are no tabs.
- A Caelestia update that changes its components can break this. If that
  happens, open an issue and include the output of `qs -c caelestia-files log`.
- It has only been tested on one Arch machine.

## Tests

    python3 shell/scripts/test_fileop.py
    python3 shell/scripts/test_extras.py

## License

GPL-3.0-only, the same as Caelestia's shell. See [LICENSE](LICENSE).
