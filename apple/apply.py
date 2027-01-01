#!/usr/bin/env python3
"""Turns a checkout of Silo-Server/silo-apple (at the commit in UPSTREAM) into TiggzTV.

    python3 -I apple/apply.py <checkout>

Every edit must find its text. After an update of UPSTREAM a missing text stops the
build here, with the file and the text, instead of giving an app without the change.
"""
import json
import pathlib
import re
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = pathlib.Path(sys.argv[1]).resolve()
APP = ROOT / "iosApp" / "iosApp"
NAME = "TiggzTV"
BUNDLE = "tech.tiggz.tiggztv"
SOURCE_PAGE = "https://github.com/Tigg-z/TiggzTV"


def edit(path, old, new, count=1):
    """Replaces old with new; old must be there `count` times."""
    file = ROOT / path
    text = file.read_text("utf-8")
    found = text.count(old)
    if found != count:
        sys.exit(f"apply.py: {path}: expected {count} of {old!r}, found {found}")
    file.write_text(text.replace(old, new), "utf-8")


shutil.copytree(HERE / "overlay", ROOT, dirs_exist_ok=True)

# Live TV from the viewer's own playlist, where the server has none.
tabs = "iosApp/iosApp/Navigation/MainTabView.swift"
edit(tabs, "private var showsLiveTVTab: Bool { LiveTVFeatureStore.shared.isEnabled }",
     "private var showsLiveTVTab: Bool { true }")
edit(tabs, "case .liveTV:\n            LiveTVGuideView()", "case .liveTV:\n            TZLiveTabRoot()", count=2)

tv = "iosApp/iosApp/tvOS/Navigation/TVMainTabView.swift"
edit(tv, "liveTVEnabled: LiveTVFeatureStore.shared.isEnabled", "liveTVEnabled: true",
     count=(ROOT / tv).read_text("utf-8").count("liveTVEnabled: LiveTVFeatureStore.shared.isEnabled"))
edit(tv, "        case .root(.liveTV):\n",
     "        case .root(.liveTV) where !LiveTVFeatureStore.shared.isEnabled:\n"
     "            TZLiveTVView()\n"
     "                .onExitCommand { requestTopMenuFocus() }\n"
     "        case .root(.liveTV):\n")

start = "iosApp/iosApp/iOSApp.swift"
text = (ROOT / start).read_text("utf-8")
edit(start, "rootContent\n                .onOpenURL", "rootContent\n                .modifier(TZTestHook())\n                .onOpenURL",
     count=text.count("rootContent\n                .onOpenURL"))

# Jellyfin and Plex: the bridge (overlay TiggzTV/Bridge) answers Silo's API for them.
# A typed address is looked at before the app asks it anything.
edit("iosApp/iosApp/Screens/Auth/AuthService.swift",
     "        try Task.checkCancellation()\n        let id = ServerRegistry.serverId(for: normalized)\n",
     "        _ = await TZApple.learn(normalized)\n"
     "        try Task.checkCancellation()\n        let id = ServerRegistry.serverId(for: normalized)\n")
edit("iosApp/iosApp/Networking/HTTPClient.swift",
     "        config.requestCachePolicy = .reloadIgnoringLocalCacheData\n",
     "        config.requestCachePolicy = .reloadIgnoringLocalCacheData\n        TZApple.protocols(config)\n")
edit("iosApp/iosApp/Components/Images/PosterImageCache.swift",
     "                session.urlCache = nil\n",
     "                session.urlCache = nil\n                TZApple.protocols(session)\n")
# Their films and subtitles are addresses of their own, signed their own way.
edit("iosApp/iosApp/Screens/Player/StreamRequest.swift",
     "        if raw.hasPrefix(\"file://\") {\n",
     "        if let headers = TZApple.mediaHeaders(raw, serverURL: normalizedServer, token: accessToken),\n"
     "           let url = URL(string: raw) {\n"
     "            return StreamRequest(url: url, headers: headers, serverUrl: normalizedServer, capturedAuth: capturedAuth)\n"
     "        }\n\n"
     "        if raw.hasPrefix(\"file://\") {\n")
edit("iosApp/iosApp/Screens/Player/PlayerViewModel.swift",
     "                && !v3.isForReceiver\n                && v3.serverFeatures.contains(PlaybackProtocolV3.headerAuthenticatedMediaFeature)\n",
     "                && !v3.isForReceiver\n                && !TZApple.isBridged(streamRequest.serverUrl)\n"
     "                && v3.serverFeatures.contains(PlaybackProtocolV3.headerAuthenticatedMediaFeature)\n")

# Own app id, so it installs beside Silo's app.
for config in (ROOT / "iosApp" / "Signing").glob("*.xcconfig"):
    body = config.read_text("utf-8")
    config.write_text(re.sub(r"(_BUNDLE_ID = )org\.siloserver\.silo", r"\g<1>" + BUNDLE, body), "utf-8")
edit("iosApp/Signing/Silo.xcconfig", f"SILO_IOS_BUNDLE_ID = {BUNDLE}", f"SILO_IOS_BUNDLE_ID = {BUNDLE}")

