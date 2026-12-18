#!/usr/bin/env python3
"""Generate an mpv.dll import-library .def from a libmpv binary's exports.

Desktop packaging renames libmpv-2.dll -> mpv.dll so the Android library's
System.loadLibrary("mpv") finds it; player.dll must then import "mpv.dll".
gendef is not available on Ubuntu CI runners, so parse objdump -p output
(the [Name Pointer/Ordinal] table) instead.

Usage: gen_mpv_def.py <libmpv.dll> <out.def> [objdump-exe]
"""

import re
import subprocess
import sys


def main() -> int:
    dll, out = sys.argv[1], sys.argv[2]
    objdump = sys.argv[3] if len(sys.argv) > 3 else "objdump"
    text = subprocess.run(
        [objdump, "-p", dll], capture_output=True, text=True, check=True
    ).stdout

    started = False
    names: list[str] = []
    for line in text.splitlines():
        if "[Name Pointer/Ordinal]" in line:
            started = True
            continue
        if not started:
            continue
        m = re.match(r"\s*\[\s*\d+\]\s+\+base\[\s*\d+\]\s+\S+\s+(\S+)\s*$", line)
        if m:
            names.append(m.group(1))

    if not names:
        print("error: no exports parsed from objdump output", file=sys.stderr)
        return 1

    with open(out, "w") as f:
        f.write("LIBRARY mpv.dll\nEXPORTS\n")
        for name in names:
            f.write(f"    {name}\n")
    print(f"wrote {len(names)} exports to {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
