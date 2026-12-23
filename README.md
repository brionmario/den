<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-on-dark.svg">
    <img src="docs/brand/logo-on-light.svg" width="220" alt="Den">
  </picture>
</p>

<h1 align="center">Den</h1>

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
  <img src="docs/screenshots/den-devices.jpg" width="100%" alt="Den drawn on a TV, an iPad, a browser window and an iPhone, with the line: Your films, in every room of the house"><br>
  <sub>The design on every screen. The iPhone, iPad, Android phone and browser versions are here today; the TV pictures are designs so far.</sub>
</p>

<p align="center">
  <img src="docs/screenshots/den-home.jpg" width="32%" alt="Home in the Dusk theme: a tall card for Tears of Steel with Play and Watchlist buttons, Continue watching below, and a glass tab bar">
  <img src="docs/screenshots/den-profiles.jpg" width="32%" alt="Who's watching? Two profiles, a bear in purple and a cat in orange, and a button to add another">
  <img src="docs/screenshots/den-themes.jpg" width="32%" alt="The Theme page in Settings: cards for Dusk, Seventies, Velvet, Midnight, Aurora, Ember, Pine and Citrus, each showing the logo and Play button in its colours">
</p>

## Contents

- [What it does](#what-it-does)
- [Set it up](#set-it-up)
- [Den for the Mac](#den-for-the-mac)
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
  history and theme, the same on their phone, tablet and browser. A profile has no password.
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

There is nothing to download yet: you build Den from this folder, and one script does it.

**1. Share your videos.** On the Mac or Linux computer that has them:

```sh
git clone https://github.com/brionmario/den.git
cd den
./setup.sh computer
```

It looks for what it needs, which is Python 3.9 or later, Node.js 20.9 or later and, on a Mac,
Apple's command line tools, and asks before it installs anything. On a Mac,
[Den](#den-for-the-mac) then opens in the menu bar: choose your videos folder, and
its menu shows a six-digit code. On Linux, or a Mac older than macOS 14, the server runs in
the window; keep it open while you watch.

On Windows, install [Python](https://www.python.org/downloads/) and
[Node.js](https://nodejs.org), then run these in the `den` folder. The last one starts the server:

```bat
cd web
npm ci
npm run build
cd ..
python server\den_server.py
```

**2. Watch.** Open the address it shows [in a browser](#in-a-browser) on any device at home, and
type the code. That is all you need. For an app instead, run one of these:

| Command | Puts Den on | You need |
| --- | --- | --- |
| `./setup.sh iphone` | The iPhone or iPad connected to your Mac | [Xcode](https://developer.apple.com/xcode/), and your Apple ID added in Xcode › Settings › Accounts |
| `./setup.sh android` | The Android phone connected to your computer | Java 17 and the Android SDK, which it can install on a Mac |
| `./setup.sh tv` | An Android TV on your network | The same |

An iPhone or iPad app is signed with your Apple ID and stops opening after 7 days with a free
one, or a year with a paid one. Run the command again before then; your library and pairing are
kept. With more than one device connected, use `scripts/ipad-install.sh --device` and its name.

**3. Pair the app.** In Den, tap your picture at the top right, open
**Settings › My folder**, tap your computer and type the code.

If your computer isn't listed, check that both are on the same network and that
*Local Network* is on for Den in the Settings app, or type the address shown
beside the code.

**Or all at once.** `make` sets up this computer, then asks about an iPhone or iPad, an Android
phone and an Android TV in turn. `make help` lists what else it can do.

**To update,** run `git pull`, then the same commands again.

## Den for the Mac

Den for the Mac sits in the menu bar and runs the folder server for you, with no window to
keep open. Click **den** at the top of the screen:

- See whether it is running, the pairing code, the address, and how many videos are shared.
- **Open Admin Page**, or **Open Den in Browser**.
- **Stop Server**, **Start Server** or **Restart Server**.
- **Open at Login** starts it with your Mac.

Quitting it stops the server. When something is in the way, such as a drive that isn't
connected, the menu says what, and what to do about it.

It needs macOS 14 or later, Python 3.9 or later, and Xcode or its command line tools to build
it. It runs the server in the folder you built it from, with the same settings, so keep that
folder, and run `./setup.sh computer` again if you move it. Stop a server you started in
a Terminal window first: only one can use the port. A Mac may ask whether Den can read
a folder or a drive the first time.

## The admin page

The server has an admin page for everything that is set once for all your
devices. Choose **Open Admin Page** in Den's menu on the Mac, or open the **Admin** address the
Terminal window shows, such as `http://192.168.1.20:8642/admin`, on any device at home.

1. Sign in with user name `admin` and password `admin`.
2. Choose a new password. The page does nothing else until you have: anyone on
   your network can open it, and everyone knows `admin`.

| Page | What you do there |
| --- | --- |
| **Overview** | See what is shared, the pairing code, and what needs you. |
| **Library** | Add or stop sharing folders, choose a movie store and what it should download, and choose the title of a video that wasn't matched. **Play from** switches every device between your folder, TorBox, Real-Debrid and AllDebrid; with an account in use, the folder and store fold away under it. |
| **Requests** | See the titles someone tried to play that aren't in your folder, and remove one, which also stops it when Den is getting it. See how [your script](#run-a-script-for-each-request) did, if you use one. |
| **Downloads** | Watch what is on its way to your folder: how far it is and, when your movie store says so, its size, speed, peers, time left and the program that downloads it. Stop one, or try one again. |
| **Logs** | Watch what the computer does for each request as it happens: where it looked, which store it asked, how far a download is and what went wrong. |
| **API keys** | Add TMDB or OpenSubtitles, once. |
| **Devices** | See what is paired, and remove a device. |
| **Accounts** | Set what each profile saves and shares, make one [private](#private-accounts), or remove it from every device. |
| **Server** | The name, port and password. |

Forgot the password? Stop the server and start it with `--reset-password`.

### Private accounts

An account is a profile, the same one on every device. **Guest** is always there, for anyone.
**Accounts** lists them all, with these switches, on at first:

| Switch | When it's off |
| --- | --- |
| **Save last watched** | Den doesn't keep the place in a video or show *Continue watching*. |
| **Share downloads** | What this account asks for shows up only for this account. |
| **Save searches** | Search doesn't show the last few searches. |

Turning one off hides what was already kept; it doesn't delete it.

A fourth switch, **Adult**, is off at first. With it on, a [private account](#private-accounts)
also gets titles from TMDB, adult ones included, while it is unlocked with its password:
Search lists them first, under *More from TMDB*, and each has its page. Home, Movies and Shows stay the same. It needs a [TMDB key](#add-tmdb), and does nothing for an account that isn't
private. When the account locks they are gone again, also from its watchlist. One that isn't on IMDb
can be looked at but not asked for: Den couldn't keep it from everyone else's list.

**Make private** gives an account a password. What it asks for then shows up for nobody
else, and the account itself shows its downloads, last watched and searches only after
the password: in Den, open **Edit profile**, turn on *More options* at the end and type
it. Each of the three can then be shown or hidden. They hide again when *More options* is
turned off, someone else is chosen, the tab or app is closed, or after 12 hours. *More options* is
the only sign that an account is private.

- Its card on **Accounts** lists the titles in your folder, its own first. Nobody else sees one it
  asked for until you turn on *Shared* beside it. Turn that off for any other title to keep it for
  this account only, such as one that came before Den kept track of who asked.
- If someone else asks for the same title, they see it too.
- It is in *Who's watching?* on every device, and looks like any other profile there. Unlocking
  it on one device doesn't unlock it on another. Only you can remove it, on **Accounts**.
- The watchlist isn't hidden, except for titles from TMDB.
- The admin page always shows every title, request and log.

The browser and the iPhone, iPad and Android phone apps share the profiles. The TV app has no
profiles, and never shows a title that is hidden from others. An account that isn't private has no password, so its
switches keep things tidy rather than secret.

### Add TMDB

Den works without any key, using Cinemeta. With your own free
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
work while the server runs. Keys saved in an older version of Den are
deleted from that device when it updates; add them on the admin page once.

## Name your files

| Kind | Name it like |
| --- | --- |
| Film | `Film (2019).mkv` |
| Episode | `Show S01E02.mkv`, or `Show/Season 1/02 - Name.mkv` |
| Subtitles | `Film (2019).en.srt`, beside the video |
| To settle a match | `Film {imdb-tt0111161}.mkv`, or choose the title on the admin page |

## In a browser

The folder server has Den in it too, for a device the apps don't run on.
It needs Safari 15 or a newer browser.

An iPad on iPadOS 15 or 16, such as an iPad Air 2, can also have the app itself:
`scripts/ipad-install.sh --classic` makes `ios/build/Den-iPadOS15.ipa`, which
you install with Sideloadly or AltStore and your Apple ID. It plays MP4 and MOV,
not MKV. With a free Apple ID it has to be installed again every 7 days.

1. Start the server, and open the `http://` address it shows on the other device.
2. Type the six-digit code.
3. On an iPad or iPhone, tap **Share**, then **Add to Home Screen**. It opens
   full screen from its own icon, and may ask for the code once more.

It plays what the browser can: MP4 with H.264 video is safe, and Safari doesn't
play MKV.

Den asks *Who's watching?* first, and nothing opens until you choose. Each profile
has its own watchlist, places, searches, requests and theme. Your computer keeps them, so they are
the same in every browser and in the iPhone, iPad and Android phone apps: stop on one and go on with
another. **Guest** is there from the start, and can't be removed. A new profile picks a
name, an animal and one of five accent colours. Removing one removes it everywhere. It asks
again in a new tab, and your picture at the top right changes profile.

## Themes

Tap your picture at the top right, then **Theme** (**Edit profile** in a browser),
and choose one. The whole
app changes at once, and each profile keeps its own. A new profile starts in Ink, or picks
Violet, Aurora, Velvet or Ember as its accent colour; the rest are here once it is made.
The animals keep their own colours in every theme.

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
[`AppTheme.swift`](ios/DenKit/Sources/DenServices/AppTheme.swift): six
colours, and the rest are mixed from them. `swift test` checks that its text is
easy to read.

## Server options

These are for a server started in a Terminal window. All but `DEN_LOOK_IN`,
`--reset` and `--reset-password` are remembered, also by Den for the Mac.

| Option | Or set | What |
| --- | --- | --- |
| `--folder PATH` | `DEN_MEDIA_DIR` | The folder to share. Repeat the option for several. |
| `--choose` | | Choose the folder again. Also on the admin page. |
| `--name NAME` | `DEN_NAME` | The name shown in Den. |
| `--port PORT` | `DEN_PORT` | The port; 8642 by default. |
| `--on-request SCRIPT` | `DEN_ON_REQUEST` | [Run this for each request](#run-a-script-for-each-request) instead of looking on this computer. `off` for nothing, `find` to look again. |
| | `DEN_LOOK_IN` | [Where to look for a title that is asked for](#what-happens-to-a-request). Set it each time. |
| `--reset` | | Forget every paired device. |
| `--reset-password` | | Set the admin password back to `admin`. |
| `--allow-sleep` | | Let a Mac sleep while sharing. |

The server answers devices on your home network only. The connection isn't
encrypted, so your admin password, and a key while you add it, could be read by
someone else on the network. Use it on a network you trust.

## Online sources

Den can also play online titles, through your own TorBox, Real-Debrid or
AllDebrid account. It is optional. On the [admin page](#the-admin-page), under
**Library › Play from**, add the account's key and choose it. Every device follows the
next time it checks your computer.

You can save a key for each account and switch between them. Choose **My
folder** to play only your own videos; the keys stay saved. Videos in your
folder play from your computer whichever you choose.
Den in a browser always plays from your folder.

### Requests

While Den plays from **My folder**, Home, Movies and Shows still list titles to
browse, with your own videos first, and Search marks what you don't have *Not in
your folder*. Pressing Play on one of those adds it to the **Requests** page of
the admin page and says so. Den then looks for the title
[on your computer](#what-happens-to-a-request) and copies it into your folder. If
it isn't there, add the file yourself. The request then clears, and
the device that asked says *Ready to watch* the next time it checks your
computer. When several devices ask for the same title it is on the list once,
with everyone who asked, and each of them is told.

In a browser and in the phone and tablet apps, the bell at the top right lists what your profile asked for, on any device: how
far each title is, any that need a choice, and those that became ready. The number on it
counts what is new. *Asked for* in **My Den** has the same titles, and a title's page says
whether it is in your folder. The TV app has no bell: its *Asked for* row is on Home.

Den in a browser can also show a notification when a title is ready and you are
in another tab: press **Notify me** in the popup or under the bell. Browsers allow that only on
the computer itself (`http://localhost:8642`) or over HTTPS. On other devices the
popup waits in the page. The apps say it in a popup while they are open, and never over a video.
While that popup is open it shows the three steps: *Find it*, *Get it*
and *Ready*.

### What happens to a request

1. **Den looks on your computer**: in Downloads, Movies (or Videos) and connected
   drives. A match is copied into your folder, with the subtitles beside it. The
   original stays where it is.
2. **If it isn't there, Den gets it from your movie store**, when you have chosen one under
   **Library › Movie store** on the admin page. Without one the request waits.
3. **Den looks again** after 10 minutes, then less and less often, up to every 6
   hours. **Look again** does it at once.

Removing a request on the admin page stops it, also halfway through a download.

A film's name needs its year, such as `Dune (2021).mkv` or `Dune.2021.1080p.mkv`,
or its IMDb ID. Without either, Den says it found the file but doesn't guess. For
a show it copies every episode it finds.

Discs you copied yourself often come out as `title_t03.mkv`, which doesn't say which episode it
is. Den says it found them, but not which is which. Rename each like `Show S01E02.mkv`, or
`Show/Season 1/02.mkv`, and press **Look again**. Check the order: a disc doesn't always keep it.

To look somewhere else, set `DEN_LOOK_IN` to the folders when you start the
server, with `:` between them (`;` on Windows). A Mac may ask whether Terminal can
read Downloads or a drive. To turn all of this off, start the server once with
`--on-request off`; `--on-request find` turns it on again.

Any paired device can ask for a title, so it can have a matching video copied into
the folder you share. Turn this off if those places hold videos you wouldn't share.

**Movie stores** are called providers, and each has its own folder. Yours go in `custom`:

```
server/store/providers/
  default/                 comes with Den and finds nothing: a start for your own
  custom/                  yours, one folder each
    my_store/
      provider.py
      requirements.txt     the packages it needs, if any
      image.png            its picture, if you want one
```

1. Copy the `default` folder into `custom` under a new name, such as `my_store`. Git
   ignores everything in there, so your endpoint and its key can be in it.
2. Fill in `process(ask)` and `download(ask, found)` in its `provider.py`. The comment at the top has the steps, and
   how to try it; you can point a coding agent at it. `process` finds the title and gives back a dict for
   the one that matches, a list of them when it can't decide, or `None` when there is none. `download` gets it, and gives
   back the path of the file or folder:

   ```python
   def process(ask):
       # ask: query, category ("movie" or "series"), page (1), year, id, work,
       # format, size_from, size_to, size_max (in bytes), choice
       print("Asking the store.")  # Shown under Logs.
       with urllib.request.urlopen("https://store.example/search?" + urllib.parse.urlencode({"q": ask["query"]}), timeout=30) as answer:
           films = json.load(answer)  # [{"id": "8841", "name": "Metropolis, 1080p, MKV", "size": 4200000000}, ...]
       if ask["choice"]:  # Someone picked this one from the list.
           films = [f for f in films if f["id"] == ask["choice"]] or films
       return films[0] if len(films) == 1 else films or None

   def download(ask, found):
       film = pathlib.Path(ask["work"], "film.mkv")
       with urllib.request.urlopen("https://store.example/film/" + found["id"], timeout=30) as answer, open(film, "wb") as f:
           shutil.copyfileobj(answer, f)
       return film
   ```

3. If it needs Python packages, list them in its `requirements.txt` and install them. They
   go in the provider's own folder, and Den never installs any by itself:

   ```bash
   python3 server/den_provider.py --install my_store
   ```

4. To give it a picture, add an `image.png` (or `.jpg`, `.webp`). Wide ones fit best.
5. Choose it under **Library › Movie store**. It is asked at once for what is missing.

Den names what it gets after the title and saves it in your folder, with its subtitles.
From a folder it takes the film, or every episode named like `S01E02`. `ask["work"]` is
an empty folder on the same disk, deleted afterwards; a file from anywhere else is
copied and left where it is.

**Downloads**, below the stores in Library, sets how many requests run at once and the file format and size to
prefer, and a maximum size, for each movie or episode. The provider gets these in `ask`,
and has to follow them itself when it picks a file: one written before they were added
ignores them. Den only holds it to the maximum, and never saves a file over it.

When a provider can't decide, it returns a list. Den leaves out those over the maximum
and asks whoever wanted the title to choose, in the popup or with a notification.
Under each name is what helps to pick: the quality, source and format its name gives, and `seeders`,
`leechers`, `episodes` and `added` (a date, such as `"2024-05-01"`) when the provider puts them in the dict.
**Requests** on the admin page says *Waiting for a choice* and has **Choose** too. The provider then
runs again with the answer in `ask["choice"]`, which is kept if the download fails.

When the store has nothing that matches exactly, the list can have what comes closest. What is
picked is then a title of its own: a movie or a show, going by its files, saved under its own name
and not that of the title asked for. A show keeps every numbered episode. Whoever asked is told
that one is ready, and the request clears. If what was picked can't be used, such as a show without
episode numbers, Den asks the store again instead of downloading it twice. A choice can say what it is with
`title`, `year`, `category` and `exact`, and how many `episodes` it has, since the maximum size is for each;
otherwise Den goes by its name, so have that start with the title and year.

What a provider prints is shown under **Logs** as it happens, so have it print each step,
and why when it finds nothing. A percentage, such as `42%`, moves the progress bar. Never
print a key: Den takes out the ones it recognises, but not all. Logs keeps
the newest 300 lines of each run and clears older ones.

A provider is never told who asked. If it fails, **Requests** says on which line, and Den
asks it again the next time it looks.

A provider runs as you, and any paired device can set it off, so use only ones you
trust. They can be added only on the computer: the admin page just chooses one.

### Run a script for each request

A script of your own can take the place of Den's search. What it does is up to
you: send yourself a message, or fetch the film from another computer.

1. Write the script. Den sets these for it:

   | Variable | What |
   | --- | --- |
   | `DEN_TITLE` | The title, such as `Night Train` |
   | `DEN_YEAR` | The year, or empty |
   | `DEN_KIND` | `movie` or `series` |
   | `DEN_ID` | The catalog's ID, such as `tt0111161` |
   | `DEN_FOLDER` | The first folder you share |

   This one keeps a list:

   ```sh
   #!/bin/sh
   echo "$DEN_TITLE ($DEN_YEAR)" >> "$HOME/den-requests.txt"
   ```

2. Let it run: `chmod +x ~/on-request.sh`.
3. Start the server with it once. It is remembered after that:

   ```sh
   python3 server/den_server.py --on-request ~/on-request.sh
   ```

Requests run two at a time, oldest first, starting with any already on the list. Change
how many under **Library**, **Downloads**, from 1 to 10. Your script then runs more than
once at the same time, so choose 1 if it can't.
If the script ends with an error it is tried again after 1 minute and then after
10. After that **Requests** shows *Failed* with the last line the script printed,
and a **Try again** button. A run is stopped after 6 hours. If you stop the
server during a run, that request runs again next time. Removing a request
doesn't stop a run that has started.

**Show how far it is.** Print a percentage now and then, such as `42%`. Den shows
the latest one in the popup on the device that asked, with about how long is left, and on
**Requests**. The popup goes from *Find it* to *Get it* at the first percentage, even 0%, and
to *Ready* at 100%. Tools like `rsync --progress` print one already.

**Not there yet?** End with exit code 75. Den asks your movie store if you chose one,
and runs the script again later instead of showing *Failed*.

*Script finished* means only that the script ended well. The request clears when
the video is in your folder. If the script copies a large file, copy it under a
name that isn't a video's, such as `Film (2019).part`, and rename it at the end,
so nobody plays half of it.

The script runs as you, and any paired device can set it off. Keep the quotes
around `"$DEN_TITLE"`: the text comes from the device. The script can be chosen
only on the computer, never on the admin page.

## Android apps

Both play from your folder: open **Settings › My folder**, pick your computer and
type the code.

**Phone.** Den for Android follows Material 3, with the same profiles, My Den
and themes as the iPhone app, shared through your computer. There is no download of it so far: `./setup.sh android` builds it and installs it
on a connected phone that has USB debugging on.

**TV.** `./setup.sh tv` does the same for an Android TV, over your network.

## Work on it

| Where | What |
| --- | --- |
| [`ios/`](ios) | The iPhone and iPad app: Swift and SwiftUI |
| [`ios/DenKit`](ios/DenKit) | Its rules and services, apart from the screens |
| [`docs/brand`](docs/brand) | The logo, app icon and favicon |
| [`mac/`](mac) | Den for the Mac, the folder server's menu in the Mac's menu bar |
| [`server/`](server) | The folder server, standard library only, and Den in a browser (`web/`) |
| [`android/`](android), [`site/`](site) | The Android phone and TV apps, and the website |

```sh
make xcode     # the iPhone and iPad app, in Xcode (needs: brew install xcodegen)
make server    # the folder server, in this window
make web       # build Den in a browser, which the server then serves
make web-dev   # the same with live changes
make test      # every test, or one part: test-server, test-web, test-mac, test-ios, test-android
```

Conventions are in [docs/development.md](docs/development.md).

## Credits and licence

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

Apache License 2.0. See [LICENSE](LICENSE) and
[NOTICE](NOTICE).

## Disclaimer

Den does not host, store or distribute any media. It plays your own files
and links from services you connect with your own accounts. You are responsible
for what you watch and for following the laws where you live and the terms of
the services you use.
