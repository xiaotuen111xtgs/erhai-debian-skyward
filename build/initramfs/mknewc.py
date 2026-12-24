#!/usr/bin/env python3
"""Pack a directory as a deterministic newc cpio with explicit dev nodes."""
import os
import stat
import sys
from pathlib import Path

def newc_entry(name, mode, data=b"", rdev=(0, 0), ino=1):
    name_b = name.encode() + b"\0"
    fields = (ino, mode, 0, 0, 2 if stat.S_ISDIR(mode) else 1, 0, len(data), 0, 0, rdev[0], rdev[1], len(name_b), 0)
    hdr = b"070701" + b"".join(f"{v:08x}".encode() for v in fields)
    out = hdr + name_b
    out += b"\0" * (-len(out) % 4)
    out += data
    out += b"\0" * (-len(out) % 4)
    return out

def main(root, out):
    root = Path(root)
    entries = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort(); filenames.sort()
        rel = Path(dirpath).relative_to(root)
        if str(rel) != ".":
            p = root / rel
            entries.append((rel.as_posix(), stat.S_IFDIR | 0o755, b"", (0, 0)))
        for name in filenames:
            p = root / rel / name
            relp = p.relative_to(root).as_posix()
            st = p.lstat()
            if stat.S_ISLNK(st.st_mode):
                entries.append((relp, stat.S_IFLNK | 0o777, os.readlink(p).encode(), (0, 0)))
            elif stat.S_ISREG(st.st_mode):
                entries.append((relp, stat.S_IFREG | stat.S_IMODE(st.st_mode), p.read_bytes(), (0, 0)))
    # explicit early console nodes
    entries += [("dev/console", stat.S_IFCHR | 0o600, b"", (5, 1)), ("dev/null", stat.S_IFCHR | 0o666, b"", (1, 3))]
    # de-duplicate, sorted, with directories before children
    seen = set(); ordered = []
    for name, mode, data, rdev in sorted(entries, key=lambda e: (e[0].count("/"), e[0])):
        if name in seen: continue
        seen.add(name); ordered.append((name, mode, data, rdev))
    out = Path(out)
    with out.open("wb") as f:
        for i, (name, mode, data, rdev) in enumerate(ordered, 1):
            f.write(newc_entry(name, mode, data, rdev, i))
        f.write(newc_entry("TRAILER!!!", 0, b"", (0, 0), len(ordered) + 1))
    print(f"{out}: {len(ordered)} entries, {out.stat().st_size} bytes")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
