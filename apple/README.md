# TiggzTV for iPhone, iPad and Apple TV (test version)

This is an early test version. It is Silo's Apple app with the TiggzTV name and a Live TV list of your own.
No Apple developer account is used, so you install the file yourself ("sideloading").

## Before you start

- You need an account on a **Silo** server. The app asks you to sign in first, also if you only want Live TV.
  Jellyfin and Plex do not work in this version.
- For Live TV you need your own M3U playlist address. The app has no channels.
- iOS or iPadOS 18 or newer. Apple TV needs tvOS 26.

## iPhone and iPad

1. Install SideStore with its guide: <https://sidestore.io>. You need a computer once.
2. Download `TiggzTV-iOS-<number>.ipa` on the phone.
3. In SideStore, open **My Apps**, tap **+** and pick the file.

With a free Apple account the app stops after 7 days until SideStore refreshes it, and you can have
3 sideloaded apps at a time (SideStore is one of them).

## Apple TV

Nobody has tried this on a real Apple TV yet. One way is [atvloadly](https://github.com/bitxeno/atvloadly)
(a desktop app for Windows 10/11 and macOS 15+, or Docker on Linux). Use a spare Apple account for it.
Its authors say that a very new tvOS often does not work yet.

1. Put the Apple TV in pairing mode: **Settings, Remotes and Devices, Remote App and Devices**.
2. Pair it in atvloadly, pick `TiggzTV-tvOS-<number>.ipa` and click **Install**.

## Live TV

Open the **Live TV** tab, type your M3U address and load it. Swipe on the picture (or use the remote) to change channel.

## What is tested

| What | State |
|---|---|
| Install files build | Yes |
| A test channel plays in Apple's simulator | iPhone and Apple TV: yes. iPad: not yet |
| Install and use on a real iPhone, iPad or Apple TV | **No** |
| Your provider's channels | **No** |
| Sign in and play a film | **No** |

Not in this version: TV guide, rating posters, MDBList, Pick for me, other servers, and updates inside the app.

## If something does not work

Open an issue on this page. Say which device and which system version. Do not paste your playlist address or a password.

## Source

The app is AGPL-3.0-or-later. `UPSTREAM` names the Silo source it is built from, and `apply.py` makes the changes.
