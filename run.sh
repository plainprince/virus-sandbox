#!/usr/bin/env bash
# Run a file inside an offline QEMU TCG micro-VM (no KVM needed).
#   ./run.sh [--arch x86_64|aarch64] [--mem MB] <file> [file...]
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$BASE/alpine-root"
LD="$ROOT/lib/ld-musl-aarch64.so.1"
LIBPATH="$ROOT/lib:$ROOT/usr/lib"
ARCH=""
MEM=512

usage() {
  cat <<EOF
Usage: $0 [--arch x86_64|aarch64] [--mem MB] <file> [file...]

Runs the file(s) inside an offline QEMU TCG VM:
  - no network, no USB, no disks, no display, only a serial console
  - files enter the guest only through the RAM initramfs (read-only from the host)
  - the guest is fresh on every run; nothing persists

Options:
  --arch x86_64|aarch64   Guest architecture (default: detect with 'file')
  --mem MB                Guest RAM in MB (default: 512)
  -h, --help              Show this help
EOF
}

FILES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch) ARCH="${2:?missing value}"; shift 2 ;;
    --mem) MEM="${2:?missing value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; while [[ $# -gt 0 ]]; do FILES+=("$1"); shift; done ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) FILES+=("$1"); shift ;;
  esac
done

if [[ ${#FILES[@]} -eq 0 ]]; then usage >&2; exit 2; fi
for f in "${FILES[@]}"; do
  [[ -f "$f" ]] || { echo "not a regular file: $f" >&2; exit 2; }
done

if [[ "$ARCH" != "x86_64" && "$ARCH" != "aarch64" ]]; then
  [[ -z "$ARCH" ]] || { echo "bad --arch: $ARCH (use x86_64 or aarch64)" >&2; exit 2; }
  desc="$(file -b "${FILES[0]}")"
  auto=""
  case "$desc" in
    *x86-64*) auto="x86_64" ;;
    *"ARM aarch64"*|*"ARM64"*) auto="aarch64" ;;
  esac
  if [[ -z "$auto" ]]; then
    echo "Could not detect the guest architecture." >&2
    echo "file says: $desc" >&2
    echo "Choose one with --arch x86_64 or --arch aarch64." >&2
    exit 2
  fi
  ARCH="$auto"
  echo "[*] detected architecture: $ARCH"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
INITRD="$TMP/initramfs.cpio.gz"
python3 "$BASE/make-initramfs.py" "$INITRD" "$ARCH" "$BASE/busybox/$ARCH/busybox" "${FILES[@]}"

echo "[*] guest: $ARCH | files: ${FILES[*]} | network/USB/disks: none"
echo "[*] starting QEMU (software emulation, this is slow; exit with 'poweroff -f')"

if [[ "$ARCH" == "x86_64" ]]; then
  KERNEL="$BASE/kernels/x86_64/vmlinuz-virt"
  APPEND="console=ttyS0 rdinit=/init quiet panic=-1"
  MACHINE=(-machine pc -cpu max)
else
  KERNEL="$BASE/kernels/aarch64/vmlinuz-virt"
  APPEND="console=ttyAMA0 rdinit=/init quiet panic=-1"
  MACHINE=(-machine virt -cpu max)
fi

exec "$LD" --library-path "$LIBPATH" "$ROOT/usr/bin/qemu-system-$ARCH" \
  -L "$ROOT/usr/share/qemu" \
  "${MACHINE[@]}" -accel tcg -smp 1 -m "$MEM" \
  -nodefaults -nic none -display none -monitor none -serial stdio \
  -no-reboot -sandbox on \
  -kernel "$KERNEL" -initrd "$INITRD" -append "$APPEND"
