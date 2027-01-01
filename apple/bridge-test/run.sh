#!/bin/sh
# Builds the bridge for Linux and runs the test. Needs Docker and a test server.
#   apple/bridge-test/run.sh <address> <user> <password> <folder> [plex stand-in]
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${TZ_WORK:-/tmp/tz-bridge-test}
mkdir -p "$work/Sources/tz" "$4"
rm -f "$work"/Sources/tz/*.swift
cp "$here"/../overlay/iosApp/iosApp/TiggzTV/Bridge/*.swift "$here/main.swift" "$work/Sources/tz/"
cat > "$work/Package.swift" <<'P'
// swift-tools-version:5.10
import PackageDescription
let package = Package(name: "tz", targets: [.executableTarget(name: "tz", path: "Sources/tz")])
P
out=$(cd "$4" && pwd)
docker run --rm --network host -v "$work:/w" -v "$out:/out" -w /w swift:6.2-noble sh -c 'swift build >build.log 2>&1 || { grep -E "error:" build.log; exit 1; }; .build/debug/tz "$@"' - "$1" "$2" "$3" /out ${5:+"$5"}
