# SPDX-License-Identifier: GPL-3.0-or-later
"""Record successful file opens under the installed toolchain during a build."""

import argparse
import csv
import ctypes
import os
from pathlib import Path
import select
import stat
import struct
import subprocess
import sys
import time


IN_OPEN = 0x20
IN_Q_OVERFLOW = 0x4000
IN_IGNORED = 0x8000
IN_ISDIR = 0x40000000
EVENT = struct.Struct("iIII")


def fail(error):
    raise error


def watch(root, fd, libc):
    # Watch the real directories once. Vivado/data and Vivado/tps are symlinks.
    directories = {}
    for path, _, _ in os.walk(root, onerror=fail):
        wd = libc.inotify_add_watch(fd, os.fsencode(path), IN_OPEN)
        if wd < 0:
            err = ctypes.get_errno()
            raise OSError(err, os.strerror(err), path)
        directories[wd] = Path(path).relative_to(root)
    if not directories:
        raise RuntimeError(f"No directories found under {root}")
    return directories


def drain(fd, directories, seen, log):
    while True:
        try:
            data = os.read(fd, 256 * 1024)
        except BlockingIOError:
            return
        pos = 0
        while pos < len(data):
            wd, mask, _, size = EVENT.unpack_from(data, pos)
            pos += EVENT.size
            if mask & (IN_Q_OVERFLOW | IN_IGNORED):
                raise RuntimeError("Incomplete trace: inotify queue overflow or watch lost")
            if mask & IN_OPEN and not mask & IN_ISDIR:
                name = os.fsdecode(data[pos:pos + size].rstrip(b"\0"))
                path = directories[wd] / name
                if path not in seen:
                    seen.add(path)
                    print(time.time_ns(), "OPEN", path, sep="\t", file=log)
            pos += size


def trace(root, out, command):
    complete = out / "exit"
    complete.unlink(missing_ok=True)
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
    if fd < 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))
    try:
        directories = watch(root, fd, libc)
        print(f"Watching {len(directories)} directories under {root}", flush=True)
        seen = set()
        with (out / "files.tsv").open("w", buffering=1) as log:
            print("observed_ns\toperation\tvivado_relative_path", file=log)
            with subprocess.Popen(command) as child:
                while child.poll() is None:
                    if select.select([fd], [], [], 0.25)[0]:
                        drain(fd, directories, seen, log)
                drain(fd, directories, seen, log)
        print(f"Observed {len(seen)} distinct files, exit {child.returncode}", flush=True)
        complete.write_text(f"{child.returncode}\n")
        return child.returncode
    finally:
        os.close(fd)


def report(root, out, traces):
    """Compare the union of complete traces with the same image's regular files."""
    opened = {}
    for folder in map(Path, traces):
        status = int((folder / "exit").read_text())
        if status:
            print(f"Warning: {folder.name} exited with status {status}", file=sys.stderr)
        with (folder / "files.tsv").open() as stream:
            for row in csv.DictReader(stream, delimiter="\t"):
                opened.setdefault(row["vivado_relative_path"], set()).add(folder.name)

    files = {}
    for path, _, names in os.walk(root, onerror=fail):
        for name in names:
            file = Path(path) / name
            info = file.lstat()
            if stat.S_ISREG(info.st_mode):
                files[str(file.relative_to(root))] = info
    missing = opened.keys() - files.keys()
    if missing or not opened:
        raise ValueError(f"Check image and traces: {len(opened)} paths, {len(missing)} missing")

    out.mkdir(parents=True, exist_ok=True)
    for title, paths in (("opened", opened.keys()), ("unopened", files.keys() - opened.keys())):
        size = 0
        with (out / (title + ".tsv")).open("w") as stream:
            table = csv.writer(stream, delimiter="\t", lineterminator="\n")
            table.writerow(["bytes", "allocated_bytes", "vivado_relative_path", "builds"])
            for path in sorted(paths, key=lambda p: (-files[p].st_size, p)):
                info = files[path]
                size += info.st_size
                table.writerow([info.st_size, info.st_blocks * 512, path,
                                ",".join(sorted(opened.get(path, ())))])
        print(f"{title}: {len(paths):,} files, {size:,} bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", action="store_true", help="summarize trace directories")
    parser.add_argument("root", type=Path, help="directory being monitored")
    parser.add_argument("out", type=Path, help="output directory")
    parser.add_argument("args", nargs=argparse.REMAINDER, help="command or trace directories")
    args = parser.parse_args()
    if not args.args:
        parser.error("provide a build command or trace directories")
    if args.report:
        report(args.root, args.out, args.args)
    else:
        sys.exit(trace(args.root, args.out, args.args))