# Name on screen.
for plist in ("Info.plist", "tvOS-Info.plist"):
    edit(f"iosApp/iosApp/{plist}", "<key>CFBundleDisplayName</key>\n\t<string>Silo</string>",
         f"<key>CFBundleDisplayName</key>\n\t<string>{NAME}</string>")

# Crash reports: nothing goes to Silo's service from this app.
edit("iosApp/iosApp/Networking/HostedDiagnosticsAPI.swift", "https://diagnostics.siloserver.org", "https://diagnostics.invalid")
edit("iosApp/iosApp/Shared/Diagnostics/DiagnosticsDestination.swift",
     ".flatMap(DiagnosticsDestinationChoice.init(rawValue:)) ?? .hosted",
     ".flatMap(DiagnosticsDestinationChoice.init(rawValue:)) ?? .selfHosted")

legal = "iosApp/iosApp/Screens/Settings/SiloLegalLinks.swift"
edit(legal, "https://siloserver.org/privacy", "https://tigg-z.github.io/TiggzTV/privacy.html")
edit(legal, "https://github.com/Silo-Server/silo-apple", SOURCE_PAGE)

# Texts where "Silo" is this app (the Android app's rule). Texts about a Silo server,
# account, password or service stay.
WORD = re.compile(r"\bSilo\b(?!['’]?s? ?(?:[Ss]ervers?|account|Control|Sync|Diagnostics|Direct|password)\b)")
NOT_THE_APP = {
    "profiles.error.passwordReset", "setup.advanced.hint", "setup.body", "setup.tv.headline",
    "setup.recovery.leadNotRecognized", "signIn.passwordChange.error.noSiloPassword",
    "settingsManifest.playback.show_marker_source.description", "web.issues.report.descriptionTracker",
    "watchParty.invite.shareSubject", "watchParty.invite.shareMessage", "siloSync.manage.hosted",
}


def values(node):
    """Every stringUnit under one language, plural variations included."""
    if isinstance(node, dict):
        if "stringUnit" in node:
            yield node["stringUnit"]
        for key, child in node.items():
            if key != "stringUnit":
                yield from values(child)


renamed = 0
for catalog in [APP / "Localizable.xcstrings", *(ROOT / "iosApp" / "InfoPlist").rglob("*.xcstrings")]:
    data = json.loads(catalog.read_text("utf-8"))
    for key, entry in data["strings"].items():
        languages = entry.get("localizations", {})
        english = " ".join(unit["value"] for unit in values(languages.get("en", {})))
        if key in NOT_THE_APP or "Roku" in english or not WORD.search(english):
            continue
        # A text that also names a Silo thing can only be split safely in English.
        mixed = "Silo" in WORD.sub("", english)
        for language, content in languages.items():
            if mixed and language != "en":
                continue
            for unit in values(content):
                pattern = WORD if language == "en" else re.compile(r"\bSilo\b")
                unit["value"], hits = pattern.subn(NAME, unit["value"])
                renamed += hits
    catalog.write_text(json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n", "utf-8")
if renamed < 100:
    sys.exit(f"apply.py: only {renamed} texts renamed, the catalog has changed")

# Artwork.
art = HERE / "art" / "png"
assets = APP / "Assets.xcassets"
for old in (assets / "AppIcon.appiconset").glob("*.png"):
    if old.name == "AppIcon.png":
        shutil.copy(art / "AppIcon.png", old)
for imageset, picture in (("SiloWordmark", "wordmark.png"), ("SiloMark", "mark.png")):
    folder = assets / f"{imageset}.imageset"
    for old in folder.glob("*.svg"):
        old.unlink()
    shutil.copy(art / picture, folder / picture)
    contents = json.loads((folder / "Contents.json").read_text("utf-8"))
    contents["images"] = [{"filename": picture, "idiom": "universal"}]
    contents.get("properties", {}).pop("preserves-vector-representation", None)
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2), "utf-8")
for size in ("128", "256", "512"):
    shutil.copy(art / "mark.png", assets / "SiloProjectIcon.imageset" / f"silo-project-icon-{size}.png")

brand = assets / "TVAppIcon.brandassets"
for stack, suffixes in (("App Icon - App Store", {"Content.png": "-store"}), ("App Icon", {"Content.png": "", "Content@2x.png": "@2x"})):
    for layer, kind in (("Layer0", "tv-back"), ("Layer1", "tv-front")):
        folder = brand / f"{stack}.imagestack" / f"{layer}.imagestacklayer" / "Content.imageset"
        for file, suffix in suffixes.items():
            shutil.copy(art / f"{kind}{suffix}.png", folder / file)
for imageset, picture in (("Top Shelf Image", "shelf"), ("Top Shelf Image Wide", "shelf-wide")):
    folder = brand / f"{imageset}.imageset"
    shutil.copy(art / f"{picture}.png", folder / "Content.png")
    shutil.copy(art / f"{picture}@2x.png", folder / "Content@2x.png")

print(f"apply.py: done, {renamed} texts renamed")
