#!/bin/bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$root"
if [[ $(uname -s) != Darwin ]]; then
    printf '%s\n' 'The desktop installer requires macOS.' >&2
    exit 1
fi
if ! xcrun --find swiftc >/dev/null; then
    printf '%s\n' 'Install the Xcode Command Line Tools (xcode-select --install), then rerun this script.' >&2
    exit 1
fi

node_cmd=${GOOFY_NODE:-node}
if ! node_path=$("$node_cmd" -e '
const major = Number(process.versions.node.split(".")[0]);
if (!Number.isFinite(major) || major < 22) {
  console.error("Node.js 22 or later is required.");
  process.exit(1);
}
console.log(process.execPath);
'); then
    printf '%s\n' 'Install Node.js 22+ or set GOOFY_NODE to its executable.' >&2
    exit 1
fi

if [[ ${1:-} == --build-only && $# -eq 1 ]]; then
    destination="$root/.build/restored"
elif [[ $# -eq 0 ]]; then
    destination="$HOME/Applications"
else
    printf 'Usage: %s [--build-only]\n' "$0" >&2
    exit 2
fi

mkdir -p "$root/.build"
if [[ ! -d node_modules || ! -f .build/npm-prod.stamp || package-lock.json -nt .build/npm-prod.stamp ]]; then
    npm ci --no-fund --no-audit
    touch .build/npm-prod.stamp
fi
npm run build:prod

lock_hash=$(shasum -a 256 package-lock.json | awk '{print $1}')
prod_cache="$root/.build/mac-prod-modules"
if [[ ! -d "$prod_cache/node_modules" || ! -f "$prod_cache/lock.stamp" || $(cat "$prod_cache/lock.stamp") != "$lock_hash" ]]; then
    mod_stage=$(mktemp -d "$root/.build/mac-prod-stage.XXXXXX")
    cleanup_mod_stage() { rm -rf "$mod_stage"; }
    trap cleanup_mod_stage EXIT
    cp package.json package-lock.json "$mod_stage/"
    for pkg in packages/core packages/db packages/agent packages/importer apps/api; do
        mkdir -p "$mod_stage/$pkg"
        cp "$pkg/package.json" "$mod_stage/$pkg/package.json"
    done
    (
        cd "$mod_stage"
        npm ci --omit=dev --ignore-scripts --no-fund --no-audit
    )
    if find "$mod_stage/node_modules" -name '*.node' -print -quit | grep -q .; then
        printf '%s\n' 'Unexpected native .node binary found in production node_modules.' >&2
        exit 1
    fi
    rm -rf "$prod_cache"
    mkdir -p "$prod_cache"
    mv "$mod_stage/node_modules" "$prod_cache/node_modules"
    printf '%s\n' "$lock_hash" > "$prod_cache/lock.stamp"
    rm -rf "$mod_stage"
    trap - EXIT
fi

mkdir -p "$destination"
stage=$(mktemp -d "$destination/.goofy-mendeleev.XXXXXX")
app="$destination/Goofy Mendeleev.app"
bundle="$stage/Goofy Mendeleev.app"
cleanup() {
    if [[ -e "$stage/Previous.app" && ! -e "$app" ]]; then
        mv "$stage/Previous.app" "$app"
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

contents="$bundle/Contents"
resources="$contents/Resources"
server="$resources/server"
mkdir -p "$contents/MacOS" "$server/apps/api"

cp macos/Info.plist "$contents/Info.plist"
/usr/bin/plutil -insert GoofyNodePath -string "$node_path" "$contents/Info.plist"

cp package.json "$server/package.json"
cp -R "$prod_cache/node_modules" "$server/node_modules"
for pkg in packages/core packages/db packages/agent packages/importer; do
    mkdir -p "$server/$pkg"
    cp "$pkg/package.json" "$server/$pkg/package.json"
    cp -R "$pkg/dist" "$server/$pkg/dist"
done
cp apps/api/package.json "$server/apps/api/package.json"
cp -R apps/api/dist "$server/apps/api/dist"
cp -R apps/web-legacy "$server/apps/web-legacy"

MACOSX_DEPLOYMENT_TARGET=13.0 xcrun swiftc -O macos/main.swift macos/LockedDisplay.swift -o "$contents/MacOS/Goofy Mendeleev"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"

if [[ -e "$app" ]]; then
    if [[ $(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null) != local.goofy-mendeleev.app ]]; then
        printf 'An unrelated app already exists at %s.\n' "$app" >&2
        exit 1
    fi
    mv "$app" "$stage/Previous.app"
fi
mv "$bundle" "$app"
printf 'Goofy Mendeleev is ready at: %s\n' "$app"
