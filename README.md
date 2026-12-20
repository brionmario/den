<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-on-dark.svg">
    <img src="docs/brand/logo-on-light.svg" width="220" alt="The Den">
  </picture>
</p>

<h1 align="center">The Den</h1>

<p align="center">
  <b>A home theatre for iPhone and iPad that plays the videos in a folder on your own computer.</b><br>
  Share a folder, type a six-digit code, and your films and shows appear with their artwork.<br>
  No account, no ads, no tracking.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-Apache%202.0-C2578F" alt="Licence: Apache 2.0"></a>
  <img src="https://img.shields.io/badge/iOS%20%C2%B7%20iPadOS-18%2B-4A2C7A?logo=apple&logoColor=white" alt="iOS and iPadOS 18 or later">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-4A2C7A?logo=swift&logoColor=white" alt="Swift and SwiftUI">
</p>

<p align="center">
  <img src="docs/screenshots/the-den-devices.jpg" width="100%" alt="The Den drawn on a TV, an iPad, a browser window and an iPhone, with the line: Your films, in every room of the house"><br>
  <sub>The design on every screen. The iPhone, iPad, Android phone and browser versions are here today; the TV pictures are designs so far.</sub>
</p>

<p align="center">
  <img src="docs/screenshots/the-den-home.jpg" width="32%" alt="Home in the Dusk theme: a tall card for Tears of Steel with Play and Watchlist buttons, Continue watching below, and a glass tab bar">
  <img src="docs/screenshots/the-den-profiles.jpg" width="32%" alt="Who's watching? Two profiles, a bear in purple and a cat in orange, and a button to add another">
  <img src="docs/screenshots/the-den-themes.jpg" width="32%" alt="The Theme page in Settings: cards for Dusk, Seventies, Velvet, Midnight, Aurora, Ember, Pine and Citrus, each showing the logo and Play button in its colours">
</p>

