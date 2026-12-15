#!/usr/bin/env bash
# Builds libswipeworld_core.so (arm64-v8a) into the app's jniLibs.
# Requires: rustup target aarch64-linux-android, Android NDK (ANDROID_NDK_HOME
# or the workspace toolchain path below).
set -euo pipefail
cd "$(dirname "$0")"
NDK="${ANDROID_NDK_HOME:-$HOME/workspace/toolchains/android-sdk/ndk/30.0.16248370}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$TOOLCHAIN/aarch64-linux-android26-clang"
export CC_aarch64_linux_android="$TOOLCHAIN/aarch64-linux-android26-clang"
export AR_aarch64_linux_android="$TOOLCHAIN/llvm-ar"
export RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"
cargo build --release --target aarch64-linux-android
DEST="../../../apps/swipe_world/android/app/src/main/jniLibs/arm64-v8a"
mkdir -p "$DEST"
cp target/aarch64-linux-android/release/libswipeworld_core.so "$DEST/"
echo "installed $DEST/libswipeworld_core.so"
