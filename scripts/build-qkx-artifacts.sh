#!/bin/bash
# Build quest-kexec's loader modules + static device tools + BusyBox against a
# stock Quest 2 kernel build dir. Used by the stock-loader CI run (the kernel
# that loads quest_kexec.ko is the RUNNING Quest OS kernel, not SteamOS's).
#   build-qkx-artifacts.sh <KDIR> <out-dir>
set -euo pipefail
KDIR=$(readlink -f "$1")
OUT="$2"
mkdir -p "$OUT"
OUT=$(readlink -f "$OUT")
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HERE/toolchain/clang/bin:$PATH"
QKX="${QKX_DIR:-$OUT/qkx-src}"
if [ ! -d "$QKX/module" ]; then
  git clone -q --depth 1 --branch quest2-initrd-window \
    https://github.com/anoshmisiosdev/quest-kexec.git "$QKX" \
    || git clone -q --depth 1 https://github.com/anoshmisiosdev/quest-kexec.git "$QKX"
fi
if [ -f "$HERE/patches/qkx-loader-4.19.157.patch" ] && [ ! -f "$OUT/.loader-patched" ]; then
  ( cd "$QKX" && git apply "$HERE/patches/qkx-loader-4.19.157.patch" ) && touch "$OUT/.loader-patched"
fi
MAKEVARS="ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- REAL_CC=clang"
cd "$KDIR"
make $MAKEVARS modules_prepare
if [ ! -s Module.symvers ]; then
  ./scripts/mod/modpost -m -a -o Module.symvers vmlinux
fi
echo "vmlinux exports: $(wc -l < Module.symvers)"
make -C "$QKX/module" KDIR="$KDIR" LOCALVERSION=""
make -C "$QKX/tools/device"
make -C "$QKX" out/busybox || echo "WARNING: busybox build failed"
cp "$QKX"/module/*.ko "$OUT"/
cp "$QKX"/tools/device/qkx_fsmap "$QKX"/tools/device/qkx_rawcp "$QKX"/tools/device/qkx_dm "$OUT"/
[ -f "$QKX/out/busybox" ] && cp "$QKX/out/busybox" "$OUT/busybox"
# ion_secmap: read-only snapshot of stock ION/SMMU pages still assigned to
# secure VMs across kexec (touching them from the next kernel hangs the CPU).
if [ -d "$HERE/qkx-extra" ]; then
  echo "== building ion_secmap.ko (secure-VM page snapshot)"
  IB="$OUT/ion_secmap-build"
  rm -rf "$IB" && mkdir -p "$IB"
  cp "$HERE/qkx-extra/ion_secmap.c" "$HERE/qkx-extra/smmu_secmap.h" "$HERE/qkx-extra/Makefile" "$IB/"
  make -C "$KDIR" $MAKEVARS M="$IB" modules
  cp "$IB/ion_secmap.ko" "$OUT"/
fi
touch "$OUT/.done"
echo "qkx artifacts ready: $(ls "$OUT" | tr '\n' ' ')"
