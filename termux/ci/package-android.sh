#!/usr/bin/env bash
# Package the Android/Bionic native output produced by
# `bun run build:native:android` + `bun run build:lib` in packages/core.
#
# Output (artifacts/android/):
#   opentui-core-android-<arch>-<version>.tgz   npm package @opentui/core-android-<arch>
#   opentui-core-<version>.tgz                  npm package @opentui/core (dist)
#   opentui-native-android-<arch>.zip           raw lib + static archive + header
#   SHA256SUMS
#
# Flat, root-level artifacts: release uploads and `actions/upload-artifact`
# both flatten globs, and a nested file would collide.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/artifacts/android"
CORE="$ROOT/packages/core"
NATIVE="$ROOT/packages/native"
ARCHES=(arm64 x64)

rm -rf "$OUT"
mkdir -p "$OUT"

version="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$CORE/package.json")"
echo "→ @opentui/core $version"

pack() {
  local dir="$1" dest="$2"
  ( cd "$dir" && npm pack --pack-destination "$OUT" >/dev/null )
  local tgz
  tgz="$(ls -t "$OUT"/*.tgz | head -1)"
  # npm already writes `<name>-<version>.tgz`, so when dest matches that name
  # the rename is a no-op and `mv` fails with "are the same file".
  if [ "$tgz" != "$OUT/$dest" ]; then
    mv "$tgz" "$OUT/$dest"
  fi
  echo "  packaged $dest"
}

for arch in "${ARCHES[@]}"; do
  pkg="$CORE/node_modules/@opentui/core-android-$arch"
  libdir="$NATIVE/lib/aarch64-linux-android"
  [ "$arch" = "x64" ] && libdir="$NATIVE/lib/x86_64-linux-android"

  test -f "$pkg/libopentui.so" || { echo "error: $pkg/libopentui.so missing (native build skipped $arch?)" >&2; exit 1; }

  # Every shipped object must really be a Bionic aarch64/x86_64 ELF, not a
  # glibc/musl build that slipped through the variant list.
  python3 - "$pkg/libopentui.so" "$arch" <<'PYELF'
import struct, sys
path, arch = sys.argv[1], sys.argv[2]
h = open(path, "rb").read(20)
assert h[:4] == b"\x7fELF", f"{path}: not an ELF"
assert h[4] == 2, f"{path}: not 64-bit"
assert h[5] == 1, f"{path}: not little-endian"
machine = struct.unpack_from("<H", h, 18)[0]
want = {"arm64": 183, "x64": 62}[arch]
assert machine == want, f"{path}: e_machine={machine}, expected {want}"
print(f"  ELF ok: {path}")
PYELF

  pack "$pkg" "opentui-core-android-$arch-$version.tgz"

  stage="$OUT/native-android-$arch"
  mkdir -p "$stage"
  cp "$pkg/libopentui.so" "$stage/"
  cp "$pkg/opentui.h" "$stage/"
  [ -f "$libdir/libopentui.a" ] && cp "$libdir/libopentui.a" "$stage/"
  cp "$ROOT/LICENSE" "$stage/LICENSE"
  ( cd "$OUT" && zip -qr "opentui-native-android-$arch.zip" "native-android-$arch" && rm -rf "native-android-$arch" )
  echo "  packaged opentui-native-android-$arch.zip"
done

pack "$CORE/dist" "opentui-core-$version.tgz"

( cd "$OUT" && sha256sum ./*.tgz ./*.zip > SHA256SUMS && cat SHA256SUMS )
echo "→ artifacts in $OUT"
