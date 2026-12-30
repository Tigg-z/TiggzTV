#!/usr/bin/env bash
# Makes TiggzTV-Vega-N.vpkg (Fire TV Stick, armv7). Needs Amazon's Vega SDK and "npm run build" in tvweb first.
#   packaging/vega/build.sh <number> <output folder>
set -euo pipefail
number=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
cp -R "$here/." "$work/"
cp -R "$here/../../dist/vega/." "$work/assets/"
sed -i "s/^build-number = .*/build-number = $number/; s/^version = \".*\"/version = \"$(node -p "require('$here/../../package.json').version")\"/" "$work/manifest.toml"
rm "$work/build.sh" "$work/vega.js"
cd "$work"
npm install --no-audit --no-fund
npm run build:release
cp build/armv7-release/*_armv7.vpkg "$out/TiggzTV-Vega-$number.vpkg"
