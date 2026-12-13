#!/usr/bin/env python3
"""File operations for the explorer. Nothing here ever overwrites a file.

usage: fileop.py copy|move DESTDIR SRC...
       fileop.py rename SRC NEWNAME
       fileop.py mkdir DIR NAME
       fileop.py trash|delete SRC...
       fileop.py restore TRASH_URI...
       fileop.py emptytrash
       fileop.py extract ARCHIVE...
       fileop.py compress FORMAT LEVEL DESTDIR SRC...
       fileop.py undo JOURNAL_JSON

Stdout carries JSON lines: {"done", "total"} progress, then {"undo": [...]}.
SIGTERM cancels: the item being written is removed, finished items stay.
"""
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import time
import zipfile

CHUNK = 1024 * 1024


class Cancelled(BaseException):
    pass


def emit(data):
    print(json.dumps(data), flush=True)


class Progress:
    def __init__(self, total):
        self.total, self.done, self.last = total, 0, 0.0

    def __call__(self, size):
        self.done += size
        if time.monotonic() - self.last > 0.1:
            self.last = time.monotonic()
            emit({"done": self.done, "total": self.total})


def free_path(directory, name, is_dir):
    """Return a path in directory for name that does not exist yet."""
    path = os.path.join(directory, name)
    stem, ext = (name, "") if is_dir else os.path.splitext(name)
    n = 1
    while os.path.lexists(path):
        tag = "copy" if n == 1 else f"copy {n}"
        path = os.path.join(directory, f"{stem} ({tag}){ext}")
        n += 1
    return path


def valid_name(name):
    if name in ("", ".", "..") or "/" in name:
        raise OSError(f"invalid name: {name!r}")
    return name


def tree_size(path):
    info = os.lstat(path)
    if not stat.S_ISDIR(info.st_mode):
        return info.st_size if stat.S_ISREG(info.st_mode) else 0
    total = 0
    with os.scandir(path) as entries:
        for entry in entries:
            total += tree_size(entry.path)
    return total


def remove(path):
    if os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path)
    else:
        os.remove(path)


def copy_tree(src, dst, tick):
    mode = os.lstat(src).st_mode
    if stat.S_ISLNK(mode):
        os.symlink(os.readlink(src), dst)
        return
    if stat.S_ISDIR(mode):
        os.mkdir(dst)
        with os.scandir(src) as entries:
            for entry in entries:
                copy_tree(entry.path, os.path.join(dst, entry.name), tick)
    elif stat.S_ISREG(mode):
        with open(src, "rb") as source, open(dst, "xb") as target:
            while chunk := source.read(CHUNK):
                target.write(chunk)
                tick(len(chunk))
    else:
        raise OSError(f"{src}: not a regular file")
    try:
        shutil.copystat(src, dst)
    except OSError:
        pass  # NTFS and FAT drives refuse some metadata


def copy_guarded(src, dst, tick):
    """Copy src to the not-yet-existing dst, leaving nothing behind on failure."""
    if os.path.lexists(dst):
        raise OSError(f"{dst} already exists")
    try:
        copy_tree(src, dst, tick)
    except BaseException:
        if os.path.lexists(dst):
            remove(dst)
        raise


def move_to(src, target, tick):
    if os.path.lexists(target):
        raise OSError(f"{target} already exists")
    if os.lstat(src).st_dev == os.stat(os.path.dirname(target)).st_dev:
        os.rename(src, target)
    else:
        copy_guarded(src, target, tick)
        remove(src)


def transfer(op, dest, sources, journal, errors):
    plan = []
    for src in sources:
        try:
            src = os.path.abspath(src)
            if not os.path.lexists(src):
                raise OSError(f"{src}: not found")
            is_dir = os.path.isdir(src) and not os.path.islink(src)
            if op == "move" and os.path.realpath(os.path.dirname(src)) == os.path.realpath(dest):
                continue
            real = os.path.realpath(src)
            if is_dir and os.path.commonpath([real, os.path.realpath(dest)]) == real:
                raise OSError(f"cannot {op} {src} into itself")
            needs_data = op == "copy" or os.lstat(src).st_dev != os.stat(dest).st_dev
            plan.append((src, is_dir, tree_size(src) if needs_data else 0))
        except OSError as err:
            errors.append(str(err))
    tick = Progress(sum(size for _, _, size in plan))
    for src, is_dir, _ in plan:
        try:
            target = free_path(dest, os.path.basename(src), is_dir)
            if op == "move":
                move_to(src, target, tick)
                journal.append({"op": "moved", "from": target, "to": src})
            else:
                copy_guarded(src, target, tick)
                journal.append({"op": "created", "path": target})
        except (OSError, shutil.Error) as err:
            errors.append(str(err))


