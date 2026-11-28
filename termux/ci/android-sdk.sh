#!/usr/bin/env bash
# Install the Android SDK, NDK and CMake through the official sdkmanager.
#
# Runs on an arm64 Linux runner. Only the NDK *sysroot* is used: headers and
# bionic stub libraries are architecture-independent data, and Zig (not the
# NDK's own x86_64 clang) does the compiling. That keeps the build runnable on
# aarch64 hosts, where NDK host binaries cannot execute.
#
# Env:
#   ANDROID_API_LEVEL   platform + NDK api level to install (default 24)
#   ANDROID_NDK_VERSION NDK package version            (default 27.2.12479018)
#   ANDROID_CMAKE_VERSION cmake package version        (default 3.22.1)
#   ANDROID_SDK_ROOT    destination                    (default $HOME/android-sdk)
#
# Exports for later steps (append to $GITHUB_ENV when present):
#   ANDROID_SDK_ROOT, ANDROID_HOME, ANDROID_NDK_HOME, ANDROID_NDK_SYSROOT

set -euo pipefail

API="${ANDROID_API_LEVEL:-24}"
NDK_VERSION="${ANDROID_NDK_VERSION:-27.2.12479018}"
CMAKE_VERSION="${ANDROID_CMAKE_VERSION:-3.22.1}"
SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/android-sdk}"

CMDLINE_URL="https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip"
SDKMANAGER_DIR="$SDK_ROOT/cmdline-tools/latest"

echo "→ Android SDK root: $SDK_ROOT (api=$API ndk=$NDK_VERSION)"

mkdir -p "$SDK_ROOT/cmdline-tools" "$SDK_ROOT/licenses"

if [ ! -x "$SDKMANAGER_DIR/bin/sdkmanager" ]; then
  echo "→ downloading command-line tools"
  tmp="$(mktemp -d)"
  curl -fsSL --retry 3 --connect-timeout 15 --max-time 600 -o "$tmp/cmdline-tools.zip" "$CMDLINE_URL"
  unzip -q "$tmp/cmdline-tools.zip" -d "$tmp"
  rm -rf "$SDKMANAGER_DIR"
  mv "$tmp/cmdline-tools" "$SDKMANAGER_DIR"
  rm -rf "$tmp"
fi

# sdkmanager is a JVM entry point, so an aarch64 JDK is enough.
export ANDROID_SDK_ROOT="$SDK_ROOT"
export ANDROID_HOME="$SDK_ROOT"
java -version

# Pre-accept the licences so the installs never block on a prompt.
for license in android-sdk-license android-sdk-preview-license; do
  printf '\n8933bad161af4178b1185d1a37fbf41ea5269c55\n24333f8a63b6825ea9c5514f83c2829b004d1fee\n' \
    > "$SDK_ROOT/licenses/$license"
done

PKGS=(
  "platform-tools"
  "platforms;android-$API"
  "ndk;$NDK_VERSION"
)

# sdkmanager's `cmake` package ships x86_64 host binaries only, which cannot
# execute on an aarch64 runner. CMake is not needed to compile (Zig and the NDK
# sysroot do the work), so on arm64 the native apt package is used instead.
case "$(uname -m)" in
  x86_64|amd64) PKGS+=("cmake;$CMAKE_VERSION") ;;
  *) echo "→ skipping sdkmanager cmake (x86_64-only) on $(uname -m)" ;;
esac

# sdkmanager exits early once every licence is accepted, so `yes` dies of
# SIGPIPE and pipefail turns that into a failure. Accept the licences without
# a pipeline: feed the newlines from a file instead.
printf 'y\ny\ny\ny\ny\ny\ny\ny\ny\ny\n' > "$SDK_ROOT/licenses/answers.txt"
"$SDKMANAGER_DIR/bin/sdkmanager" --sdk_root="$SDK_ROOT" --licenses \
  < "$SDK_ROOT/licenses/answers.txt" >/dev/null 2>&1 || true
rm -f "$SDK_ROOT/licenses/answers.txt"

"$SDKMANAGER_DIR/bin/sdkmanager" --sdk_root="$SDK_ROOT" "${PKGS[@]}" \
  < /dev/null

NDK_HOME="$SDK_ROOT/ndk/$NDK_VERSION"
SYSROOT=""
for candidate in "$NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/sysroot" \
                 "$NDK_HOME/toolchains/llvm/prebuilt"/*/sysroot; do
  if [ -d "$candidate/usr/include" ]; then SYSROOT="$candidate"; break; fi
done
[ -n "$SYSROOT" ] || { echo "error: NDK sysroot not found under $NDK_HOME" >&2; exit 1; }

test -f "$SYSROOT/usr/include/android/api-level.h"
test -d "$SYSROOT/usr/lib/aarch64-linux-android"

echo "→ NDK sysroot: $SYSROOT"

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "ANDROID_SDK_ROOT=$SDK_ROOT"
    echo "ANDROID_HOME=$SDK_ROOT"
    echo "ANDROID_NDK_HOME=$NDK_HOME"
    echo "ANDROID_NDK_SYSROOT=$SYSROOT"
    echo "ANDROID_API_LEVEL=$API"
  } >> "$GITHUB_ENV"
fi

"$SDKMANAGER_DIR/bin/sdkmanager" --sdk_root="$SDK_ROOT" --list_installed || true