> The Den is based on **[Filora](https://github.com/PasinduYeshan/filora)** by
> Pasindu Yeshan, which is inspired by
> **[Kinema](https://github.com/ThilinaTLM/kinema)** by ThilinaTLM.

## Contents

- [What it does](#what-it-does)
- [Set it up](#set-it-up)
- [The admin page](#the-admin-page)
- [Name your files](#name-your-files)
- [In a browser](#in-a-browser)
- [Themes](#themes)
- [Server options](#server-options)
- [Online sources](#online-sources)
- [Android apps](#android-apps)
- [Work on it](#work-on-it)
- [Credits and licence](#credits-and-licence)
- [Disclaimer](#disclaimer)

## What it does

- **Your folder as a theatre.** Home opens on a tall picture card that colours
  the page around it, with *Continue watching* and what you added last below.
- **A profile each.** *Who's watching?* gives everyone their own watchlist,
  history and theme. A profile has no password.
- **Made for iOS.** Liquid Glass on iOS and iPadOS 26, and the system's blur
  before that.
- **Posters and details, never a guess.** Each file is matched to its title by
  name and year. One that can't be matched for certain keeps its own name.
- **Picks up where you were.** Progress, watched episodes, a Watchlist, and the
  next episode when the credits start.
- **Subtitles from your folder.** A subtitle file beside a video is offered in
  the player, and comes on by itself in your language.
- **A full player.** Speed, audio and subtitle tracks, Picture in Picture,
  AirPlay and lock-screen controls.
- **Eleven themes.** Change the whole app's colours in a tap.
- **Private.** Only devices you pair can see the folder, and nothing in it is
  ever changed.

## Set it up

You need a Mac with [Xcode](https://developer.apple.com/xcode/) to install the
app, and Python 3.9 or later on the computer that has your videos.

**1. Install the app.** Connect your iPhone or iPad, turn on Developer Mode on
it, add your Apple ID in Xcode › Settings › Accounts, then run:

```sh
brew install xcodegen
scripts/ipad-install.sh --bundle-id com.yourname.theden
```

The script builds the app, signs it with your Apple ID, installs it, and says
when the signature runs out: 7 days with a free Apple ID, a year with a paid
one. Run it again before then; your library and pairing are kept. With more than
one device connected, name one with `--device`.

**2. Share a folder.** Open [`server/`](server) and double-click
**Start The Den Server**. On Windows or Linux, run `python3 filora_server.py`
there. Choose your videos folder, and a six-digit code appears. Keep the window
open while you watch.

**3. Pair.** In The Den, tap your picture at the top right, open
**Settings › My folder**, tap your computer and type the code.

If your computer isn't listed, check that both are on the same network and that
*Local Network* is on for The Den in the Settings app, or type the address shown
beside the code.

## The admin page

The server has an admin page for everything that is set once for all your
devices. Open the **Admin** address it shows, such as
`http://192.168.1.20:8642/admin`, on any device at home.

1. Sign in with user name `admin` and password `admin`.
2. Choose a new password. The page does nothing else until you have: anyone on
   your network can open it, and everyone knows `admin`.

| Page | What you do there |
| --- | --- |
| **Overview** | See what is shared, the pairing code, and what needs you. |
| **Library** | Add or stop sharing folders, and choose the title of a video that wasn't matched. |
| **API keys** | Add TMDB, a debrid account or OpenSubtitles, once. |
| **Devices** | See what is paired, and remove a device. |
| **Server** | The name, port and password, and *Show only my folder*. |

Forgot the password? Stop the server and start it with `--reset-password`.

### Add TMDB

The Den works without any key, using Cinemeta. With your own free
[TMDB](https://www.themoviedb.org) key it knows more titles, and adds Trending,
Top rated, cast, *More like this* and more filters.

1. Copy the **API Key** or the **API Read Access Token** from
   [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api).
   Either works.
2. On the admin page, open **API keys**, paste it and press *Check and save*.

The apps pick it up by themselves. TMDB then runs Home, Movies, Shows and
Search, and matches the videos in your folder; Cinemeta fills in what it lacks.

**Where keys are kept.** In the server's settings file on your computer, which
only your user account can read. The apps never get a key: they ask your
computer, and it asks the service. So TMDB, subtitle search and a debrid account
work while the server runs. Keys saved in an older version of The Den are
deleted from that device when it updates; add them on the admin page once.

## Name your files

| Kind | Name it like |
| --- | --- |
| Film | `Film (2019).mkv` |
| Episode | `Show S01E02.mkv`, or `Show/Season 1/02 - Name.mkv` |
| Subtitles | `Film (2019).en.srt`, beside the video |
| To settle a match | `Film {imdb-tt0111161}.mkv`, or choose the title on the admin page |

## In a browser

The folder server has The Den in it too, for a device the apps don't run on.
It needs Safari 15 or a newer browser.

An iPad on iPadOS 15 or 16, such as an iPad Air 2, can also have the app itself:
`scripts/ipad-install.sh --classic` makes `ios/build/TheDen-iPadOS15.ipa`, which
you install with Sideloadly or AltStore and your Apple ID. It plays MP4 and MOV,
not MKV. With a free Apple ID it has to be installed again every 7 days.

1. Start the server, and open the `http://` address it shows on the other device.
2. Type the six-digit code.
3. On an iPad or iPhone, tap **Share**, then **Add to Home Screen**. It opens
   full screen from its own icon, and may ask for the code once more.

It plays what the browser can: MP4 with H.264 video is safe, and Safari doesn't
play MKV. Your place in each video is kept in that browser.

## Themes

Tap your picture at the top right, then **Theme**, and choose one. The whole
app changes at once, and each profile keeps its own.

| Theme | Colours |
| --- | --- |
| **Ink**, the one it starts with | Black and white |
| **Dusk** | Purple sky, last light |
| **Seventies** | Burnt orange and brown |
| **Velvet** | Cinema seats and curtains |
| **Midnight** | Navy with a warm window |
| **Aurora** | Teal and pale green |
| **Ember** | Coals in the dark |
| **Pine** | Forest green and lamplight |
| **Citrus** | Bright, hard to miss |
| **Violet** | Lavender on near black |
| **Popcorn** | Deep red and cream |

To add your own, add a case to
[`AppTheme.swift`](ios/KinemaKit/Sources/KinemaServices/AppTheme.swift): six
colours, and the rest are mixed from them. `swift test` checks that its text is
easy to read.

## Server options

| Option | Or set | What |
| --- | --- | --- |
| `--folder PATH` | `FILORA_MEDIA_DIR` | The folder to share. Repeat the option for several. |
| `--choose` | | Choose the folder again. Also on the admin page. |
| `--name NAME` | `FILORA_NAME` | The name shown in The Den. |
| `--port PORT` | `FILORA_PORT` | The port; 8642 by default. |
| `--reset` | | Forget every paired device. |
| `--reset-password` | | Set the admin password back to `admin`. |
| `--allow-sleep` | | Let a Mac sleep while sharing. |

The server answers devices on your home network only. The connection isn't
encrypted, so your admin password, and a key while you add it, could be read by
someone else on the network. Use it on a network you trust.

## Online sources

The Den keeps Filora's online playback, through your own Real-Debrid, AllDebrid
or TorBox account, added on the [admin page](#the-admin-page). It is optional:
without one, The Den plays your folder. **Server › Show only my folder** there
hides online titles on every device.

## Android apps

Both play from your folder: open **Settings › My folder**, pick your computer and
type the code.

**Phone.** The Den for Android follows Material 3, with the same profiles, My Den
and themes as the iPhone app. There is no download of it so far: build it, with Java 17 and the Android SDK, and install it
on a phone that has USB debugging on.

```sh
cd android && ./gradlew :phone:installDebug
```

**TV.** The Android TV app still has Filora's name and look. To play from a
folder, build it from here with `./gradlew :app:installDebug`.
[Filora's own releases](https://github.com/PasinduYeshan/filora/releases/latest)
don't have that; [docs/filora.md](docs/filora.md) covers the rest of the app.

## Work on it

| Where | What |
| --- | --- |
| [`ios/`](ios) | The iPhone and iPad app: Swift and SwiftUI |
| [`ios/KinemaKit`](ios/KinemaKit) | Its rules and services, apart from the screens |
| [`docs/brand`](docs/brand) | The logo, app icon and favicon |
| [`server/`](server) | The folder server, standard library only, and The Den in a browser (`web/`) |
| [`android/`](android), [`site/`](site) | The Android phone app, and Filora's TV app and website |

```sh
brew install xcodegen
cd ios && xcodegen generate && open Kinema.xcodeproj   # the app

(cd ios/KinemaKit && swift test)     # rules and services
(cd server && python3 -m unittest)   # the folder server
node --test server/web/names.test.js # file names, in the browser version
```

Conventions are in [docs/development.md](docs/development.md). Some names in
the code, such as `Kinema`, and the `FILORA_` settings come from the projects
The Den is based on.

## Credits and licence

- Based on [Filora](https://github.com/PasinduYeshan/filora) by Pasindu Yeshan.
- Inspired by [Kinema](https://github.com/ThilinaTLM/kinema) by ThilinaTLM.
- Player by [AetherEngine](https://github.com/superuser404notfound/AetherEngine).
- Catalog data from Cinemeta and [TMDB](https://www.themoviedb.org). This
  product uses the TMDB API but is not endorsed or certified by TMDB.
- Subtitle search by [OpenSubtitles.com](https://www.opensubtitles.com), with
  your own API key. Skip times from [IntroDB](https://introdb.app).
- The logo's letters are from [Outfit](https://github.com/Outfitio/Outfit-Fonts),
  under the SIL Open Font License.
- Pictured: *Night of the Living Dead* (1968), *Pioneer One* (2010), and
  *Tears of Steel* and *Sintel* (© Blender Foundation, CC BY 3.0). In the
  drawing of every screen, also *Big Buck Bunny* and *Cosmos Laundromat*
  (Blender Foundation, CC BY), a tornado painting by David Revoy (CC BY 3.0),
  and public domain posters.

Apache License 2.0, the same as Filora and Kinema. See [LICENSE](LICENSE) and
[NOTICE](NOTICE).

## Disclaimer

The Den does not host, store or distribute any media. It plays your own files
and links from services you connect with your own accounts. You are responsible
for what you watch and for following the laws where you live and the terms of
the services you use.
