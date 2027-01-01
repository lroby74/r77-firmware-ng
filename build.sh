#!/bin/sh
# One-shot build: works from `git clone --recurse-submodules` and from the
# GitHub "Download ZIP" archive (which contains no submodule contents).
set -eu
# Fixed umask: rootfs file modes in the initramfs must not depend on the
# builder's shell, or the uImage hash changes.
umask 0007
cd "$(dirname "$0")"

# sfdisk is in /usr/sbin, which is not in the PATH of a normal user on Debian
PATH="$PATH:/usr/sbin:/sbin"
export PATH

for t in make git curl tar xz autoconf automake libtoolize autoreconf \
         dtc mcopy sfdisk cpio mkimage python3; do
  command -v "$t" >/dev/null 2>&1 || {
    echo "Missing host tool: $t" >&2
    echo "Debian/Ubuntu: sudo apt install build-essential git curl xz-utils autoconf automake libtool device-tree-compiler mtools fdisk cpio u-boot-tools python3" >&2
    exit 1
  }
done
# sftpserver configure looks for `python`
mkdir -p toolchain/.hostbin
ln -sf "$(command -v python3)" toolchain/.hostbin/python
PATH="$PWD/toolchain/.hostbin:$PATH"
export PATH

# --- Submodules -------------------------------------------------------------
# Pinned commits (keep in sync with the gitlinks in this repository).
fetch_sub() { # path url commit
  if [ -f "$1/.r77-pinned" ] && grep -qx "$3" "$1/.r77-pinned"; then return; fi
  if [ -n "$(ls -A "$1" 2>/dev/null)" ] && [ -f "$1/.git" ]; then return; fi
  echo "Fetching submodule $1 @ $3"
  rm -rf "$1.tmp"
  git clone --quiet "$2" "$1.tmp"
  git -C "$1.tmp" checkout --quiet "$3"
  rm -rf "$1.tmp/.git"
  mkdir -p "$(dirname "$1")"
  rm -rf "$1"
  mv "$1.tmp" "$1"
  echo "$3" > "$1/.r77-pinned"
}
if [ -d .git ]; then
  git submodule update --init --recursive
else
  fetch_sub app/stella/stella https://github.com/lroby74/stella.git d0e774511922a5958016b19585b8121c7cfb156d
  fetch_sub app/dropbear/dropbear https://github.com/mkj/dropbear.git 64bd345a5d11e159ac74d45bd009f98ff1a50cf9
  fetch_sub app/sftpserver/sftpserver https://github.com/ewxrjk/sftpserver.git f0f512941df983732088e5ebab454ad0466676a6
  fetch_sub lib/libump/libump https://github.com/linux-sunxi/libump.git ec0680628744f30b8fac35e41a7bd8e23e59c39f
  fetch_sub lib/sunxi-mali/sunxi-mali https://github.com/linux-sunxi/sunxi-mali.git d343311efc8db166d8371b28494f0f27b6a58724
  fetch_sub lib/sunxi-mali/sunxi-mali/lib/mali https://github.com/linux-sunxi/sunxi-mali-proprietary.git 1c5063f43cdc9de341c0d63b2e3921cab86c7742
  fetch_sub lib/sdl2/sdl2 https://github.com/DirtyHairy/SDL.git 06fb1b6f19e589d880323af13fc540d938bf5001
fi

# --- Toolchains -------------------------------------------------------------
mkdir -p toolchain/dl
get_tc() { # file url sha256 destdir
  if [ ! -x "$4/bin/arm-none-linux-gnueabihf-gcc" ]; then
    # Under its own name only once it is complete
    [ -f "toolchain/dl/$1" ] || { curl -fL -o "toolchain/dl/$1.part" "$2" && mv "toolchain/dl/$1.part" "toolchain/dl/$1"; }
    echo "$3  toolchain/dl/$1" | sha256sum -c -
    rm -rf toolchain/.extract && mkdir toolchain/.extract
    tar -xf "toolchain/dl/$1" -C toolchain/.extract --strip-components=1
    rm -rf "$4" && mv toolchain/.extract "$4"
  fi
}
get_tc gcc10.tar.xz \
  https://developer.arm.com/-/media/Files/downloads/gnu-a/10.3-2021.07/binrel/gcc-arm-10.3-2021.07-x86_64-arm-none-linux-gnueabihf.tar.xz \
  aa074fa8371a4f73fecbd16bd62c8b1945f23289e26414794f130d6ccdf8e39c \
  toolchain/toolchain
get_tc gcc13.tar.xz \
  https://developer.arm.com/-/media/Files/downloads/gnu/13.3.rel1/binrel/arm-gnu-toolchain-13.3.rel1-x86_64-arm-none-linux-gnueabihf.tar.xz \
  560267bdecf966b7a48467d0af6c81a85b906ef7b0a9b9dd91f506184b940281 \
  toolchain/gcc13
# GCC 13 fixed pthread.h must not shadow the glibc 2.33 sysroot header.
mv -f toolchain/gcc13/lib/gcc/arm-none-linux-gnueabihf/13.3.1/include-fixed/pthread.h \
      toolchain/gcc13/lib/gcc/arm-none-linux-gnueabihf/13.3.1/include-fixed/pthread.h.disabled 2>/dev/null || true
ln -sfn toolchain/arm-none-linux-gnueabihf/libc toolchain/sysroot-glibc

exec make -j"$(nproc)" "$@"
