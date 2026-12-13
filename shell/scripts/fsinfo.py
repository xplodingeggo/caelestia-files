#!/usr/bin/env python3
"""Read-only queries for the explorer. Every command prints JSON lines.

usage: fsinfo.py list DIR [--hidden]
       fsinfo.py search DIR QUERY [--hidden]
       fsinfo.py trash
       fsinfo.py drives
       fsinfo.py apps FILE
       fsinfo.py launch APP_ID FILE
       fsinfo.py props PATH...
       fsinfo.py clipboard
"""
import grp
import json
import os
import pwd
import stat
import subprocess
import sys
import time
import urllib.parse

from gi.repository import Gio

SEARCH_LIMIT = 500
SKIP = {"/proc", "/sys", "/dev", "/run"}
NOT_BROWSABLE = {"swap", "squashfs", "linux_raid_member", "LVM2_member", "zfs_member", "crypto_LUKS", "BitLocker"}


def emit(data):
    print(json.dumps(data), flush=True)


def mime_of(path, is_dir):
    if is_dir:
        return "inode/directory"
    return Gio.content_type_guess(path, None)[0]


def entry(path, name):
    info = os.lstat(path)
    link = stat.S_ISLNK(info.st_mode)
    if link:
        try:
            info = os.stat(path)
        except OSError:
            pass  # dangling link
    is_dir = stat.S_ISDIR(info.st_mode)
    return {"name": name, "path": path, "isDir": is_dir, "isLink": link,
            "size": info.st_size, "mtime": info.st_mtime, "mime": mime_of(path, is_dir)}


def list_dir(directory, hidden):
    entries = []
    with os.scandir(directory) as scan:
        for item in scan:
            if hidden or not item.name.startswith("."):
                try:
                    entries.append(entry(item.path, item.name))
                except OSError:
                    continue
    emit({"entries": entries})


def search(directory, query, hidden):
    query = query.casefold()
    batch, found, last = [], 0, time.monotonic()
    for root, dirs, files in os.walk(directory):
        dirs[:] = [d for d in dirs
                   if (hidden or not d.startswith(".")) and os.path.join(root, d) not in SKIP]
        for name in dirs + files:
            if query in name.casefold() and (hidden or not name.startswith(".")):
                try:
                    batch.append(entry(os.path.join(root, name), name))
                    found += 1
                except OSError:
                    continue
            if found >= SEARCH_LIMIT:
                emit({"entries": batch})
                emit({"done": True, "truncated": True})
                return
        if batch and time.monotonic() - last > 0.3:
            emit({"entries": batch})
            batch, last = [], time.monotonic()
    emit({"entries": batch})
    emit({"done": True, "truncated": False})


def trash():
    root = Gio.File.new_for_uri("trash:///")
    query = "standard::*,trash::orig-path,trash::deletion-date"
    entries = []
    for info in root.enumerate_children(query, Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, None):
        orig = info.get_attribute_byte_string("trash::orig-path") or info.get_name()
        deleted = info.get_attribute_string("trash::deletion-date") or ""
        try:
            when = time.mktime(time.strptime(deleted[:19], "%Y-%m-%dT%H:%M:%S"))
        except ValueError:
            when = 0
        is_dir = info.get_file_type() == Gio.FileType.DIRECTORY
        uri = root.get_child(info.get_name()).get_uri()
        entries.append({"name": os.path.basename(orig), "path": uri, "orig": orig,
                        "isDir": is_dir, "isLink": False, "size": info.get_size(),
                        "mtime": when, "mime": mime_of(orig, is_dir)})
    emit({"entries": entries})


def drives():
    out = subprocess.run(
        ["lsblk", "-J", "-o", "NAME,PATH,LABEL,MOUNTPOINTS,FSTYPE,SIZE,TYPE,PARTTYPENAME"],
        capture_output=True, text=True, check=True).stdout
    found = []

    def walk(device):
        for child in device.get("children", []):
            walk(child)
        fstype = device.get("fstype")
        if not fstype or fstype in NOT_BROWSABLE or device.get("type") == "loop":
            return
        mounts = [m for m in device.get("mountpoints", []) if m]
        if any(m.startswith(("/boot", "/efi", "[")) for m in mounts):
            return
        kind = device.get("parttypename") or ""
        if not mounts and any(word in kind for word in ("EFI", "recovery", "reserved")):
            return
        mount = min(mounts, key=len) if mounts else ""
        if mount == "/":
            name = "System"
        else:
            name = device.get("label") or os.path.basename(mount) or f"{device['size']} drive"
        found.append({"name": name, "device": device["path"], "mount": mount, "size": device["size"]})

    for device in json.loads(out)["blockdevices"]:
        walk(device)
    found.sort(key=lambda drive: drive["mount"] != "/")  # System first, rest as found
    emit({"drives": found})


