#!/usr/bin/env bash
# First run: make Amazon's WebView template and build it unchanged, to learn what the SDK gives.
set -euo pipefail
out=$1
cd "$(mktemp -d)"
vega --version
vega project list-templates
vega project generate --template vegaWebview --name TiggzTV --packageId tech.tiggz.tiggztv --outputDir app
cd app
mkdir -p "$out/template"
tar -cf - --exclude=node_modules --exclude=build . | tar -xf - -C "$out/template"
npm install
npm pkg get scripts
npm run build:app
find build -name '*.vpkg' -exec ls -l {} +
find build -name '*armv7*.vpkg' -exec cp {} "$out/" \;
