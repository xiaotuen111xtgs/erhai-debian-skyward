#!/bin/bash
# Environment reproducing the pinned erhai kernel build for a module-only rebuild.
# Sources: build/mainline-src/tools/build-kernel.sh and build/mainline-src/kernel/rust-toolchain.json
KERNEL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export KERNEL_ROOT
export KERNEL_SRC="$KERNEL_ROOT/linux-sm8750"
export KERNEL_OUT="$KERNEL_ROOT/out"
TC="$KERNEL_ROOT/toolchain"
export TC
# Pinned Rust 1.85.0 / bindgen 0.71.1 symlinks first: the kernel Makefile sets
# RUSTC = rustc / BINDGEN = bindgen (not ?=), so PATH selects the toolchain.
export PATH="$TC/bin:$PATH"
# Ubuntu 24.04 GCC 13.3.0 + binutils 2.42 extracted locally (kernel/source.json toolchain)
export PATH="$TC/ubuntu-gcc13/usr/libexec/gcc-cross/aarch64-linux-gnu/13:$TC/ubuntu-gcc13/usr/bin:$PATH"
# target binutils shared libs + libclang/libLLVM18 for bindgen
export LD_LIBRARY_PATH="$TC/ubuntu-gcc13/usr/lib/x86_64-linux-gnu:$TC/rust/libclang/usr/lib/x86_64-linux-gnu:$TC/rust/libclang/usr/lib/llvm-18/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# Rust 1.85.0 / bindgen 0.71.1 / libclang 18.1.3 pinned in kernel/rust-toolchain.json
export RUSTC="$TC/rust/dl-extract/rustc-1.85.0-x86_64-unknown-linux-gnu/rustc/bin/rustc"
export BINDGEN="$TC/rust/dl-extract/bindgen-cli-x86_64-unknown-linux-gnu/bindgen"
export RUST_LIB_SRC="$TC/rust/dl-extract/rust-src-1.85.0/rust-src/lib/rustlib/src/rust/library"
export LIBCLANG_PATH="$TC/rust/libclang/usr/lib/llvm-18/lib"
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export CC=aarch64-linux-gnu-gcc
# Same build identity inputs as tools/build-kernel.sh
export KBUILD_BUILD_USER=yzddmr6
export KBUILD_BUILD_HOST=onepluspad-2pro-mainline
export KBUILD_BUILD_VERSION=1-yzddmr6
export KBUILD_BUILD_TIMESTAMP="2026-12-03T11:00:32Z"
# Local version suffix of the running erhai kernel:
#   CONFIG_LOCALVERSION="-erhai-dev" + "-ge87020348141-af979cf31"
# (the -g<sha12> and -a<abi8> parts are produced by build-kernel.sh from the
#  pinned commit, config, toolchain and KRUSTFLAGS; passed explicitly here).
export LOCALVERSION="-ge87020348141-af979cf31"
export KCFLAGS="-ffile-prefix-map=$KERNEL_SRC=/linux -ffile-prefix-map=$KERNEL_OUT=/kbuild"
export KAFLAGS="-Wa,--debug-prefix-map=$KERNEL_SRC=/linux -Wa,--debug-prefix-map=$KERNEL_OUT=/kbuild"
RUST_COMMIT="$("$RUSTC" -vV | sed -n 's/^commit-hash: //p')"
export KRUSTFLAGS="--remap-path-prefix=$KERNEL_SRC=/linux --remap-path-prefix=$RUST_LIB_SRC=/rustc/$RUST_COMMIT/library"
