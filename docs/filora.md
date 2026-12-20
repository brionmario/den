# Filora

> This is the README of **[Filora](https://github.com/PasinduYeshan/filora)** by
> Pasindu Yeshan, which [The Den](../README.md) is based on. It covers the
> Android TV and Android phone apps, which are in this repository unchanged.

*Your stories. Your screens.*

[![Release](https://img.shields.io/github/v/release/PasinduYeshan/filora)](https://github.com/PasinduYeshan/filora/releases/latest)
[![Licence](https://img.shields.io/github/license/PasinduYeshan/filora)](../LICENSE)
![Android TV 7.0+](https://img.shields.io/badge/Android%20TV-7.0%2B-3DDC84?logo=android&logoColor=white)
![Kotlin](https://img.shields.io/badge/Kotlin-Compose%20for%20TV-7F52FF?logo=kotlin&logoColor=white)

**A free, open-source Android TV and Google TV app for movies and series that
plays through your own Real-Debrid, AllDebrid or TorBox account**, with an Android
phone app and a native iPad app alongside it. It remembers the
version you picked, never plays a guessed file, and turns on subtitles in your
language. No account with us, no ads, no tracking.

**[Download the APK](https://github.com/PasinduYeshan/filora/releases/latest)**
· [Website](https://filora.yeshandev.com)
· [Features](https://filora.yeshandev.com/features/)
· [Guide](https://filora.yeshandev.com/guide/)
· [Roadmap](https://filora.yeshandev.com/roadmap/)

> Inspired by **[Kinema](https://github.com/ThilinaTLM/kinema)** by
> [ThilinaTLM](https://github.com/ThilinaTLM), a desktop app for movies and
> series. This is an independent Android TV app, not an official Kinema
> client. Please report issues with this app here.

![Filora on Android TV: a show's page with its backdrop, Continue S2 E7 with 47 min left, round buttons for Trailer, Watchlist, Cast, More like this and About that name themselves on focus, the seasons, and the episodes in a row that moves with the remote](media/title-page.gif)

## Contents

- [What makes it different](#what-makes-it-different)
- [New in 2.0](#new-in-20)
- [New in 1.2](#new-in-12)
- [Also in the app](#also-in-the-app)
- [On Android phones](#on-android-phones)
- [On iPad](#on-ipad)
- [What it doesn't do](#what-it-doesnt-do)
- [Install](#install)
- [Getting started](#getting-started)
- [FAQ](#faq)
- [Build from source](#build-from-source)
- [How it works](#how-it-works)
- [Contributing](#contributing)
- [Credits and licence](#credits-and-licence)
- [Disclaimer](#disclaimer)

## What makes it different

- **Remembers the version you picked.** Watched episode one in 4K? Episode
  two's sources open with the matching version at the top, marked *Like the last episode you played*, so the picture and sound
  stay the same all season.
- **Plays the episode you chose, or tells you why not.** A season pack holds
  many files. Filora picks the one that matches your season and episode, and
  if it can't be sure it asks you to try another source. It never falls back
  to "the largest file".
- **Subtitles on, in your language.** Set your languages once. Subtitles in
  them come on by themselves, with readable names like *English · SDH*, and
  your choice carries over to the next episode. No subtitles in your
  language? Search OpenSubtitles from the player; Filora sends the file's
  hash, so subtitles made for that exact file can be found.
- **Keys from your phone.** Scan a QR code on the TV, paste your keys on your
  phone, and the TV checks each one and ticks it off on both screens.
- **Smooth on the TV you already have.** 8 to 20 ms a frame in the release
  build, on a 32-bit TV too.

## New in 2.0

- **A new name and look.** Kinema is now Filora, in Midnight Violet. Whatever
  the remote is on takes one lavender fill, so focus is easy to follow. 2.0
  installs over 1.2.0 and keeps your settings, progress and Watchlist.
- **Filters on Movies and Shows.** Genre, Year, Rating, Language and Sort sit
  under the tabs. Pick one and the rows give way to a grid of matching titles,
  with a line that says what you chose and how many there are (*Crime, in
  Korean, from the 2010s, rated 7+ · 26 movies*). *Clear* brings the rows
  back. Language also has *Made in*, for countries.
- **A score on every poster.** Posters show the year and the score their list
  gave (*2019 · TMDB 7.9*, or *IMDb 8.5* from Cinemeta), and the title page
  shows both.
- **The player tries another source by itself.** When a source won't start,
  Filora tries up to two more, same quality first, and says so in the corner.
  If none play, the list opens with the ones that failed marked.
- **Ends at.** The player shows the time the video ends, and it moves later
  while you pause.
- **A loading screen** between Play and the picture: the title over its
  backdrop, the episode, and what is happening (finding the best source,
  getting it ready, starting).
- **Back returns to the poster you opened**, on every row and tab.
- **Continue watching after a finished episode.** An old pause before an
  episode you finished no longer comes back; the show offers the next one.
- **Smaller and quicker.** The app is 2.7 MB (4.9 MB before), Search opens
  without a pause, and screens fade in quickly instead of cross-fading.
- **Kinder dialogs.** Holding OK on a card asks before removing it, with *Keep
  it* first, and the hold no longer answers for you.

## New in 1.2

- **Search as you type.** Search has its own keyboard beside the results, so
  they change with every letter. Suggestions under it offer categories
  (*Crime shows*), people and titles; before you type, the categories to
  browse. The TV's own keyboard is one key away for other languages, and the
  microphone now listens inside Filora: it pulses while it hears you and the
  words fill the box.

  ![Typing crime on Filora's keyboard: with each letter the results beside it change, and the suggestions under the keys become Crime shows, Crime movies and matching titles](media/search.gif)

- **A page for every category, and for people.** Every genre, plus Anime,
  Korean and Indian with TMDB, lists shows or movies and loads more as you go
  down, ordered by *Popular*, *Top rated* or *Newest*. Pick an actor in
  Search to see what they're best known for. Home gets a row of categories,
  titles like the last one you watched, and rows for the genres you watch
  most.

  ![Home's Browse by category row: Crime opens a page of crime movies, and moving down loads more posters](media/categories.gif)

- **Continue watching opens a Resume screen.** The episode you were on, how
  far in, and *Resume* focused, so OK again carries on. *Play from
  beginning*, *Episodes and more* and *Next episode* are under it. After you
  watch, Back takes you to the title's page.
- **A cleaner title page.** *Play* (or *Continue*, *Resume*) in violet, then
  round buttons that name themselves on focus: *Trailer*, which plays in the
  YouTube app, *Watchlist*, *Mark watched* for a film, and with TMDB *Cast*
  and *More like this*.

  ![FROM in Continue watching opens its Resume screen with Resume S2 E7 focused; Episodes and more opens the title page, where focus moves along the round buttons and each names itself](media/resume.gif)

- **When you press Play.** Settings → Playback chooses *Show the list*,
  *Best 4K* or *Best 1080p* (the best source up to that quality, the release
  like the last one you played first), or *From your account* (only a source
  already in your debrid account). When Filora picks, it passes over DTS and
  TrueHD audio unless External player is on. Back while it prepares shows the
  list, and *Choose source* beside Play opens the list without starting one.
- **Sources that are easier to pick from.** An *In your account* label on
  releases ready to stream, and *Filter*, a panel with quality and audio
  language side by side, each choice showing how many sources it leaves.

- **Other sources from the player.** *Sources* under the seek bar (and *Other
  sources* in the Back panel) opens the list with the playing source first; the
  one you pick starts where you were, and Back carries on with the one playing.
  A source that won't play offers *Pick another source*.

- **Titles not out yet** stay off the rows. Search still finds them, with the
  release day on the poster, and their page says when they come out.
- More TVs that showed a green screen with sound now show the picture, and
  poster rows return to the poster you left.

## Also in the app

- **A page for every title**: the backdrop, how far you got, and the seasons
  with their episodes in a row; hold OK on one to mark it watched.
- **The next episode, automatically**: when the credits start, a 10-second
  countdown plays it in the same version you were watching. *Watch credits*
  stays, and an *Up next* screen shows the next episode's story. After a film
  or the last episode, a *Finished* screen offers *Watch again*.
- **Skip intros, recaps and credits**: a small *Skip intro* button while one
  plays, or skip automatically. Times come from
  [IntroDB](https://introdb.app), which gets the IMDb ID, season and episode
  you play.
- **Where you are, on every poster**: a progress bar, the episode (S2 E4) and
  the time left. Hold OK on a poster in *Continue watching* to take it off the
  row.
- **Watchlist and history**: each show says what's next (*Next: S4 E6*), new
  episodes get a badge, and *History* lists what you played by day. All of it
  stays on the TV.
- **Catalog from Cinemeta or TMDB**: popular, genre, Trending and Top rated
  rows, seasons, episodes and ratings. TMDB is optional and uses your own
  token; it adds people, cast, *More like this*, and Anime, Korean and Indian.
- **Sources from a stream addon**, ranked by Filora's rules, with
  Dolby Vision, HDR10+, audio, codec and language labels. Cinema recordings
  and repeats of the same release are hidden, and *Show all* has the rest;
  size never hides a source.
- **A player for the remote** (Media3): OK pauses, Left and Right seek 10
  seconds, Back opens the title panel. All the keys are in the
  [guide](https://filora.yeshandev.com/guide/#watching).
- **Subtitle style**: a soft shadow or a black box, in three sizes, lifted
  above the player controls.
- **External player**: hand a stream to VLC or Kodi for formats your TV can't
  play.
- **Your tokens stay on the TV**, encrypted with an Android Keystore key.

Every feature, with pictures, is on the
[features page](https://filora.yeshandev.com/features/); what changed in
each version is in [Releases](https://github.com/PasinduYeshan/filora/releases).

## On Android phones

The TV app answers only the remote, so on a phone it ignores taps. Phones have
their own app, `filora-phone.apk`, built from the same code with a touch UI:
tabs at the bottom (Home, Movies, Shows, Watchlist, Search), the same title
pages, sources and rules, and a player that turns sideways, with tap for the
controls and a double tap on either side to go back or on 10 seconds. Keys are
typed or pasted in Settings and stay on the phone, encrypted with an Android
Keystore key. It runs on Android 7.0 (API 24) or later.

<img src="media/phone.gif" width="320" alt="Filora on an Android phone: Home with category chips, Movies with Genre, Year, Rating and Language filters, a locked Year filter explaining it needs a TMDB key, Search with category tiles, and Watchlist's history">

**Install:** on the phone, open
`github.com/PasinduYeshan/filora/releases/latest/download/filora-phone.apk`,
allow your browser to install apps when Android asks, and open the file. It
updates itself from **Settings → About**, as the TV app does. The phone app and
the TV app have separate libraries; nothing is shared between them.

## On iPad

The iPad app is native Swift and SwiftUI, in `ios/`, with the same rules as
the TV app: the version you picked, never a guessed file, and subtitles in
your language. It has the same tabs, title pages and player, made for touch,
with Picture in Picture, AirPlay and lock-screen controls, and your keys stay
in the iPad's Keychain. It needs iPadOS 18 or later.

**Install:** download `filora-ipad-1.1.0.ipa` from the
[iPad release](https://github.com/PasinduYeshan/filora/releases/tag/ipad-v1.1.0)
and install it with [AltStore](https://altstore.io) or
[Sideloadly](https://sideloadly.io), which sign it with your own Apple ID.
With a free Apple ID the app has to be signed again every 7 days (AltStore can
do this by itself); with a paid developer account, once a year.

**With a Mac and Xcode:** connect the iPad, turn on Developer Mode on it, add
your Apple ID in Xcode › Settings › Accounts, then run:

```sh
brew install xcodegen
scripts/ipad-install.sh --bundle-id com.yourname.filora
```

It finds your team and the iPad, builds, signs with your Apple ID, installs and
says when the signature runs out. Run it again before then to renew it; your
library and keys are kept. The app ID must be one of yours, since
`com.yeshandev.kinema` belongs to another team.

![Filora on an iPad: The Lord of the Rings: The Fellowship of the Ring with its backdrop, 2001, 179 min, IMDb 8.9, its story, Play in violet, and round buttons for Watchlist, Mark watched and About](screenshots/ipad.jpg)

## What it doesn't do

- **No debrid account, no playback.** Every stream plays through your
  Real-Debrid, AllDebrid or TorBox account.
- **No Play Store.** You sideload the APK (see [Install](#install)).
- **No sync.** Your library and tokens stay on one TV and are not backed up.
- **No touch in the TV app.** It answers the remote only; on a phone, install
  the [phone app](#on-android-phones).
- **No DTS or TrueHD in the built-in player** on TVs that can't decode them.
  Use an external player such as VLC or Kodi for those.

If something doesn't work on your TV,
[open an issue](https://github.com/PasinduYeshan/filora/issues) with its
model and Filora's version from Settings → About.

## Install

Install the APK from
[GitHub Releases](https://github.com/PasinduYeshan/filora/releases/latest).
For a phone, see [On Android phones](#on-android-phones); for the iPad, see
[On iPad](#on-ipad).
It runs on Android TV and Google TV 7.0 (API 24) or later, on ARM (32 and
64-bit) and x86_64.

**Without a computer:** install the free *Downloader* app on the TV, allow
it to install unknown apps, and enter this address in it:
`github.com/PasinduYeshan/filora/releases/latest/download/filora.apk`

**With a computer (adb):**

1. On the TV, turn on *Developer options* and *USB debugging* (or *Network
   debugging*), and note the TV's IP address.
2. Download `filora.apk` from the latest release, then run:

   ```sh
   adb connect <tv-ip>:5555
   adb install -r filora.apk
   ```

To update, open **Settings → About → Check for updates**. Filora asks GitHub
for the latest release only when you press it, then downloads the APK, checks
it against the release's SHA-256 and hands it to Android, which asks you to
confirm. The first time, Android also asks you to allow Filora to install apps.
Installing the newer APK over the old one, as above, works too. Either way your
library and tokens are kept. A copy built from source is signed with another
key, so About says so instead of offering release updates.

## Getting started

> These steps are for Filora's own releases. In The Den, built from this
> repository, keys are added once on the computer instead:
> [The admin page](../README.md#the-admin-page).

1. Open **Settings → From your phone** and scan the QR code. On the page it
   opens, paste your Real-Debrid, AllDebrid or TorBox key from
   [real-debrid.com/apitoken](https://real-debrid.com/apitoken),
   [alldebrid.com/apikeys](https://alldebrid.com/apikeys) or
   [torbox.app/settings](https://torbox.app/settings). The TV checks it
   and shows *Connected*. The page runs on the TV itself, only while that
   screen is open, at an address that changes each time; use it on your home
   network. You can also type keys with the remote in **Settings → Debrid
   account**.
2. Optional: add a TMDB API Read Access Token from
   [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api) and
   switch **Settings → Catalog** to TMDB.
3. Optional: in **Settings → Subtitles and audio**, choose your languages. To
   search for subtitles online, add a free
   [OpenSubtitles](https://www.opensubtitles.com) API key (under *API
   consumers* in your OpenSubtitles profile), and sign in if you download
   more than a few files a day.
4. Pick a title and press Play. Choose a source, or let Filora choose:
   **Settings → Playback → When you press Play**.

Step-by-step guides, with pictures, are on the
[website](https://filora.yeshandev.com/guide/).

## FAQ

**A source says "try another stream".** Filora couldn't tell which file in
that source is your episode, so it stopped instead of playing the wrong one.
Pick another source.

**How do I turn subtitles on or off?** They are on by default, in your
preferred languages (English unless you change it), when the video has them.
While playing, press OK, then choose the captions button to pick another track
or *Off*. To keep them off, choose *Off* under Subtitles in
Settings → Subtitles and audio.

**The source I picked isn't right.** Choose *Sources* under the seek bar, or
*Other sources* in the Back panel. The source you pick starts where you were.
To pick before anything starts, use *Choose source* beside Play.

**Is it the same as Stremio?** No. It uses some of the same public addons,
such as Cinemeta, but is a separate app with its own library and player.

More answers are on the [website](https://filora.yeshandev.com/#faq-title).

## Build from source

Needs: JDK 17 and the Android SDK (platform 36). It's a plain Gradle build,
so Android Studio alone is enough.

```sh
cd android && ./gradlew :app:assembleRelease    # the TV app
cd android && ./gradlew :phone:assembleRelease  # the phone app
```

Install the release build when testing on a TV: a debug build of a Compose
app is several times slower there (250 ms per frame in debug against 8 to
20 ms in release on the same TV). Without a release key in the environment
the release build is signed with your local debug key.

```sh
scripts/tv-install.sh 192.168.1.20   # your TV's address; builds, installs, opens the app
```

It keeps the app's data, and stops with a clear message if the TV has Filora signed with a
different key rather than uninstalling it. `KINEMA_TV_ADDRESS` saves typing the
address each time.

Tests:

```sh
(cd android && ./gradlew testDebugUnitTest)  # rules, parsers, debrid flows (mock server), cache
```

**iPad.** The iPad app is native Swift and SwiftUI, in `ios/` (iPadOS 18 or
later). `scripts/ipad-install.sh` builds, signs and installs it on a connected
iPad (see [On iPad](#on-ipad)); to work on it in Xcode:

```sh
brew install xcodegen
cd ios && xcodegen generate && open Kinema.xcodeproj
(cd ios/KinemaKit && swift test)  # the shared rules, against the same cases as Android
```

Signed releases are built with `scripts/release.sh`, which reads the release
key from the `KINEMA_TV_KEYSTORE*` environment variables. An `ipad-vX.Y.Z` tag
builds the unsigned iPad `.ipa` and publishes it as its own release.

Conventions for the code, UI, privacy, GIFs and releases are in
[docs/development.md](development.md).

## How it works

The apps are plain Kotlin, in four layers. The TV app (`android/app`) and the
phone app (`android/phone`) each have their own UI; the other three layers are
one module, `android/shared`, that both use:

| Layer | Where | What |
| --- | --- | --- |
| UI | `android/app/.../ui`, `android/phone/.../ui` | Compose for TV on the TV, Material 3 on the phone: tabs, title page, sources, player, settings |
| Providers | `android/shared/.../providers` | One class per service (see [docs/provider-protocols.md](provider-protocols.md)) |
| Data | `android/shared/.../data` | Catalog (primary + enrichment), playback resolver, library (JSON file), settings, Keystore-encrypted tokens |
| Rules | `android/shared/.../core` | File choice, release ranking, next and continue episode, watched threshold, track labels and carry-over, subtitle ranking and file hash. No network. |

Some rules it holds to:

- **Never guess a file.** The file in a source is picked only when exactly
  one file matches; anything else is an error, never "the largest file".
- **The debrid link stays private.** It is held in memory only, passed to the
  in-app player, never logged, never in a navigation route or on disk. With
  *External player* on, the chosen app receives it (Settings says so).
- **Short-lived caches.** Prepared sources (5 min) and links (4 min) are kept
  in memory only and cleared whenever a debrid token changes.
- **Your own tokens only.** Nothing is backed up or sent anywhere except the
  service it belongs to. Keys entered from a phone go straight to the TV over
  your home network and are stored the same way.

A bad catalog row is skipped rather than failing the whole page, so one odd
title can't blank Home. Indexer rows and debrid file data are still strict.

What's planned next is on the
[roadmap](https://filora.yeshandev.com/roadmap/). Ideas and bug reports are
welcome in [Issues](https://github.com/PasinduYeshan/filora/issues).

## Contributing

Bug reports with the TV model and Android version help most. For code, open
an issue first for anything larger than a small fix, keep the change focused,
and run the tests above before sending a pull request.

## Credits and licence

- Inspired by [Kinema](https://github.com/ThilinaTLM/kinema) by ThilinaTLM.
- [Lucide](https://lucide.dev) icons (ISC).
- [Media3](https://developer.android.com/media/media3) and
  [Compose for TV](https://developer.android.com/training/tv/playback/compose).
- Catalog data from Cinemeta and [TMDB](https://www.themoviedb.org). This
  product uses the TMDB API but is not endorsed or certified by TMDB.
- Subtitle search by [OpenSubtitles.com](https://www.opensubtitles.com),
  with your own API key.

Apache License 2.0, the same as Kinema. See [LICENSE](../LICENSE) and
[NOTICE](../NOTICE).

## Disclaimer

Filora for Android TV does not host, store or distribute any media. It shows
public catalog data and plays links from services you connect with your own
accounts. You are responsible for what you watch and for following the laws
where you live and the terms of the services you use.
