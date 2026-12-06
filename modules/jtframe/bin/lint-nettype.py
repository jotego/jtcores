# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 6-12-2026

import os
from pathlib import Path
import re
import subprocess
import sys


DIRECTIVE = "`default_nettype"
HDL_TOKEN = re.compile(
    rb'//[^\n]*|/\*.*?\*/'
    rb'|"(?:\\.|[^"\\])*"|\\\S+'
    rb'|(?P<directive>`default_nettype)(?![A-Za-z0-9_$])',
    re.DOTALL,
)


def main(root):
    candidates = subprocess.run(
        [
            "git", "grep", "--no-recurse-submodules", "-zlF", "-e", DIRECTIVE,
            "--", "*.v", "*.sv", "*.vh", "*.svh", "*.inc",
            ":(exclude)modules/jtframe/hdl/analogizer/pcengine_game_controller_multitap.v",
        ],
        cwd=root,
        stdout=subprocess.PIPE,
    )
    if candidates.returncode == 1:
        return 0
    candidates.check_returncode()

    failed = False
    for path in candidates.stdout.split(b"\0")[:-1]:
        filename = os.fsdecode(path)
        source = (root / filename).read_bytes()
        for token in HDL_TOKEN.finditer(source):
            if token.group("directive"):
                line = source.count(b"\n", 0, token.start()) + 1
                print(
                    f"{filename}:{line}: error: remove {DIRECTIVE} and declare nets explicitly",
                    file=sys.stderr,
                )
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
