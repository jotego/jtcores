#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Stage a standalone Game Bub Rev 4 Mill project from JTFRAME sources."""
import hashlib
import json
import os
from pathlib import Path
import shutil
from string import Template
import subprocess
import sys
import tarfile
import tempfile

TARGET = Path(__file__).resolve().parent
ROOT = Path(os.environ["JTROOT"])
JTFRAME = ROOT / "modules/jtframe"
REVISION = "ea5a519d1597132caa181773ce7eb85b52085e50"
TREE_HASH = "0a32ffbaf35da92650d7e5eefec6137c7a7c41c9beac55178df46a2f0222dbf4"


def check_framework(root):
    digest = hashlib.sha256()
    for path in sorted(root.rglob("*")):
        if path.is_file() and ".git" not in path.relative_to(root).parts:
            digest.update(path.relative_to(root).as_posix().encode() + b"\0")
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    if digest.hexdigest() != TREE_HASH:
        sys.exit(f"Expected unmodified gamebub/framework {REVISION} in {root}")


def framework(dest):
    if dest.exists():
        check_framework(dest)
        return
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        temp = Path(temp)
        if "GAMEBUB_FRAMEWORK" in os.environ:
            src = Path(os.environ["GAMEBUB_FRAMEWORK"])
            shutil.copytree(src, temp / "framework", ignore=shutil.ignore_patterns(".git"))
            src = temp / "framework"
        else:
            with tempfile.TemporaryFile() as archive:
                subprocess.run(["gh", "api", f"repos/gamebub/framework/tarball/{REVISION}"],
                               stdout=archive, check=True)
                archive.seek(0)
                with tarfile.open(fileobj=archive) as tar:
                    tar.extractall(temp, filter="data")
            src, = temp.iterdir()
        check_framework(src)
        src.rename(dest)


def stage_rtl(core, work, rtl):
    def jtframe(*args):
        return subprocess.check_output(["jtframe", *args, core, "-t", "gamebub"],
                                       cwd=work, text=True)

    macros = {}
    for line in jtframe("cfgstr", "-o", "iverilog").splitlines():
        if line.startswith("+define+"):
            key, value = line[8:].split("=", 1)
            macros[key] = value
    if macros["JTFRAME_MCLK"] != "48000000" or macros["JTFRAME_COLORW"] != "4":
        sys.exit("The initial Rev 4 profile requires 48 MHz and RGB444")
    jtframe("mem", "--local")
    jtframe("files", "plain", "--local")
    rtl.mkdir()
    # Edalize scans rtl recursively. Stage only resolved sources, mark Verilog
    # fragments as headers and give each compilation unit the same definitions.
    (rtl / "jtframe_defs.svh").write_text(
        "`ifndef JTFRAME_GAMEBUB_DEFS\n`define JTFRAME_GAMEBUB_DEFS\n" +
        "".join(f"`define {k} {v}\n" for k, v in sorted(macros.items())) + "`endif\n")
    for line in (work / "files").read_text().splitlines():
        src = ROOT / line
        # The platform supplies its own board and does not instantiate the
        # cheat processor. The latter requires ordered VHDL package imports.
        if src == JTFRAME / "hdl/jtframe_board.v" or src.parent == JTFRAME / "hdl/cpu/pauloblaze":
            continue
        if src.suffix in (".sv", ".v"):
            out = rtl / src.with_suffix(".sv").name
            if out.exists():
                sys.exit(f"Duplicate RTL basename {out.name}")
            out.write_bytes(b'`include "jtframe_defs.svh"\n' + src.read_bytes())
        elif src.suffix in (".vhd", ".vhdl"):
            shutil.copy2(src, rtl)
        else:
            sys.exit(f"Unhandled source {src}")
    inc = JTFRAME / "hdl/inc"
    for pattern in ("*.inc", "*.vh"):
        for header in inc.glob(pattern):
            shutil.copy2(header, rtl)
    shutil.copy2(inc / "jtframe_game_instance.v", rtl / "jtframe_game_instance.vh")
    shutil.copy2(work / "mem_ports.inc", rtl)
    for coeff in (JTFRAME / "hdl/sound").glob("*.hex"):
        shutil.copy2(coeff, rtl)
    for key in ("JTFRAME_WIDTH", "JTFRAME_HEIGHT"):
        macros[key] = int(macros[key].split("'d")[-1])
    return macros


def generate(core, project):
    if core != "gng":
        sys.exit("Game Bub Rev 4 currently supports gng only")
    project.mkdir(parents=True, exist_ok=True)
    framework(project / "framework")
    with tempfile.TemporaryDirectory(dir=project) as temp:
        work = Path(temp)
        macros = stage_rtl(core, work, work / "rtl")
        rtl = project / "rtl"
        if rtl.exists():
            if not (rtl / "jtframe_defs.svh").is_file():
                sys.exit(f"Refusing to replace unmanaged directory {rtl}")
            rtl.rename(work / "previous")
        (work / "rtl").rename(rtl)
    chisel = project / "chisel/src"
    chisel.mkdir(parents=True, exist_ok=True)
    template = Template((TARGET / "JTCore.scala.in").read_text())
    (chisel / "JTCore.scala").write_text(template.substitute(macros))
    shutil.copy2(TARGET / "build.mill", project)
    shutil.copy2(project / "framework/mill", project)
    shutil.copy2(TARGET / "build.sh", project)
    shutil.copy2(TARGET / "README.md", project)
    shutil.copy2(ROOT / "LICENSE", project)
    metadata = project / "metadata"
    metadata.mkdir(exist_ok=True)
    info = {"id": "JTFRAME.GNG", "name": "Ghosts 'n Goblins", "author": "Jotego"}
    bit = {"target": "gamebub_rev4", "filename": "JTCore-gamebub_rev4.bit"}
    rom = {"id": 0, "label": "GNG ROM", "extensions": ["rom"], "user_selected": True,
           "read_only": True, "address": "0x10000000", "max_size": "0x60000",
           "max_transfer_speed": 2000}
    for name, obj in {
        "core": {"min_firmware": "1.1.0", "metadata": info, "bitstreams": [bit]},
        "files": {"files": [rom]},
    }.items():
        (metadata / f"{name}.json").write_text(json.dumps(obj, indent=2) + "\n")
    print(f"Generated {project} using gamebub/framework {REVISION}", flush=True)


if __name__ == "__main__":
    core, builddir, release, nocopy = sys.argv[1:]
    project = Path(builddir).resolve()
    generate(core, project)
    if shutil.which("vivado") and not os.getenv("GAMEBUB_GENERATE_ONLY"):
        dest = project if nocopy == "1" else Path(release).resolve() / "gamebub"
        subprocess.run(["./build.sh", dest], cwd=project, check=True)
    else:
        print("Source generation only. Run ./build.sh from the project with Vivado on PATH.")