def apps(path):
    content = mime_of(path, os.path.isdir(path))
    default = Gio.AppInfo.get_default_for_type(content, False)
    infos = Gio.AppInfo.get_all_for_type(content)
    if content.startswith("text/"):
        infos += Gio.AppInfo.get_all_for_type("text/plain")
    if default:
        infos.insert(0, default)
    seen, result = set(), []
    for app in infos:
        if app.get_id() and app.get_id() not in seen:
            seen.add(app.get_id())
            result.append({"id": app.get_id(), "name": app.get_display_name()})
    emit({"apps": result})


def launch(app_id, path):
    app = next(a for a in Gio.AppInfo.get_all() if a.get_id() == app_id)
    filename = app.get_filename()
    os.execvp("gio", ["gio", "launch", filename, path])


def props(paths):
    first = paths[0]
    info = os.lstat(first)
    single = len(paths) == 1
    is_dir = stat.S_ISDIR(info.st_mode)
    rows = []
    if single:
        kind = Gio.content_type_get_description(mime_of(first, is_dir))
        if stat.S_ISLNK(info.st_mode):
            kind = f"Link to {os.readlink(first)}"
        try:
            owner = f"{pwd.getpwuid(info.st_uid).pw_name}:{grp.getgrgid(info.st_gid).gr_name}"
        except KeyError:
            owner = f"{info.st_uid}:{info.st_gid}"
        stamp = lambda t: time.strftime("%Y-%m-%d %H:%M", time.localtime(t))
        rows = [["Name", os.path.basename(first) or "/"], ["Location", os.path.dirname(first)],
                ["Type", kind], ["Modified", stamp(info.st_mtime)], ["Opened", stamp(info.st_atime)],
                ["Permissions", stat.filemode(info.st_mode)], ["Owner", owner]]
    else:
        rows = [["Selected", f"{len(paths)} items"], ["Location", os.path.dirname(first)]]
    total, count, last = 0, 0, 0.0

    def report(done):
        size = f"{total:,} bytes ({human(total)})" + ("" if done else " ...")
        extra = [["Size", size]]
        if is_dir or not single:
            extra.append(["Contains", f"{count:,} files"])
        emit({"rows": rows + extra})

    for path in paths:
        if os.path.isdir(path) and not os.path.islink(path):
            for root, _, files in os.walk(path):
                for name in files:
                    try:
                        total += os.lstat(os.path.join(root, name)).st_size
                        count += 1
                    except OSError:
                        pass
                if time.monotonic() - last > 0.3:
                    last = time.monotonic()
                    report(False)
        else:
            total += os.lstat(path).st_size
            count += 1
    report(True)


def human(size):
    for unit in ("B", "KiB", "MiB", "GiB"):
        if size < 1024:
            return f"{size:.0f} {unit}" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024
    return f"{size:.1f} TiB"


def parse_clipboard(kind, data, kde_cut):
    """Return (local paths, is_cut) from a file clipboard in either convention."""
    lines = data.replace("\r", "").split("\n")
    cut = kde_cut.strip() == "1"
    if kind == "x-special/gnome-copied-files" and lines:
        cut = lines.pop(0) == "cut"
    paths = [urllib.parse.unquote(line[7:]) for line in lines if line.startswith("file:///")]
    return paths, cut


def paste_data(kind):
    return subprocess.run(["wl-paste", "-n", "-t", kind], capture_output=True, text=True,
                          errors="replace", timeout=5).stdout


def clipboard():
    kinds = subprocess.run(["wl-paste", "-l"], capture_output=True, text=True, timeout=5).stdout.split()
    paths, cut = [], False
    for kind in ("x-special/gnome-copied-files", "text/uri-list"):
        if kind in kinds:
            flag = "application/x-kde-cutselection"
            paths, cut = parse_clipboard(kind, paste_data(kind), paste_data(flag) if flag in kinds else "")
            break
    emit({"paths": paths, "cut": cut})


def main(argv):
    command, args = argv[0], argv[1:]
    hidden = "--hidden" in args
    if command == "list":
        list_dir(args[0], hidden)
    elif command == "search":
        search(args[0], args[1], hidden)
    elif command == "trash":
        trash()
    elif command == "drives":
        drives()
    elif command == "apps":
        apps(args[0])
    elif command == "launch":
        launch(args[0], args[1])
    elif command == "props":
        props(args)
    elif command == "clipboard":
        clipboard()


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except OSError as err:
        print(err, file=sys.stderr)
        sys.exit(1)
