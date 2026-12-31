# Offline QEMU TCG sandbox

Runs an unknown file inside an isolated, offline Linux VM using QEMU
software emulation (TCG). No root and no `/dev/kvm` are needed.

## Usage

```sh
cd ~/sandbox

# Architecture is detected with `file` (x86-64 or ARM aarch64 ELF).
./run.sh /path/to/weird_executable

# Force a guest architecture if detection fails:
./run.sh --arch x86_64 /path/to/weird_executable

# Multiple files are copied into /payload/:
./run.sh sample.bin config.json
```

Inside the guest, a root shell appears on the serial console:

```sh
/payload/weird_executable
poweroff -f
```

`poweroff -f` (or Ctrl-A X if the console is attached) stops the VM. The VM is
fresh on every boot; changes do not persist.

## Isolation

- No network device (`-nic none`, only loopback exists inside the guest).
- No USB controller, no disks, no display, no virtio devices.
- Only the serial console and a minimal RAM root filesystem (initramfs).
- Files enter the guest only by being packed into the initramfs on the host.
  The host filesystem is never shared with the guest.
- QEMU runs with `-sandbox on` (seccomp allowlist) and `-no-reboot`.
- 512 MB RAM, 1 CPU by default (`--mem` changes RAM).

## Contents

- `run.sh` - launcher; builds the initramfs and starts QEMU.
- `make-initramfs.py` - builds a minimal cpio.gz with busybox + payload.
- `kernels/x86_64/vmlinuz-virt`, `kernels/aarch64/vmlinuz-virt` - Alpine 3.22 kernels.
- `busybox/<arch>/busybox` - static busybox for the guest shell.
- `alpine-root/` - Alpine ARM64 root filesystem holding QEMU 10.0.0 binaries
  (`qemu-system-x86_64`, `qemu-system-aarch64`) and BIOS files.

## Limitations

- Only Linux ELF binaries for x86-64 or ARM64 can run natively. Windows PE
  files need Wine or a Windows guest; they will not run here.
- TCG is software emulation. It is a VM boundary, not a hardened security
  boundary; keep the host VM updated and do not share host folders with it.
- x86-64 guest RAM defaults to 512 MB; a large payload may need `--mem 1024`.