def gio(*args):
    result = subprocess.run(["gio", *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise OSError(result.stderr.strip())


def trashed_uri(orig):
    """URI of the most recently trashed item that came from orig."""
    from gi.repository import Gio

    found = []
    query = "standard::name,trash::orig-path,trash::deletion-date"
    for info in Gio.File.new_for_uri("trash:///").enumerate_children(query, 0, None):
        if info.get_attribute_byte_string("trash::orig-path") == orig:
            child = Gio.File.new_for_uri("trash:///").get_child(info.get_name())
            found.append((info.get_attribute_string("trash::deletion-date") or "", child.get_uri()))
    if not found:
        raise OSError(f"{orig}: not in the trash")
    return max(found)[1]


def archive_stem(path):
    name = os.path.basename(path)
    stem = os.path.splitext(name)[0]
    if stem.endswith(".tar"):
        stem = stem[:-4]
    return stem or name


def extract(archive, journal):
    archive = os.path.abspath(archive)
    target = free_path(os.path.dirname(archive), archive_stem(archive), True)
    os.mkdir(target)
    process = None
    try:
        process = subprocess.Popen(
            ["bsdtar", "-xf", archive, "-C", target, "--no-same-owner"],
            stdin=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        error = process.communicate()[1]
        if process.returncode != 0:
            raise OSError(f"{os.path.basename(archive)}: {error.strip()}")
    except BaseException:
        if process and process.poll() is None:
            process.kill()
            process.wait()
        shutil.rmtree(target, ignore_errors=True)
        raise
    journal.append({"op": "created", "path": target})


def archive_base(path):
    """Name for an archive made from one item: files lose their extension."""
    name = os.path.basename(path.rstrip("/")) or "/"
    if os.path.isdir(path) and not os.path.islink(path):
        return name
    stem = os.path.splitext(name)[0]
    return stem or name


def free_archive_path(directory, base, suffix):
    """Return directory/base+suffix, adding (copy) instead of overwriting."""
    path = os.path.join(directory, base + suffix)
    n = 1
    while os.path.lexists(path):
        tag = "copy" if n == 1 else f"copy {n}"
        path = os.path.join(directory, f"{base} ({tag}){suffix}")
        n += 1
    return path


def archive_names(sources):
    """One top-level name per source, made unique for several sources."""
    used, names = set(), []
    for src in sources:
        name = os.path.basename(src.rstrip("/")) or "/"
        if name in used:
            parent = os.path.basename(os.path.dirname(src.rstrip("/"))) or "root"
            name = f"{parent}/{name}"
        candidate, n = name, 2
        while candidate in used:
            candidate = f"{name} ({n})"
            n += 1
        used.add(candidate)
        names.append(candidate)
    return names


class CountingReader:
    """File wrapper that reports every byte read, for the progress bar."""

    def __init__(self, file, tick):
        self.file, self.tick = file, tick

    def read(self, size=-1):
        data = self.file.read(size)
        self.tick(len(data))
        return data


def add_tar(tar, path, arcname, tick):
    info = tar.gettarinfo(path, arcname)
    if info.isreg():
        with open(path, "rb") as source:
            tar.addfile(info, CountingReader(source, tick))
    else:
        tar.addfile(info)
    if info.isdir():
        with os.scandir(path) as entries:
            for entry in sorted(entries, key=lambda e: e.name):
                add_tar(tar, entry.path, arcname.rstrip("/") + "/" + entry.name, tick)


def add_zip(zf, path, arcname, tick):
    if os.path.isdir(path) and not os.path.islink(path):
        zf.write(path, arcname)
        with os.scandir(path) as entries:
            for entry in sorted(entries, key=lambda e: e.name):
                add_zip(zf, entry.path, arcname.rstrip("/") + "/" + entry.name, tick)
    elif os.path.isfile(path):
        info = zipfile.ZipInfo.from_file(path, arcname)
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(path, "rb") as source, zf.open(info, "w") as target:
            while chunk := source.read(CHUNK):
                target.write(chunk)
                tick(len(chunk))
    elif os.path.islink(path):
        raise OSError(f"{path}: a zip cannot hold a link to a folder")


def compress(fmt, level, dest, sources, journal, errors):
    if fmt not in ("tar.gz", "zip"):
        raise OSError(f"unknown format: {fmt}")
    if not 0 <= level <= 9:
        raise OSError(f"invalid compression level: {level}")
    if not sources:
        raise OSError("nothing to compress")
    dest = os.path.abspath(dest)
    sources = [os.path.abspath(src) for src in sources]
    for src in sources:
        if not os.path.lexists(src):
            raise OSError(f"{src}: not found")
    base = archive_base(sources[0]) if len(sources) == 1 else "Archive"
    target = free_archive_path(dest, base, "." + fmt)
    tick = Progress(sum(tree_size(src) for src in sources))
    names = archive_names(sources)
    try:
        if fmt == "tar.gz":
            with tarfile.open(target, "w:gz", compresslevel=level) as tar:
                for src, name in zip(sources, names):
                    add_tar(tar, src, name, tick)
        else:
            with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=level) as zf:
                for src, name in zip(sources, names):
                    try:
                        add_zip(zf, src, name, tick)
                    except OSError as err:
                        errors.append(f"{os.path.basename(src)}: {err}")
    except BaseException:
        if os.path.lexists(target):
            os.remove(target)
        raise
    journal.append({"op": "created", "path": target})


def undo(steps, errors):
    for step in reversed(steps):
        try:
            if step["op"] == "created":
                gio("trash", "--", step["path"])
            elif step["op"] == "moved":
                move_to(step["from"], step["to"], Progress(0))
            elif step["op"] == "trashed":
                gio("trash", "--restore", trashed_uri(step["orig"]))
        except OSError as err:
            errors.append(str(err))


def each(items, errors, action):
    for item in items:
        try:
            action(item)
        except (OSError, shutil.Error) as err:
            errors.append(str(err))


def main(argv, journal, errors):
    op, args = argv[0], argv[1:]
    if op in ("copy", "move"):
        transfer(op, os.path.abspath(args[0]), args[1:], journal, errors)
    elif op == "rename":
        src = os.path.abspath(args[0])
        target = os.path.join(os.path.dirname(src), valid_name(args[1]))
        if os.path.lexists(target):
            raise OSError(f"{args[1]} already exists")
        os.rename(src, target)
        journal.append({"op": "moved", "from": target, "to": src})
    elif op == "mkdir":
        path = os.path.join(os.path.abspath(args[0]), valid_name(args[1]))
        os.mkdir(path)
        journal.append({"op": "created", "path": path})
    elif op == "trash":
        def trash(path):
            gio("trash", "--", os.path.abspath(path))
            journal.append({"op": "trashed", "orig": os.path.abspath(path)})
        each(args, errors, trash)
    elif op == "delete":
        each(args, errors, lambda p: gio("remove", p) if p.startswith("trash:") else remove(p))
    elif op == "restore":
        each(args, errors, lambda uri: gio("trash", "--restore", uri))
    elif op == "emptytrash":
        gio("trash", "--empty")
    elif op == "extract":
        each(args, errors, lambda p: extract(p, journal))
    elif op == "compress":
        if len(args) < 3:
            raise OSError("usage: compress FORMAT LEVEL DESTDIR SRC...")
        try:
            level = int(args[1])
        except ValueError:
            raise OSError(f"invalid compression level: {args[1]!r}")
        compress(args[0], level, args[2], args[3:], journal, errors)
    elif op == "undo":
        undo(json.loads(args[0]), errors)
    else:
        errors.append(f"unknown operation: {op}")


if __name__ == "__main__":
    def cancel(*_):
        raise Cancelled

    signal.signal(signal.SIGTERM, cancel)
    journal, errors = [], []
    try:
        main(sys.argv[1:], journal, errors)
    except Cancelled:
        errors.append("Cancelled")
    except (OSError, shutil.Error) as err:
        errors.append(str(err))
    emit({"undo": journal})
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
