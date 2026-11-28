#!/usr/bin/env bash
# Publish the Android/Bionic OpenTUI packages to the eduardo191labs npm org.
#
# The tarballs produced by package-android.sh keep upstream names
# (@opentui/core-android-<arch>), because the runtime resolves those exact
# specifiers. npm cannot publish a package under a scope the repository does not
# own, so each tarball is repacked with the name mapped into the org scope:
#
#   @opentui/core                -> @eduardo191labs/opentui-core
#   @opentui/core-android-arm64  -> @eduardo191labs/opentui-core-android-arm64
#
# Consumers (opencode) alias the upstream specifier to the org package, so the
# import strings inside packages/core keep working untouched.
#
# Requires NODE_AUTH_TOKEN (the org token) in the environment.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$ROOT/artifacts/android"
STAGE="$ROOT/artifacts/npm"
REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org/}"

: "${NODE_AUTH_TOKEN:?NODE_AUTH_TOKEN is required to publish}"
test -d "$SRC" || { echo "error: $SRC missing; run package-android.sh first" >&2; exit 1; }

rm -rf "$STAGE"
mkdir -p "$STAGE"

shopt -s nullglob
shopt -s globstar

for tgz in "$SRC"/*.tgz; do
  name="$(tar xzOf "$tgz" package/package.json | python3 -c 'import json,sys;print(json.load(sys.stdin)["name"])')"
  case "$name" in
    @opentui/*) target="@eduardo191labs/opentui-${name#@opentui/}" ;;
    *) echo "skip $name (not an @opentui package)"; continue ;;
  esac

  work="$STAGE/work-$(basename "$tgz" .tgz)"
  rm -rf "$work"
  mkdir -p "$work"
  tar xzf "$tgz" -C "$work"

  python3 - "$work/package/package.json" "$target" <<'PY'
import json, sys
path, target = sys.argv[1], sys.argv[2]
pkg = json.load(open(path))
pkg["name"] = target
# Dependencies that point at upstream @opentui packages become their org
# counterparts, so an install of the org tarball stays self-contained.
for field in ("dependencies", "optionalDependencies", "peerDependencies", "devDependencies"):
    deps = pkg.get(field)
    if not isinstance(deps, dict):
        continue
    for key in list(deps):
        if key.startswith("@opentui/"):
            deps["@eduardo191labs/opentui-" + key[len("@opentui/"):]] = deps.pop(key)
pkg["publishConfig"] = {"access": "public"}
json.dump(pkg, open(path, "w"), indent=2)
print(f"  {pkg['name']} {pkg['version']}")
PY

  # npm rejects a version that already exists with E403, and re-running a
  # workflow for the same commit is routine here. Skip instead of failing.
  ver="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$work/package/package.json")"
  if npm view "$target@$ver" version --registry "$REGISTRY" >/dev/null 2>&1; then
    echo "already published $target@$ver, skipping"
    continue
  fi

  out="$STAGE/$(basename "$tgz")"
  ( cd "$work/package" && npm pack --pack-destination "$STAGE" >/dev/null )
  packed="$(ls -t "$STAGE"/*.tgz | head -1)"
  [ "$packed" = "$out" ] || mv "$packed" "$out"

  echo "publishing $target@$ver"
  npm publish "$out" --registry "$REGISTRY" --access public
done

echo "→ published to $REGISTRY under @eduardo191labs"
