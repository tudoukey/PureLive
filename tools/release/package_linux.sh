#!/usr/bin/env bash
# Builds the Linux release and packs it as 3.x did (X02.1):
#   SwipeWorld-<version>-<build>-linux-x64.tar.gz
# holding SwipeWorld-<version>-<build>-linux-x64/ with the bundle, a desktop
# entry, the icon and a short README. Run from the repository root after
# `source ~/tools/swipeworld-env.sh`; the tarball lands in $1 (default build/release).
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
out="${1:-$root/build/release}"
version=$(sed -n 's/^version: \([0-9.]*\)+\([0-9]*\)$/\1/p' "$root/apps/swipe_world/pubspec.yaml")
build=$(sed -n 's/^version: \([0-9.]*\)+\([0-9]*\)$/\2/p' "$root/apps/swipe_world/pubspec.yaml")
name="SwipeWorld-$version-$build-linux-x64"
bash "$root/tools/ffmpeg_kit/fetch.sh" linux >/dev/null
(cd "$root/apps/swipe_world" && flutter build linux --release)
# Each build rewrites analysis_options.yaml's excludes; keep the committed one.
git -C "$root" checkout -- apps/swipe_world/analysis_options.yaml 2>/dev/null || true
stage="$(mktemp -d)/$name"
mkdir -p "$stage" "$out"
cp -a "$root/apps/swipe_world/build/linux/x64/release/bundle/." "$stage/"
cp "$root/apps/swipe_world/assets/icons/icon.png" "$stage/swipeworld.png"
cat > "$stage/swipeworld.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=刷界
Name[en]=SwipeWorld
Comment=多平台直播聚合
Exec=sh -c '"$(dirname "$(readlink -f "%k")")/swipe_world"'
Icon=swipeworld
Terminal=false
Categories=AudioVideo;Video;Player;
DESKTOP
cat > "$stage/README.txt" <<'README'
刷界 Linux 版（x86_64）

运行：解压后执行 ./swipe_world 。数据保存在 ~/.local/share/com.tudoukey.swipeworld/ 。
加到应用菜单：把 swipeworld.desktop 里的 Exec 改成 swipe_world 的完整路径，
再复制到 ~/.local/share/applications/ ，图标 swipeworld.png 复制到
~/.local/share/icons/ 。
需要：GTK 3、OpenGL、glibc 2.38 及以上、提供 GLIBCXX_3.4.32 的 libstdc++。Linux 版没有应用内网页登录，
账号可以在手机或 Windows 上登录后用“设备同步”带过来。
文件与目录选择需要可用的用户会话 D-Bus、xdg-desktop-portal 和桌面对应后端（如 GTK 或 KDE）。
精简 WSL/Xvfb 环境需配置这些会话服务，才能显示系统选择/保存窗口。
README
tar -C "$(dirname "$stage")" -czf "$out/$name.tar.gz" "$name"
echo "$out/$name.tar.gz"
