# TiggzTV

An app for Android phones, tablets, Android TV and Windows PCs to watch from your own [Silo](https://github.com/Silo-Server), Jellyfin or Plex
server, with film and series lists, Live TV, and ratings on the posters.

**[Get the app](https://tigg-z.github.io/TiggzTV/)**

| Your device | Get | How |
|---|---|---|
| Android phone or tablet | `TiggzTV.apk` | [Install on a phone](#phone-or-tablet) |
| Android TV or Google TV | `TiggzTV-for-TV.apk` | [Install on a TV](#tv) |
| Windows PC (first version) | `TiggzTV-Windows.exe` | [Install on Windows](#windows) |

Apps for iPhone, iPad, Apple TV, Linux, Mac, Samsung and LG TVs and Fire TVs with Vega OS (not Fire OS) are early. When one is ready to try, it is on the [download page](https://tigg-z.github.io/TiggzTV/) under **Test versions**, and faults can be [reported here](https://github.com/Tigg-z/TiggzTV/issues/new/choose).

**Versions:** whole numbers (95, 96) are main releases with new features. A number with a point (95.1) holds only bug fixes and comes out as soon as it is ready.

TiggzTV has no films, series or channels of its own. It shows what is on your server and in your playlist.

## What it looks like

<p>
<img src="shots/tv-home.jpg" width="620" alt="TiggzTV on a TV">
</p>
<p>
<img src="shots/phone-home.jpg" width="200" alt="Home on a phone">
<img src="shots/phone-films.jpg" width="200" alt="Films on a phone">
<img src="shots/phone-live-tv.jpg" width="200" alt="Live TV on a phone">
</p>

- **Silo, Jellyfin and Plex** in one app, with the same watch progress on all of them.
- **Live TV** from your own playlist, next to your films and series.
- **Pick for me** and a search that reads plain words.
- **Watch together** with friends who have their own servers, **Trakt** if you want it, and your phone as the TV's remote.

> Version 96 is new and has not been tried on a real device yet. Faults: [known issues](https://tigg-z.github.io/TiggzTV/known-issues.html).

**[All features, more pictures, and which app is right for you](https://tigg-z.github.io/TiggzTV/features.html)**

## What you need

| | What for | Where to get it | Cost |
|---|---|---|---|
| **An account on a server** (Silo, Jellyfin or Plex) | Films and series | The person who runs the server | Ask them |
| MDBList key | Lists, recommendations, your own ratings | [mdblist.com/preferences](https://mdblist.com/preferences/) | Free (1,000 requests a day) |
| M3U playlist | Live TV | Your TV provider | Depends on the provider |
| RPDB key | Ratings on the posters | [ratingposterdb.com](https://ratingposterdb.com/api-key) | Paid, from $2 a month |

Only the server account is necessary. You can add the others at any time, or never.

## Install

### Phone or tablet

Android 7 or newer.

1. Open the [download page](https://tigg-z.github.io/TiggzTV/) on the phone and tap **Download TiggzTV**.
2. Open the file. Android asks if your browser may install apps: say yes, go back, and tap **Install**.
3. Open TiggzTV and sign in to your **main server**. For Silo or Jellyfin, type its address. For Plex, pick Plex and sign in with
   your Plex account. If a friend sent you a link, the address is filled in for you.

### TV

Android TV or Google TV, Android 7 or newer.

1. Install the app **Downloader** from the TV's app store.
2. Type the code `4603250` in it, or this address: `github.com/Tigg-z/TiggzTV/releases/latest/download/TiggzTV-for-TV.apk`
3. Open TiggzTV and sign in: type your server's address, or pick **Plex account** and follow the code on the screen.
4. For Live TV and rating posters, set up your phone first. Then on the TV open **Settings**, the TiggzTV part, **Set up with
   your phone**, and scan the code with the phone. You can also type the addresses on the TV.

### Windows

A 64-bit Windows PC. This is a first version: it has had much less testing than the phone and TV apps.

1. Open the [download page](https://tigg-z.github.io/TiggzTV/) on the PC, open **On a Windows PC**, and click **Download for Windows**.
2. Open `TiggzTV-Windows.exe`. Windows shows a blue warning, because the app has no paid certificate: click **More info**, then **Run anyway**.
3. Open TiggzTV from the Start menu and sign in to your main server, as on a phone.

The PC app is the phone app in a window. It has no home screen widgets, no casting and no phone remote.

### Mac (test version)

It is on the [download page](https://tigg-z.github.io/TiggzTV/) under **Test versions**. It needs macOS 12 or newer.

1. Open the Apple menu, **About This Mac**. "Apple M..." means take `TiggzTV-Mac-arm64.tar.gz`; "Intel" means `TiggzTV-Mac-x64.tar.gz`.
2. Double-click the downloaded file and drag **TiggzTV** to Applications.
3. The app is not signed by Apple. Open **Terminal**, paste this line and press Enter:
   ```
   xattr -dr com.apple.quarantine /Applications/TiggzTV.app
   ```
4. Open TiggzTV and sign in.

Tried only on test machines with macOS 15.8. Not tried: a real Mac, sound, sign-in, films from a server and Live TV.

### iPhone, iPad and Apple TV (test version)

It is on the [download page](https://tigg-z.github.io/TiggzTV/) under **Test versions**. It needs an account on a **Silo** server, also for Live TV; Jellyfin and Plex do not work in this version. iPhone and iPad need iOS 18 or newer, Apple TV needs tvOS 26.

- **iPhone and iPad:** install [SideStore](https://sidestore.io) (you need a computer once), download `TiggzTV-iOS.ipa` on the phone, then in SideStore open **My Apps**, tap **+** and pick the file. With a free Apple account the app stops after 7 days until SideStore refreshes it.
- **Apple TV:** pair it (**Settings, Remotes and Devices, Remote App and Devices**) in [atvloadly](https://github.com/bitxeno/atvloadly) on a computer, pick `TiggzTV-tvOS.ipa` and click **Install**. Use a spare Apple account.

A test channel played in Apple's simulator for iPhone and Apple TV; iPad: not yet. Nothing has run on a real device. Not in this version: TV guide, rating posters, MDBList, Pick for me, other servers and updates inside the app.

## Use it

**Phone and tablet.** The bar at the bottom has Home, Collections, For You, Live TV and Calendar.

- At the top of **Home** you switch between Movies, Series, Cartoons, Documentaries and, if you turn it on, Anime.
- **Pick for me** finds something when you cannot choose. The search also reads wishes such as "funny films under 90 minutes". Each suggestion says why it is there.
- **For You** is made from what you watched, and from your MDBList lists and Trakt if you added them. A title page shows **More Like This**.
- **Your Home:** hold a row title, or tap **Customise Home**, to move, hide or add rows. With Jellyfin or Plex you can move and hide them.
- In **Live TV**, tap a channel to see what is on now and later, and set a reminder. Hold it to play at once. Swipe sideways on
  the picture to change the channel.
- After a film or an episode the app can ask for your rating (with an MDBList key).
- The player can skip the intro and go to the next episode. A Live TV channel that drops is connected again, and a backup is tried.

**TV.** The top bar has Cartoons, Docs, Live TV and, if you turn it on, Anime. In Live TV, the channel that you stand on shows what is
on, and OK plays it. The TiggzTV part of **Settings** holds Live TV, posters, updates and **Rows and the home button**, which opens
TiggzTV with the home button or adds rows to the TV's own home screen. Not every TV allows this.
Hold a card on Home to move its row to the top or to hide it. **Settings, Home layout** has the rest.

**Updates** (from version 96): on Android 12 or newer, a new version installs after you leave the app, never while
something plays; the first time Android asks. Windows installs it when you close the app. The Mac test version does not update itself yet. Older Android and Linux ask
you first. You can switch it off with **Update by itself**. The app also tells you when there is a new version. You can also look in **Settings, TiggzTV** (on a TV: **Updates** on the same page as Live TV).

## Add the extras

Everything below is in the app under **Settings, TiggzTV**.

### More than one server

On the phone, **Settings, TiggzTV, More servers** adds Jellyfin servers or a Plex account next to your main server. There is no
"which server" button: the main server is asked first, and the others fill in what it does not have.

- **Same watch progress on all servers:** watched marks and where you stopped are copied between them. The switch is in
  **More servers** and is on at first. Children's profiles are left alone.
- **One title, every copy:** a film that is on more than one server shows the other copies on its page.

This part is new, so some things may not work with each server. Plex has its own rules for playing away from home.
Downloads work from the main server only.

### People in your home

- **Silo** profiles work as before.
- **Jellyfin:** add each person with **Add an account**. Each one has their own watchlist.
- **Plex:** the people of your Plex Home show as profiles, with their PIN and limits.

A child's profile gets no settings or sign-out (if a grown-up's profile or a PIN exists) and no channels marked as adult.

### Watch together

Each person plays their own copy from their own server, and play, pause and jumps stay together.

1. Open the profile menu and pick **Watch together**, then **Start a party**.
2. Give the code to the others. They pick **Watch together**, type the code and tap **Join**.
3. Pick something to watch.

It works with films and episodes that your servers have recognised, not with Live TV. The apps send only the title's id, the
position, play or pause, and the name that you type, through a small relay. No video and no logins go through it.

### Trakt (optional)

Off at first, and each profile connects by itself. In **Settings, TiggzTV**, under **Trakt**, tap **Connect Trakt** and
type the code on Trakt's page. What you watch and rate, and your watchlist, then go to your Trakt account. If your server or
another app already sends what you watch, switch off **Send what I watch to Trakt**.

### Your phone as the TV's remote

1. On the TV, open **Settings, TiggzTV**, switch on **Phone remote** and pick **Pair a phone**.
2. Scan the code with the phone's camera and check that both show the same number.
3. After that, open **Settings, TiggzTV, Open the TV remote** on the phone.

Both need the same Wi-Fi, TiggzTV must be open on the TV, and to play a title on the TV both must use the same server.
Silo's own cast button is now **off** on the TV at first, because it asks for no pairing. To use it, switch on
**Silo casting, without pairing** on the TV.

### Lists and ratings: MDBList

1. Make a free account on [mdblist.com](https://mdblist.com).
2. Open [Preferences](https://mdblist.com/preferences/), then **API Access**, and copy the key.
3. In the app, open **Your lists (MDBList)** and paste the key. The app then makes your lists.

Each profile has its own key, so your ratings and somebody else's stay apart.

### Live TV: M3U and guide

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

### Ratings on the posters: RPDB

1. Choose a plan on [Patreon](https://www.patreon.com/rpdb). The key comes by email.
2. Paste it in **Rating posters (RPDB)** and tap **Save and check the key**.

Without a key you see the normal posters.

### A second phone or tablet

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

## If something does not work

| Problem | Try this |
|---|---|
| A Samsung phone blocks the install or an update | Auto Blocker does this. **Settings, Security and privacy, Auto Blocker**: switch it off, install, switch it on again. |
| "App not installed" | Remove an older TiggzTV first, then install again. |
| "The server refused the login" in Live TV | Copy the M3U address again. Your subscription may have ended. |
| Live TV does not load on Wi-Fi | Try mobile data. If that works, your network or a blocker (ad blocker, private DNS, VPN) stops it. |
| Channels, but no guide | Add the XMLTV address. Not each channel has a guide. |
| The phone remote does not find the TV | Use the same Wi-Fi, keep TiggzTV open on the TV, and check that **Phone remote** is on. |
| Normal posters with an RPDB key | RPDB may not know the title, or your key has no requests left. |
| Something else | **Settings, TiggzTV, Share a problem report** makes a file without your logins and keys. From version 96 the button is **Settings, TiggzTV, Report a problem**. |

**Testing it for us?** Look at the [known issues](https://tigg-z.github.io/TiggzTV/known-issues.html) first: what is broken, what is being worked on and what nobody has tried yet.

Problems and ideas can be [posted here](https://github.com/Tigg-z/TiggzTV/issues/new/choose) with a GitHub account. Never post logins, keys or playlist links.

## Your data

Keys, playlist addresses and logins stay on your device. The app sends them only to the service they belong to, or to your own
TV when you ask for it. **Watch together** is the one part that uses a relay of this app, as described above. More in the [privacy page](https://tigg-z.github.io/TiggzTV/privacy.html).

TiggzTV uses Trakt but is not endorsed or certified by Trakt.

## The honest bit

I simply wanted a nice app, so I built one on top of the Silo app. That is the whole story.

It is **not intended for piracy**. The app comes with no films, no series, no channels and no accounts. What you connect to it,
and how you got it, is up to you: that is your responsibility, not mine. Please use servers and TV services that you have the
right to use.

## About

**TiggzTV is free.** It has no ads and nothing to buy. If you paid for it, someone tricked you. The name TiggzTV and its logo are
not part of the licence below: a changed copy must use its own name and logo.

TiggzTV is a changed version of [Silo for Android](https://github.com/Silo-Server/silo-android). It is not made or endorsed by the
Silo team, Jellyfin, Plex, MDBList or RPDB. Licence: [AGPL-3.0-or-later](LICENSE). The full source code of each version is
`TiggzTV-source.zip` in its [release](https://github.com/Tigg-z/TiggzTV/releases/latest).

To change or build the app, read [CLAUDE.md](CLAUDE.md). It explains the source for people, and for Claude.
