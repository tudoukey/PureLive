#!/usr/bin/env bash
# Reproducible Android arm64 build of libhongguo_bridge.so.
# Requires: Go, Android NDK (ANDROID_NDK_HOME or the workspace SDK layout).
set -euo pipefail
cd "$(dirname "$0")"
NDK="${ANDROID_NDK_HOME:-$HOME/workspace/toolchains/android-sdk/ndk/30.0.16248370}"
OUT="${1:-../../../apps/swipe_world/android/app/src/main/jniLibs/arm64-v8a/libhongguo_bridge.so}"
mkdir -p "$(dirname "$OUT")"
CGO_ENABLED=1 GOOS=android GOARCH=arm64 \
  CC="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang" \
  go build -buildmode=c-shared -trimpath -ldflags="-s -w" -o "$OUT" ./jni
rm -f "${OUT%.so}.h"
echo "built $OUT"
