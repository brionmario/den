# The Den

*Your films, your shows, your living room.*

[![Licence](https://img.shields.io/badge/licence-Apache%202.0-blue)](LICENSE)
![iOS and iPadOS 18+](https://img.shields.io/badge/iOS%20%C2%B7%20iPadOS-18%2B-000000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)

**A home theatre for iPhone and iPad that plays the videos in a folder on your
own computer.** Share a folder, type a six-digit code, and your films and shows
appear with their artwork, ready to play over your home network. No account, no
ads, no tracking.

<p>
  <img src="docs/screenshots/the-den-home.jpg" width="300" alt="The Den's Home: Night of the Living Dead fills the top with its logo, a white Play button and round buttons for Watchlist and About, above Continue watching with Pioneer One partly watched">
  <img src="docs/screenshots/the-den-title.jpg" width="300" alt="The page for Tears of Steel: its picture and logo, 2012, 12 min, IMDb 5.6, its story, and buttons for Play, Watchlist, Mark watched and About">
</p>

> The Den is based on **[Filora](https://github.com/PasinduYeshan/filora)** by
> Pasindu Yeshan, which is inspired by
> **[Kinema](https://github.com/ThilinaTLM/kinema)** by ThilinaTLM.

## Contents

- [What it does](#what-it-does)
- [Set it up](#set-it-up)
- [Add TMDB](#add-tmdb)
- [Name your files](#name-your-files)
- [Server options](#server-options)
- [Online sources](#online-sources)
- [Android apps](#android-apps)
- [Work on it](#work-on-it)
- [Credits and licence](#credits-and-licence)
- [Disclaimer](#disclaimer)

## What it does

- **Your folder as a theatre.** Home opens on a full-width banner, with
  *Continue watching* and what you added last under it.
- **Posters and details, never a guess.** Each file is matched to its title by
  name and year. One that can't be matched for certain keeps its own name.
- **Picks up where you were.** Progress, watched episodes, a Watchlist, and the
  next episode when the credits start.
- **Subtitles from your folder.** A subtitle file beside a video is offered in
  the player, and comes on by itself in your language.
- **A full player.** Speed, audio and subtitle tracks, Picture in Picture,
  AirPlay and lock-screen controls.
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
one. Run it again before then; your library and keys are kept. With more than
one device connected, name one with `--device`.

**2. Share a folder.** Open [`server/`](server) and double-click
**Start The Den Server**. On Windows or Linux, run `python3 filora_server.py`
there. Choose your videos folder, and a six-digit code appears. Keep the window
open while you watch.

**3. Pair.** In The Den, open **Settings › My folder**, tap your computer and
type the code.

If your computer isn't listed, check that both are on the same network and that
*Local Network* is on for The Den in the Settings app, or type the address shown
beside the code.

## Add TMDB

The Den works without any key, using Cinemeta. With your own free
[TMDB](https://www.themoviedb.org) key it knows more titles, and adds Trending,
Top rated, cast, *More like this* and more filters.

1. Copy the **API Key** or the **API Read Access Token** from
   [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api).
   Either works.
2. In The Den, open **Settings › TMDB**, paste it and press *Save and check*.

TMDB then runs Home, Movies, Shows and Search, and matches the videos in your
folder; Cinemeta fills in what it lacks. The key stays in the device's Keychain
and is sent only to TMDB.

## Name your files

| Kind | Name it like |
| --- | --- |
| Film | `Film (2019).mkv` |
| Episode | `Show S01E02.mkv`, or `Show/Season 1/02 - Name.mkv` |
| Subtitles | `Film (2019).en.srt`, beside the video |
| To settle a match | `Film {imdb-tt0111161}.mkv` |

## Server options

| Option | Or set | What |
| --- | --- | --- |
| `--folder PATH` | `FILORA_MEDIA_DIR` | The folder to share. Repeat the option for several. |
| `--choose` | | Choose the folder again. |
| `--name NAME` | `FILORA_NAME` | The name shown in The Den. |
| `--port PORT` | `FILORA_PORT` | The port; 8642 by default. |
| `--reset` | | Forget every paired device. |
| `--allow-sleep` | | Let a Mac sleep while sharing. |

The server answers devices on your home network only. The connection isn't
encrypted, so use it on a network you trust.

## Online sources

The Den keeps Filora's online playback, through your own Real-Debrid, AllDebrid
or TorBox account. It is optional: without one, The Den plays your folder.
**Settings › My folder › Show only my folder** hides online titles.

## Android apps

The Android TV and Android phone apps in [`android/`](android) are Filora's,
under their own name. They don't play from a folder. See
[docs/filora.md](docs/filora.md), and get releases from
[Filora](https://github.com/PasinduYeshan/filora/releases/latest).

## Work on it

| Where | What |
| --- | --- |
| [`ios/`](ios) | The iPhone and iPad app: Swift and SwiftUI |
| [`ios/KinemaKit`](ios/KinemaKit) | Its rules and services, apart from the screens |
| [`server/`](server) | The folder server: one Python file, standard library only |
| [`android/`](android), [`site/`](site) | Filora's Android apps and website |

```sh
brew install xcodegen
cd ios && xcodegen generate && open Kinema.xcodeproj   # the app

(cd ios/KinemaKit && swift test)     # rules and services
(cd server && python3 -m unittest)   # the folder server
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
- Pictured: *Night of the Living Dead* (1968), *Pioneer One* (2010), and
  *Tears of Steel* and *Sintel* (© Blender Foundation, CC BY 3.0).

Apache License 2.0, the same as Filora and Kinema. See [LICENSE](LICENSE) and
[NOTICE](NOTICE).

## Disclaimer

The Den does not host, store or distribute any media. It plays your own files
and links from services you connect with your own accounts. You are responsible
for what you watch and for following the laws where you live and the terms of
the services you use.
