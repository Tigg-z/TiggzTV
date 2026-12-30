#!/usr/bin/env bash
# Makes TiggzTV for both kinds of Mac, on Linux (no Mac needed): the jars, the Mac's Java, the video engine
# and PackageMac.java. Needs JDK 21 (Temurin), curl, jq and, for GitHub's limits, GH_TOKEN if there is one.
#   desktopApp/build-mac.sh <build number> <output folder>
# Gives TiggzTV-Mac-arm64.tar.gz (Apple's chips) and TiggzTV-Mac-x64.tar.gz (Intel).
set -euo pipefail

root=$(dirname "$(dirname "$(realpath "$0")")")
number=$1
out=$(mkdir -p "$2" && realpath "$2")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mpv_version=v0.7.3 # media-kit/libmpv-darwin-build, LGPL

# The Mac's Java must be the very version that runs jlink here.
runtime=$(sed -n 's/^JAVA_RUNTIME_VERSION="\([^"-]*\).*/\1/p' "$JAVA_HOME/release")
[ -n "$runtime" ] || { echo "No version in $JAVA_HOME/release" >&2; exit 1; }
github=(); [ -z "${GH_TOKEN:-}" ] || github=(-H "Authorization: Bearer $GH_TOKEN")

get() { # address, sha256, file
    curl -fsSL --retry 3 -o "$3" "$1"
    echo "$2  $3" | sha256sum -c -
}

assets=$(curl -fsSL --retry 3 "${github[@]}" "https://api.github.com/repos/media-kit/libmpv-darwin-build/releases/tags/$mpv_version")

cd "$root"
for chip in arm64 x64; do
    if [ "$chip" = arm64 ]; then java_chip=aarch64 mpv_chip=arm64; else java_chip=x64 mpv_chip=amd64; fi

    package=$(curl -fsSL --retry 3 "https://api.adoptium.net/v3/assets/release_name/eclipse/jdk-${runtime/+/%2B}?architecture=$java_chip&os=mac&image_type=jdk" | jq -c '.binaries[0].package')
    get "$(jq -r .link <<<"$package")" "$(jq -r .checksum <<<"$package")" "$work/jdk.tar.gz"
    mkdir -p "$work/jdk-$chip"
    tar -xzf "$work/jdk.tar.gz" -C "$work/jdk-$chip"

    name=libmpv-libs_${mpv_version}_macos-$mpv_chip-video-full
    asset=$(jq -c --arg name "$name.tar.gz" '.assets[] | select(.name == $name)' <<<"$assets")
    digest=$(jq -r .digest <<<"$asset")
    get "$(jq -r .browser_download_url <<<"$asset")" "${digest#sha256:}" "$work/mpv.tar.gz"
    tar -xzf "$work/mpv.tar.gz" -C "$work"

    ./gradlew -p desktopApp :app:macLibs -PtargetOs=mac -PmacArch=$chip -PbuildNumber="$number" --console=plain
    "$JAVA_HOME/bin/java" desktopApp/PackageMac.java "desktopApp/app/build/mac-libs-$chip" \
        "$(echo "$work/jdk-$chip"/*/Contents/Home)" "$work/$name" "$number" "$chip" "$out"
done
ls -l "$out"
