#!/usr/bin/env bash
# Builds the TiggzTV package for Fire TV (Vega) and notes what is inside it.
set -euo pipefail
out=$1
vega --version
vega sdk list-remote | grep INSTALLED || true
bash vega/app/packaging/vega/build.sh 96 "$out"
ls -l "$out"
unzip -l "$out"/TiggzTV-Vega-96.vpkg || tar -tf "$out"/TiggzTV-Vega-96.vpkg || file "$out"/TiggzTV-Vega-96.vpkg
