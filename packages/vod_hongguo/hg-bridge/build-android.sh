#!/usr/bin/env bash
# Reproducible Android build of libhongguo_bridge.so for one ABI.
# Usage: build-android.sh [arm64-v8a|armeabi-v7a|x86_64] [output.so]
# Requires: Go, Android NDK (ANDROID_NDK_HOME or the workspace SDK layout).
# CI runs this for every ABI before the Flutter build so the shipped bridge
# always matches the Go sources; the committed arm64 .so is only a fallback
# for local builds that skip this step.
set -euo pipefail
cd "$(dirname "$0")"
ABI="${1:-arm64-v8a}"
case "$ABI" in
  arm64-v8a)   GOARCH=arm64; CC_NAME=aarch64-linux-android26-clang ;;
  armeabi-v7a) GOARCH=arm;   CC_NAME=armv7a-linux-androideabi26-clang ;;
  x86_64)      GOARCH=amd64; CC_NAME=x86_64-linux-android26-clang ;;
  *) echo "unknown ABI: $ABI" >&2; exit 1 ;;
esac
NDK="${ANDROID_NDK_HOME:-$HOME/workspace/toolchains/android-sdk/ndk/30.0.16248370}"
OUT="${2:-../../../apps/swipe_flow/android/app/src/main/jniLibs/$ABI/libhongguo_bridge.so}"
mkdir -p "$(dirname "$OUT")"
CGO_ENABLED=1 GOOS=android GOARCH="$GOARCH" GOARM=7 \
  CC="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/$CC_NAME" \
  go build -buildmode=c-shared -trimpath -ldflags="-s -w" -o "$OUT" ./jni
rm -f "${OUT%.so}.h"
echo "built $OUT"
