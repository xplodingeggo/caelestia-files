#!/usr/bin/env python3
"""Video thumbnails in the shared freedesktop cache, so other apps reuse them.

Reads one path per line on stdin and prints {"path", "thumb"} for each.
"""
import hashlib
import json
import os
import pathlib
import subprocess
import sys


def thumbnail(path):
    """Return the thumbnail file for path, making it if needed; "" if it cannot be made."""
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    name = hashlib.md5(pathlib.Path(path).absolute().as_uri().encode()).hexdigest() + ".png"
    target = os.path.join(cache, "thumbnails", "large", name)
    failed = os.path.join(cache, "thumbnails", "fail", "caelestia-files", name)
    modified = os.path.getmtime(path)
    for candidate, result in ((target, target), (failed, "")):
        if os.path.exists(candidate) and os.path.getmtime(candidate) >= modified:
            return result
    os.makedirs(os.path.dirname(target), mode=0o700, exist_ok=True)
    partial = f"{target}.{os.getpid()}.png"
    # A few seconds in skips black intros; short clips need the first frame.
    for start in ("5", "0"):
        try:
            subprocess.run(
                ["ffmpeg", "-v", "error", "-nostdin", "-y", "-ss", start, "-i", "file:" + path,
                 "-frames:v", "1", "-vf", "scale=256:256:force_original_aspect_ratio=decrease", partial],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20, check=True)
        except (subprocess.SubprocessError, OSError):
            continue
        if os.path.exists(partial):
            os.replace(partial, target)
            return target
    if os.path.exists(partial):
        os.remove(partial)
    os.makedirs(os.path.dirname(failed), mode=0o700, exist_ok=True)
    open(failed, "w").close()
    return ""


if __name__ == "__main__":
    for line in iter(sys.stdin.readline, ""):
        path = line.rstrip("\n")
        try:
            result = thumbnail(path)
        except OSError:
            result = ""
        print(json.dumps({"path": path, "thumb": result}), flush=True)
