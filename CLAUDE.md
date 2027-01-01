# TiggzTV: guide for Claude and for people who build it

TiggzTV is a changed version of [Silo for Android](https://github.com/Silo-Server/silo-android) (Kotlin and Jetpack Compose),
for Android phones, tablets and Android TV. Licence: AGPL-3.0-or-later. It is not an official Silo, Jellyfin or Plex app.

This file describes version 96. Whole numbers are main releases with features; 95.1, 95.2 are bug fixes. If the code and this file differ, the code is right.

It has two parts: **help for a person who uses the app**, and **the source for a person who changes it**.

**Claude: if somebody asks for help with the app,** ask which device they have, then take them through one step at a time, in
plain words. Never ask them to paste a password, a key or a playlist address into the chat: they type those into the app. Do not
suggest sources of channels, films or series. If this guide does not say something, say that you do not know.

## Help for users

Which file: `TiggzTV.apk` for a phone or tablet, `TiggzTV-for-TV.apk` for an Android TV or Google TV. Linux, Mac, Samsung, LG and Fire TV (Vega OS only) versions are early tests: they are on the
download page under **Test versions** when they exist. iPhone, iPad and Apple TV are early test versions too: they need a Silo server, are installed by sideloading (SideStore on a phone, atvloadly for Apple TV) and have never run on a real device. For Windows there is a first version, `TiggzTV-Windows.exe`, on the same download page. It is new, and Windows shows a warning when you open it: tap **More info**, then **Run anyway**. Download page: <https://tigg-z.github.io/TiggzTV/>

### What you need

| | What for | Where to get it | Cost |
|---|---|---|---|
| **An account on a server** (Silo, Jellyfin or Plex) | Films and series | The person who runs the server | Ask them |
| MDBList key | Lists, recommendations, your own ratings | [mdblist.com/preferences](https://mdblist.com/preferences/) | Free (1,000 requests a day) |
| M3U playlist | Live TV | Your TV provider | Depends on the provider |
| RPDB key | Ratings on the posters | [ratingposterdb.com](https://ratingposterdb.com/api-key) | Paid, from $2 a month |

Only the server account is necessary. You can add the others at any time, or never.

### Install

**Phone or tablet** (Android 7 or newer)

1. Open the [download page](https://tigg-z.github.io/TiggzTV/) on the phone and tap **Download TiggzTV**.
2. Open the file. Android asks if your browser may install apps: say yes, go back, and tap **Install**.
3. Open TiggzTV and sign in to your **main server**. For Silo or Jellyfin, type its address. For Plex, pick Plex and sign in with
   your Plex account. If a friend sent you a link, the address is filled in for you.

**TV** (Android TV or Google TV, Android 7 or newer)

1. Install the app **Downloader** from the TV's app store.
2. Type the code `4603250` in it, or this address: `github.com/Tigg-z/TiggzTV/releases/latest/download/TiggzTV-for-TV.apk`
3. Open TiggzTV and sign in: type your server's address, or pick **Plex account** and follow the code on the screen.
4. For Live TV and rating posters, set up your phone first. Then on the TV open **Settings**, the TiggzTV part, **Set up with
   your phone**, and scan the code with the phone. You can also type the addresses on the TV.

### Use it

**Phone and tablet.** The bar at the bottom has Home, Collections, For You, Live TV and Calendar.

- At the top of **Home** you switch between Movies, Series, Cartoons, Documentaries and, if you turn it on, Anime.
- **Pick for me** finds something when you cannot choose. The search also reads wishes such as "funny films under 90 minutes". Each suggestion says why it is there.
- **For You** is made from what you watched, and from your MDBList lists and Trakt if they were added. A title page shows More Like This.
- **Home rows**: hold a row title or tap Customise Home (phone); hold a card or open Settings, Home layout (TV). With Jellyfin
  or Plex, rows can be moved and hidden, not added.
- In **Live TV**, tap a channel to see what is on now and later, and set a reminder. Hold it to play at once. Swipe sideways on
  the picture to change the channel.
- After a film or an episode the app can ask for your rating (with an MDBList key).
- The player can skip the intro and go to the next episode. A Live TV channel that drops is connected again, and a backup is tried.

**TV.** The top bar has Cartoons, Docs, Live TV and, if you turn it on, Anime. In Live TV, the channel that you stand on shows what is
on, and OK plays it. The TiggzTV part of **Settings** holds Live TV, posters, updates and **Rows and the home button**, which opens
TiggzTV with the home button or adds rows to the TV's own home screen. Not every TV allows this.

**Updates**: from version 96, Android 12+ installs a new version after you leave the app, and Windows when you close it (switch: **Update by itself**). Older Android and Linux ask first. The app also tells you when there is a new version. You can also look in **Settings, TiggzTV** (on a TV: **Updates** on the same page as Live TV).

### Windows

A 64-bit PC, first version. Download it from the download page (**On a Windows PC**), open the `.exe`, click **More info**, then
**Run anyway**, and open TiggzTV from the Start menu. It has no widgets, casting or phone remote.

### Add the extras

Everything below is in the app under **Settings, TiggzTV**.

#### More than one server

On the phone, **Settings, TiggzTV, More servers** adds Jellyfin servers or a Plex account next to your main server. There is no
"which server" button: the main server is asked first, and the others fill in what it does not have. This part is new, so some
things may not work with each server. Plex has its own rules for playing away from home.

With more than one server, watched marks and resume points are copied between them (switch in **More servers**, not for
children's profiles), and a title page lists the other servers' copies. Downloads work from the main server only.

#### People in a home

Silo profiles work as before. Jellyfin: **Add an account** for each person. Plex: the Plex Home people show as profiles with their
PIN and limits. A child's profile gets no settings or sign-out (if a grown-up's profile or a PIN exists) and no adult channels.

#### Watch together

Profile menu, **Watch together**, **Start a party**; the others type the code and **Join**. Each plays their own copy. Not for
Live TV or for titles that a server did not recognise. A small relay passes the title's id, the position, play or pause and the
typed name; no video or logins. Silo's own Watch Party is off at first (Settings, General, Features).

#### Trakt (optional)

Off at first, per profile: **Settings, TiggzTV, Trakt, Connect Trakt**, then type the code on Trakt's page.

#### Phone as the TV's remote

TV: **Settings, TiggzTV**, switch on **Phone remote**, **Pair a phone**, scan the code, compare the number. Phone: **Settings,
TiggzTV, Open the TV remote**. Same Wi-Fi, TiggzTV open on the TV, same server to play a title there. Silo's own casting is off
on the TV at first; the switch is **Silo casting, without pairing**.

#### Lists and ratings: MDBList

1. Make a free account on [mdblist.com](https://mdblist.com).
2. Open [Preferences](https://mdblist.com/preferences/), then **API Access**, and copy the key.
3. In the app, open **Your lists (MDBList)** and paste the key. The app then makes your lists.

Each profile has its own key, so your ratings and somebody else's stay apart.

#### Live TV: M3U and guide

You need one thing from your TV provider: the **M3U address**. It is usually in the welcome email or on your account page, and
often looks like this:

```
http://provider.example:8080/get.php?username=NAME&password=PASSWORD&type=m3u_plus
```

1. In the app, go to **Live TV** and paste it in **Playlist address (M3U)**.
2. Leave **Guide address (XMLTV)** empty at first. With an address like the one above, the app finds the guide itself. If
   there is no guide, ask your provider for the "XMLTV" or "EPG" address and paste it there.
3. Tap **Save and load channels**.

Good to know:

- **Did your provider give you a server, a username and a password instead?** Put them into the example address above.
- **Do you have a file (`.m3u`)?** Tap **Use a playlist file**.
- The address contains your login. Do not share it or post it.
- Many providers allow one stream at a time. If the app says that your login is in use, stop Live TV on the other device.

#### Ratings on the posters: RPDB

1. Choose a plan on [Patreon](https://www.patreon.com/rpdb). The key comes by email.
2. Paste it in **Rating posters (RPDB)** and tap **Save and check the key**.

Without a key you see the normal posters.

#### A second phone or tablet

Tap **Save this device's setup**, send the file to the other device, and tap **Load a setup file** there. The file holds your
playlist login and your RPDB key, so share it only with your family. The MDBList key is not in it.

### Lock, offline and the look of the app

- **Lock settings** (off at first): settings and sign-out ask for your PIN first. It is the same PIN as for venue
  adverts, and you choose it when you switch the lock on.
- **Without your server** your watchlist and favourites stay on the screen. On a phone you can also download from Jellyfin and
  Plex, if the server allows it.
- **Name, icon and widgets** (phone): pick another name and icon under **Settings, TiggzTV**, and add widgets for Continue
  watching, Watchlist and search to the home screen.
- **On the TV's Apps page** you can move and hide apps.

### Venue adverts (TV app, for hotels and restaurants)

The TV shows your own pictures when nobody uses it. Open **Settings, TiggzTV, Venue adverts**.

**The PIN.** The PIN of a new TV is `0000`. When you switch the adverts on, the TV asks you for your own PIN of 4 digits; you
can change it later under **Change the PIN**. After a new PIN the TV shows a recovery code of 6 digits once. Write it down:
if you forget the PIN, type the code in its place. The code works on that TV only. Without the PIN and the code, clear the
app's data in the TV's settings and set TiggzTV up again.

**Where the adverts come from.** Send pictures from a phone with the code on the TV, or link a place that you change from
anywhere: a Google Drive folder shared with "Anyone with the link", or a text file on a web server with one address on each
line. Pictures (JPG, PNG, WebP, GIF, HEIC, and the first page of a PDF) and short videos (MP4, MOV, MKV, WebM, up to about
100 MB each). The TV looks there every hour and keeps a copy, so the adverts still show without internet. The Drive link uses
Google's public folder page and can stop working if Google changes it; the text file always works.

**Adverts that can't be skipped.** A switch of its own, off at first. One picture for 5 to 10 seconds when TiggzTV starts,
before a film or a show starts, and every 5 to 30 minutes on Home. No button closes it. It never shows over live TV or over a
film that runs.

### If something does not work

First check the known issues: <https://tigg-z.github.io/TiggzTV/known-issues.html>

| Problem | Try this |
|---|---|
| A Samsung phone blocks the install or an update | Auto Blocker does this. Settings, Security and privacy, Auto Blocker: switch it off, install, switch it on again. |
| "App not installed" | Remove an older TiggzTV first, then install again. |
| "The server refused the login" in Live TV | Copy the M3U address again. Your subscription may have ended. |
| Live TV does not load on Wi-Fi | Try mobile data. If that works, your network or a blocker (ad blocker, private DNS, VPN) stops it. |
| Channels, but no guide | Add the XMLTV address. Not each channel has a guide. |
| Normal posters with an RPDB key | RPDB may not know the title, or your key has no requests left. |
| Something else | **Settings, TiggzTV, Share a problem report** makes a file without your logins and keys. From version 96 the button is **Settings, TiggzTV, Report a problem**. |

### Your data

Keys, playlist addresses and logins stay on your device. The app sends them only to the service they belong to, or to your own
TV when you ask for it. Watch together uses a small relay, as described above.

TiggzTV uses Trakt but is not endorsed or certified by Trakt.


## For people who change the app

### Get the source

The public repository holds the download page and this guide. The source of each version is `TiggzTV-source.zip` in its
[release](https://github.com/Tigg-z/TiggzTV/releases/latest). Download it, unzip it, and open the `TiggzTV` folder in your
editor or start Claude Code in it. The zip has no git history, so run `git init` and make one commit before you change things.

If you pasted this file into a chat, Claude cannot see the code. Give it the files that it asks for.

### Modules

| Folder | Holds |
|---|---|
| `androidApp/` | Phone and tablet app |
| `androidTvApp/` | TV app, with its own app id |
| `android-shared/` | Android code that both apps use: playback, common UI, settings |
| `shared/` | Kotlin Multiplatform: network, models, view models. The Jellyfin and Plex bridge is in `shared/src/androidMain/kotlin/org/siloserver/silo/bridge` |
| `libass-bridge/` | Subtitle drawing |
| `baselineprofile*/` | Start-up speed profiles |
| `tigztv/` | Name and texts (`brand/`), starter lists (`catalogue/`), download page (`site/`), version number |
| `docs/` | Silo's notes on its API and on playback |

Folders, packages and class names say `tigz` or `TigzTV`. The name on screen is TiggzTV.

### What TiggzTV adds, and where

Most of it is in a `tigz` package, so that updates from Silo merge with less work.

Both apps (`android-shared/src/androidMain/kotlin/org/siloserver/silo/android/tigz`):
`TigzSettings.kt` (settings, encrypted on the device), `RpdbPosters.kt` (rating posters), `MdbList.kt` and `RatingQuestion.kt`
(ratings), `PosterMarks.kt` (icons on posters), `SetupFile.kt`, `livetv/` (M3U, XMLTV guide, search, reminders), `foryou/`
(For You, taste, More Like This), `trakt/`, `party/` (watch together), `remote/` (phone remote), `tv/` (phone-to-TV setup),
`update/` (update check and install). Watch progress between servers is `WatchSync.kt` in the bridge; Plex Home people are
`PlexPeople.kt`. The party relay and its message format are in `tigztv/party/`; the PC apps are in `desktopApp/`.

Phone only (`androidApp/src/androidMain/kotlin/org/siloserver/silo/android/tigz`):
`TigzSettingsActivity.kt` (the settings page), `setup/` and `builder/` and `silolists/` (first-time setup, friend link),
`livetv/` (screens), `explore/` (Pick for me, search in plain words), `calendar/`, `alerts/` (new episodes), `servers/`
(more servers), `widget/`, `ProblemReports.kt`.

TV only (`androidTvApp/src/androidMain/kotlin/org/siloserver/silo/tv/tigz`):
`livetv/`, `home/` (home screen mode and rows), `TvHub.kt` (top bar), `TvRating.kt`, `TvUpdate.kt`,
`TigzTvSetupActivity.kt`.

### How the main parts work

- **Server.** The app speaks Silo's `/api/v2`. For Jellyfin and Plex, a bridge under the network client answers those calls
  from the other server, so screens and player stay the same. The main server is asked first.
- **MDBList.** Optional, one key per profile. Without a key the app works as Silo does.
- **Live TV.** The viewer types an M3U address (or picks a file) and, if needed, an XMLTV address. The app has no channels.
- **Updates.** `update/AppUpdate.kt` reads `version.json` from the latest public release once a day, downloads the APK and
  hands it to Android. There is no login or token in the app.

### Build

You need JDK 21, the Android SDK with platform 37.1 (Android Studio can install it), and internet for the first build.
Set `ANDROID_HOME`, or put `sdk.dir=...` in `local.properties`.

```bash
./gradlew :androidApp:assembleDebug      # phone and tablet
./gradlew :androidTvApp:assembleDebug    # TV
```

The APKs are in `<module>/build/outputs/apk/`. Android does not install your build over the official app, because the
signature differs: remove the official app first. Save the setup file before you do that.

Tests that cover what TiggzTV adds:

```bash
./gradlew :shared:testDebugUnitTest :androidApp:testDebugUnitTest --tests 'org.siloserver.silo.android.tigz.*'
```

For a release build, set `SILO_RELEASE_KEYSTORE`, `SILO_RELEASE_KEYSTORE_PASSWORD` and `SILO_RELEASE_KEY_ALIAS` to your own key.
The file `tigztv/sideload.jks` that the workflow names is not in the zip.

`.github/workflows/tigztv.yml` is the build on GitHub, and `tigztv-publish.yml` copies a chosen version to the public
repository. In your own copy, change `PUBLIC` there and `Downloads` in `update/AppUpdate.kt` to your repository (for a PC app also the key in `UpdateSeal.kt`), or your app
will take its updates from the official one and refuse to install them.

### Rules when you change it

- Keep it fast. No new work before Home shows, no network or disk read for each card, heavy work off the main thread.
- Keys, playlist addresses, logins and server addresses are typed into the app. Never put them in code, logs or git.
- Problem reports stay on the device until the viewer shares them. Do not add tracking.
- Keep new code in the `tigz` packages where you can.
- `tigztv/brand/make_strings.py` puts the app's name into Silo's texts. Run it again after an update from Silo.
- If you share your version: the AGPL asks you to share its source. The Silo name and logo are not yours to use
  (`TRADEMARK.md`), and please pick a name other than TiggzTV.
- The app is not for piracy. Do not add channel lists, playlists or sources of content.
