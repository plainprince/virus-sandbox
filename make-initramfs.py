#!/usr/bin/env python3
"""Build a minimal gzipped initramfs (newc cpio) containing busybox, /init and payload files."""
import gzip
import os
import stat
import sys

init_tpl = r'''#!/bin/busybox sh
/bin/busybox --install -s /bin
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null
mkdir -p /tmp /root 2>/dev/null
echo
echo "=================================================="
echo "  Offline sandbox VM  (arch: __ARCH__)"
echo "  No network. No USB. No disks. RAM root only."
echo "  Payload files: /payload/"
ls -la /payload 2>/dev/null
echo "  Run your file with:  /payload/<name>"
echo "  Exit VM with:        poweroff -f"
echo "=================================================="
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
export HOME=/root
export PS1='sandbox# '
/bin/sh
echo "shell exited, powering off"
poweroff -f
'''


def entry(name, mode, data=b"", ino=0, nlink=1, rdev=(0, 0)):
    name_b = name.encode() + b"\0"
    hdr = (
        "070701"
        + f"{ino:08x}{mode:08x}{0:08x}{0:08x}{nlink:08x}{0:08x}"
        + f"{len(data):08x}{0:08x}{0:08x}{rdev[0]:08x}{rdev[1]:08x}"
        + f"{len(name_b):08x}{0:08x}"
    ).encode()
    out = hdr + name_b
    out += b"\0" * ((-len(out)) % 4)
    out += data
    out += b"\0" * ((-len(data)) % 4)
    return out


def main():
    if len(sys.argv) < 5:
        sys.exit("usage: make-initramfs.py <out.cpio.gz> <arch> <busybox> <payload>...")
    out_path, arch, busybox = sys.argv[1], sys.argv[2], sys.argv[3]
    payloads = sys.argv[4:]

    chunks = []
    ino = 1

    def add(name, mode, data=b"", rdev=(0, 0), nlink=1):
        nonlocal ino
        ino += 1
        chunks.append(entry(name, mode, data, ino=ino, nlink=nlink, rdev=rdev))

    for d in [".", "bin", "dev", "proc", "sys", "tmp", "root", "payload", "etc"]:
        add(d, stat.S_IFDIR | 0o755, nlink=2)
    # console node for the kernel to open stdio before /init runs
    add("dev/console", stat.S_IFCHR | 0o600, rdev=(5, 1))
    add("dev/null", stat.S_IFCHR | 0o666, rdev=(1, 3))
    add("dev/zero", stat.S_IFCHR | 0o666, rdev=(1, 5))

    with open(busybox, "rb") as f:
        add("bin/busybox", stat.S_IFREG | 0o755, f.read())

    init = init_tpl.replace("__ARCH__", arch).encode()
    add("init", stat.S_IFREG | 0o755, init)
    add("etc/passwd", stat.S_IFREG | 0o644, b"root:x:0:0:root:/root:/bin/sh\n")
    add("etc/group", stat.S_IFREG | 0o644, b"root:x:0:\n")

    seen = set()
    for p in payloads:
        base = os.path.basename(p)
        if not base or base in (".", "..") or base in seen:
            sys.exit(f"bad or duplicate payload name: {base}")
        seen.add(base)
        st = os.stat(p)
        with open(p, "rb") as f:
            data = f.read()
        mode = 0o755 if (st.st_mode & 0o111) else 0o644
        add("payload/" + base, stat.S_IFREG | mode, data)

    add("TRAILER!!!", 0, nlink=1)

    raw = b"".join(chunks)
    # pad archive to 512-byte boundary with zeros (not strictly required)
    raw += b"\0" * ((-len(raw)) % 512)
    with gzip.open(out_path, "wb", compresslevel=6) as g:
        g.write(raw)


if __name__ == "__main__":
    main()
