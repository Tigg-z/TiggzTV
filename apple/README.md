# TiggzTV for iPhone, iPad and Apple TV (test version)

This is an early test version. It is Silo's Apple app with the TiggzTV name, sign-in to Jellyfin and Plex, and a
Live TV list of your own.
No Apple developer account is used, so you install the file yourself ("sideloading").

## Before you start

- You need an account on a **Silo**, **Jellyfin** or **Plex** server. The app asks you to sign in first, also if you
  only want Live TV.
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

## Sign in

- **Silo or Jellyfin:** type the server's address, then your name and password. On Apple TV you can also use
  Jellyfin's Quick Connect code.
- **Plex:** type `plex.tv` as the address, then your Plex email and password, or use the code at plex.tv/link.
  With two-step sign-in, type the 6-digit code right after the password.

Away from home, Plex can ask for a Plex Pass or a Remote Watch Pass.

## Live TV

Open the **Live TV** tab, type your M3U address and load it. Swipe on the picture (or use the remote) to change channel.

## What is tested

| What | State |
|---|---|
| Install files build | Yes |
| A test channel plays in Apple's simulator | iPhone and Apple TV: yes. iPad: not yet |
| Jellyfin: sign in, Home, film page, play a film, watch position saved on the server | Apple TV simulator: yes. iPad: **not confirmed**. iPhone: **not tried** |
| Plex | **Not tried on Apple.** The same sign-in and browsing code passes against a test Plex server on Linux; converted streams and the real plex.tv are untested |
| Install and use on a real iPhone, iPad or Apple TV | **No** |
| Your provider's channels | **No** |

Jellyfin and Plex sign-in needs install files numbered 12 or higher.

Not in this version: TV guide, rating posters, MDBList, Pick for me, more than one server at a time, Plex Home
profiles, downloads from Jellyfin and Plex, and updates inside the app. The watchlist on Jellyfin and Plex stays on
the device.

## If something does not work

Open an issue on this page. Say which device and which system version. Do not paste your playlist address or a password.

## Source

The app is AGPL-3.0-or-later. `UPSTREAM` names the Silo source it is built from, and `apply.py` makes the changes.
