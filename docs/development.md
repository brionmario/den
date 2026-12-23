# Development notes

Short rules for working on this app, for people and coding agents. [Get
started](content/docs/getting-started.mdx) has the setup;
[provider-protocols.md](provider-protocols.md) has what each service sends and
accepts.

## Where things are

| Path | What |
| --- | --- |
| `android/shared` | What the TV and phone apps share: everything below except screens. Unit tested. |
| `android/app/.../ui` | The TV app: Compose for TV screens. `Theme.kt` holds `Palette` and `Spacing`. |
| `android/phone/.../ui` | The phone app: Material 3 touch screens, with its own `Palette` and `Spacing` in `Theme.kt`. `Palette` follows the profile's accent colour. |
| `android/shared/.../data/Profiles.kt`, `Kept.kt`, `AppTheme.kt` | Who is watching, what each keeps on every device, and the theme with its accents. The phone app uses them, with the same names, animals and colours as iOS and the web version; `PhoneApp.use` swaps the `KeptStore`. The TV app has neither yet. |
| `android/shared/.../providers` | One class per service (catalogs, stream addons, debrid, IntroDB). |
| `android/shared/.../data` | Catalog, playback resolver, library, settings, the pass to the computer, `Http`. |
| `android/shared/.../model` | Plain rules in Kotlin, such as `SkipRule`. Unit tested. |
| `android/shared/.../core` | Rules adapted from Den: file choice, ranking, episode order, track labels. No network. |
| `ios/DenKit/.../AppTheme.swift` | `AppTheme`, what the app looks like, and `Accent`, the five colours on top of it. There is one theme, `default`, and nobody chooses it: people see only *Accent colour*, in **New profile** and **Edit profile**. A profile's accent is saved and sent as `theme`, its name from before, for older versions of the apps; a second theme needs a key of its own. Screens read the colours through `Palette` in `ios/Den/UI/Theme.swift`, never as fixed colours. |
| `ios/DenKit/.../Profiles.swift`, `Kept.swift` | Who is watching, and what each keeps on every device. Each profile has its own `KeptStore` (`Library`, `RecentSearches`, `RequestList`, `Account`) and accent; `AppModel.use` swaps them. The folder and the other settings are shared by all. `ios/Den/UI/Animals.swift` draws the animals. |
| `ios/Den/UI/Glass.swift` | `glass(_:)`: Liquid Glass on iOS 26, material before it. Use it for controls that float over pictures, not for rows of content. |
| `server/` | The folder server: shares folders of videos with the apps. Standard library only. `den_server.py` has the library, pairing and files; `den_admin.py` the admin account, devices, profiles, service keys and `/admin/api`; `den_kept.py` what each profile keeps, a file each in `profiles/` beside the settings; `den_provider.py` runs a provider from `store/providers/`, which gets titles from elsewhere; `den_log.py` keeps the last 500 things that happened, in memory, for the Logs page, and takes keys and web addresses out of what scripts print; `den_worker.py` runs a script for each request: `den_find.py`, which looks for the title on this computer, or the owner's own. |
| `web/` | Den in a browser, and its admin pages under `app/admin/`: Next.js, exported as plain files to `web/out/`, which the folder server serves at `/`. The server has no other pages, so setting up the computer needs Node.js. The web version has to run on iPadOS 15's Safari. `npm run dev` there sends its calls to a folder server on this computer (`DEN_SERVER` for another). |
| `server/den_convert.py`, `web/lib/plays.ts` | Video for a browser that can't play the file: ffmpeg makes 6-second pieces of H.264 as they are asked for (`/file/<id>/play/`: `about`, `index.m3u8` and the pieces), and `Player.tsx` plays them with hls.js. `converts()` decides which files need it. The apps play the file itself and never use this. |
| `web/lib/profiles.tsx`, `kept.ts`, `themes.ts` | Who is watching in a browser, and what each keeps on every device. `Shell.tsx` shows `Who` until someone is chosen, for as long as the tab is open, and `DenProvider` starts afresh for each profile. The Guest's `localStorage` keys are the plain names; each other one's start with `profile:<id>:` (`keyFor`). The animals, their colours, the theme (`THEMES`) and its five accents (`ACCENTS`) are those of the apps: change them together. An avatar never takes the accent's colours. |
| `web/lib/names.ts` | The movie or episode a file's name means, by the rules of `FolderName.swift`, `FolderName.kt` and `den_find.py`; change the four together. |
| `android/shared/.../data/Folder*.kt` | The folder on Android: finding the server, pairing, the library and what plays. Both apps use it. |
| `mac/` | Den for the Mac, the menu bar app: a Swift package. `ServerKit` runs `server/den_server.py --report` and reads what it says, and is tested; `DenServer` is the menu. |
| `docs/` | The website: a landing page (`app/(home)/page.tsx`) and the docs at `/docs`, one `.mdx` file each in `content/docs/`, listed in its `meta.json`. Next.js and Fumadocs, exported as plain files; `pages.yml` puts them on GitHub Pages, under `/den`. The home page is in `components/home/`: `stage.tsx` has the devices that take turns as you scroll, `scenes.ts` where they stand and how far their apps scroll, `screens.tsx` the apps drawn on them, and `titles.ts` the films and shows. Use only covers drawn for Den, or posters in the public domain. The commands in `setup.tsx` are those of `getting-started.mdx`: change them together. This file, `brand/`, `design/`, `media/` and `screenshots/` are in the folder too, but not on the site. |
| `setup.sh` | What newcomers run. It checks for the tools each part needs, offers to install them, builds `web/out/` when it is missing or old, and calls the scripts below. |
| `Makefile` | Short names for `setup.sh` and the build and test commands. Plain `make` runs `./setup.sh everything`; what setting up needs goes in `setup.sh`, not here. |
| `scripts/` | `tv-install.sh`, `ipad-install.sh`, `mac-install.sh`, `mac-icon.swift`, `release.sh`, `make-gif.swift`. |

`core/` holds the plain rules (file choice, episodes, tracks, subtitles), changed
here directly. A rule that talks to a service goes in `data/`, other new plain rules in
`model/` or `core/`.

## Build, run, test

```sh
make                                              # sets up everything, asking about each device; "make help" lists the rest
make test                                         # every test below, and the server's, the web version's and DenKit's
./setup.sh                                        # asks what to set up, from a fresh clone too
scripts/tv-install.sh <tv-ip>                     # release build, keeps the app's data
scripts/ipad-install.sh                           # signed with your Apple ID, on the connected iPad
scripts/ipad-install.sh --classic                 # an .ipa for iPadOS 15 and 16, to sideload
scripts/mac-install.sh                            # Den for the Mac, in this Mac's menu bar
(cd mac && swift test)                            # what runs the server and reads its reports
(cd android && ./gradlew testDebugUnitTest lintDebug)  # all three modules
make xcode                                        # the iPhone and iPad app, in Xcode (needs: brew install xcodegen)
make server                                       # the folder server, in this window
make web                                          # build Den in a browser, which the server then serves; "make web-dev" for live changes
make docs-dev                                     # the website with live changes; "make docs" builds it and checks its links
```

The iPad app has two targets. `Den` needs iPadOS 18 and plays through
AetherEngine. `DenClassic` is the same screens for iPadOS 15 (an iPad Air 2),
built with the flag `CLASSIC`, and plays through AVPlayer from `ios/DenClassic/`.
State uses swift-perception (`@Perceptible`, and each view body in
`WithPerceptionTracking`), and features newer than iPadOS 15 go through
`ios/Den/UI/Compat.swift`. Build both targets after a UI change. Xcode can no
longer install on iPadOS 15, so the classic `.ipa` goes on with Sideloadly or
AltStore.

The Mac app is called Den; only its menu says "Den Server", for what it controls. It takes the place of the Terminal window, so like that window it shows the
pairing code and the way to the admin page. It isn't one of the apps for watching, which never do. It
manages nothing itself beyond the first folder and a port that is taken: the rest is on the admin
page. It runs the server in the folder it was built from (`DenFolder` in its Info.plist), so the owner's
stores work and there is one copy of the server. With `--report` the server writes a line of JSON to
stdout whenever something changes (`report`), or one that says why it couldn't start (`CantStart`), and
stops when its stdin closes, so it never outlives the app. The code goes over that pipe only, never the network.
A new reason needs its case in `Problem` in `ServerState.swift`.

Judge speed on a TV with the release build only: a debug build is many times
slower. Check a screen's frame times with
`adb shell dumpsys gfxinfo com.brionmario.den`.

Both apps take their version from `denVersionName` and `denVersionCode` in
`android/gradle.properties`, and a release tag publishes both APKs.

## UI conventions

The rules below are the TV app's. The phone app follows the same spacing and
words, with touch targets of at least 44 dp and one main button per screen; it
has no focus handling to keep.

- **Spacing.** Buttons, chips and tabs in a row are `Spacing.buttons` (16 dp)
  apart. Never a number of its own.
- **Buttons.** Use `Button` and `OutlinedButton` from `ui/Buttons.kt`, not
  the ones in `androidx.tv.material3`, and give every `FilterChip`
  `scale = chipScale()`. They grow by `FOCUS_GROWTH` (1.04) when focused; the
  library's own 1.1 makes a wide button touch its neighbour. Check a row with
  its widest item focused.
- **One label per button.** Progress, time left and counts go beside or above
  a button, never inside it.
- **Focus.** Every screen says where focus starts. Up and Down go to an
  obvious target, using `focusRequester` and key handling where Compose's own
  search would land somewhere surprising (a tab that selects on focus, say).
- **Netflix-like playback UI.** Small, quiet overlays in a corner; the video
  stays visible.
- **Cost.** A full-screen image under scrolling content is drawn to an
  offscreen layer (`CompositingStrategy.Offscreen`). Work that touches the
  network never waits on the player or blocks a frame.
- **Words.** Plain, short, and the same name for a thing everywhere (*Watch
  credits*, *Next episode*).

## Privacy

- The debrid stream link stays in memory: never logged, put in a route or
  written to disk.
- Service keys live only on the computer, in the server's settings file (mode
  0600), and are added only on the admin page. No API returns one. An app calls
  `/via/<service>/…` with its own pass; `Services.ask` swaps in the key, allows
  only the calls listed in `den_admin.py`, and follows no redirect. A new call in
  an app needs its line there. Never add a key field to an app.
- `GET /api/settings` tells the apps which services have a key, never the key,
  and whether only the folder is shown. The apps take both over as they are.
- `POST /api/requests` puts a title that isn't in the folder on a list that only the
  admin page shows. It holds the title, which devices asked (by ID, and the profile if one is sent) and when. `den_worker.py`
  runs `den_find.py` for each, or the owner's script with `--on-request`: values go in
  `DEN_` environment variables, never in a command line. The admin page can't set or
  see the script's path, since anyone with that password could then run a program here.
  `GET /api/requests` gives a paired device the queue to poll: each title's state, progress
  and whether this device, or the profile in `?profile=` on any device, asked for it, with the ID only then, and never who else did or what the script printed.
  A title that isn't on the computer goes to the movie store chosen on the admin's Library page: a provider, one of the
  folders in `server/store/providers/`: `default`, or one of the owner's in `custom/`, with its code in `provider.py`, its picture in `image.png` and the packages it needs in `requirements.txt`, which `den_provider.py --install` puts in its own `packages/`. `den_provider.py` runs it in a process of its own with the title, category, page, year and
  ID, never who asked, and saves what it gets in the shared folder. It also gets the format and
  sizes from Downloads on the Library page (`want` in the settings, in GB; `ask` has bytes), and only the maximum is
  enforced, in `save()`. A list from `run()` means it can't decide: `den_worker.py` marks the request `choose`,
  `GET /api/requests` gives `choices` (a key, name, size and `about`, a line with the seeders and quality that `details()` in `den_provider.py` writes, never the provider's own ID) to those who asked, and
  `POST /api/requests/choose` with `{id, key}` runs it again with `ask["choice"]`. The admin's Requests page can answer for
  anyone (`request-choose`). The answer is kept until the title is here, the store is changed or the request is removed.
  Removing a request ends its run: `Requests.remove` calls `Worker.drop`, which stops the process, and nothing more is started or announced for it.
  A choice that isn't the title asked for (`another()` in `den_provider.py`; `other` in the answer) is saved under its own name, and its files
  settle whether it is a movie or a show (`really()`). The request then has `became`, the path of its first file, so the apps can say
  that one is ready. Its folder can have no IMDb ID, so `Accounts.passes` records who has it before anything is saved: otherwise a private account's would be on everyone's list. `atOnce` in
  the settings (1 to 10, 2 at first) is how many requests run at a time, each in its own thread, process and work folder.
  A provider says how a download is doing with `progress()` from `den_provider.py`: a percentage, size, speed, peers and
  `using`, the name of what downloads it. The page shows only what is given. It prints the
  line for Logs and the apps, and leaves the numbers in the file in `DEN_GOING`, which `den_worker.py` reads into the request's `going`.
  Only the admin's Downloads page shows those (`Downloads.tsx`, `lib/downloads.ts`), from `GET /admin/api/downloads` every 2 seconds; `GET /api/requests` never has them.
  What it prints goes to Logs through `den_log.Output`,
  and the comment in `default/provider.py` has the rules for that: change them together. The admin page picks one by name and can't add one,
  for the same reason as the script. Git ignores all of them but `default`, since they can hold a key. What they sign in with can be in
  `server/store/.env` instead, a `NAME=value` on each line, also ignored: `den_provider.py` puts it in their environment for each run. `den_find.py` never goes online, and has
  the name rules of `web/lib/names.ts`; change them together.
  `/api/requests/ready` clears only the asker's own part. Every app polls while it is open. The bell (`web/components/Bell.tsx`, `RequestScreens.swift`, the phone's `ui/Requests.kt`) shows
  that queue for what this profile asked for, and what became ready, which is kept with the profile. `RequestList` in Swift and Kotlin has
  the rules and words of the web version: change the three together. The TV has the popup and an *Asked for* row, but no bell. Search asks the
  viewer's catalog for the words typed, and Home, Movies and Shows load its rows, in
  folder mode too.
- The computer has the only list of profiles, and an account is one of them, by its ID. `main` is the Guest: always there, for
  anyone, never removed. `GET /api/profiles` gives them all, with their switches (`history`, `share`, `searches`) and whether each is `private`;
  `POST /api/profile` adds or changes one, and `/api/profile/remove` takes it away with what it kept. Only the owner can remove a private one (`account-remove`).
  A private one is on every device's list like any other.
  A device that had profiles of its own joins once: `POST /api/profiles` sends them and gets `ids`, which of the computer's each one is
  (the first one, *Me* or *Guest*, is the Guest unless it was private; others go by name; a private one never joins one that isn't), `/api/profiles/moved` says the device uses those from now on,
  and it then sends what each kept. An app that wasn't updated goes on with the first call and its own IDs. The first start with older settings merges the accounts
  the same way (`_gather`) and leaves them as they were in `config.before-shared-profiles.json`.
- What a profile keeps is records, `{key, at, value}`, in `den_kept.py`: `list:`, `place:`, `seen:`, `hidden:`, `asked:` and `news:` with a title's or an episode's ID, and
  `searches`. The one with the newest `at` wins; `value: null` takes it away. `POST /api/sync` sends the ones changed here and gets those changed elsewhere since `cursor`, which
  only the server reads. It gives a locked private account's device its watchlist only, without titles from TMDB, but takes everything.
  `kept.ts`, `Kept.swift` and `Kept.kt` turn what each app stores into the same records and back, and remember a mark of what was sent; their tests have the same cases: change the three together.
  A title the catalog doesn't know has an ID made from its name, written the same by all three (`folder|movie|…`).
  Places are never taken away, and the oldest that leave a full history leave it on that device only. The apps share every 30 seconds, about 2 seconds after a change (14 while a video plays) and when they leave the screen; a browser every 15, and 1.5 after one.
  Without a computer the apps keep their own profiles, starting with the Guest.
  `adult` is set on the admin page. TMDB's lists and searches go out with `include_adult=true` only when `X-Den-Open` came from a
  private account with `adult` on, else `false`, whatever the app sent (`adult_query`). `GET /api/settings` says
  `adult` to such an open account only, never to a locked one, and only with a TMDB key. The web version then asks TMDB too
  (`tmdb.ts`, `tmdb` in `den.tsx`); otherwise it uses Cinemeta alone. The iPhone, iPad and phone apps add *More from TMDB* to Search. A title from there has `tmdb`, and shows only while the account
  is open. Without an IMDb ID it can't be asked for, since `Accounts` hides what is fetched by that ID.
  `Accounts` in `den_admin.py` keeps them, and who asked for each title. `/api/library?profile=` leaves out titles
  that only private accounts, or ones that don't share, asked for; without a profile, as the TV app calls it, all of those.
  `Accounts.shared` holds the ones of a private account that the owner lets everyone see. Someone whose profile was
  removed no longer counts as having asked, unless nobody else did.
  A device says which profile it is, so only a private account's password protects anything: it has its own hash and
  limit on wrong tries. `/api/private/open` gives a token for 12 hours, sent in the `X-Den-Open` header, and without it the
  server leaves out that account's own titles too. The server gives last watched, searches and requests only with that token. Those already on the device are
  hidden by it until then (`showing` in `den.tsx`, `Account` in Swift and Kotlin), so someone who can read its storage can find them.
  The apps keep the token in memory only, so closing the app locks the account.
  An app shows only *More options* at the end of a private profile (`More.tsx`, `MoreOptions` in the apps): never say there what it is for, or let
  an answer to anyone else say that a private account has or waits for a title. What only a private account has stays hidden when it is
  removed. The TV app has no profiles, so none of this.
- The admin page is closed until `admin`/`admin` is replaced: keys, folders and
  devices answer 401 before that. Five wrong passwords close sign-in for a minute.
- Each paired device has its own pass, kept by the server as a hash, so one can
  be removed without the rest.
- An app's pass to the computer is in the Keychain (encrypted on Android) and goes
  in a header, never in a link. A browser holds it in an `HttpOnly` cookie. The
  connection is plain HTTP: on Android `Http.folder` alone may use it, and only
  for private addresses; every other client refuses anything but HTTPS. The server answers home-network addresses only, and never writes to a folder. A
  file's title is looked up in the viewer's catalog; nothing else about the
  folder leaves the network.
- A new service gets only what it needs (IntroDB: IMDb ID, season, episode),
  and Settings says what is sent and can turn it off.
- Continue watching is shared with a home screen on the same TV (Foyer)
  through `ContinueProvider`, read-only, and only to apps signed with
  Den's own key (a `signature` permission). It holds what the row shows
  and a `den://play/<id>?kind=…&s=…&e=…` link; `ResumeLink` parses that
  link and accepts nothing else.

## Pull requests and releases

- Features go through a pull request; the builders run once the
  `trigger-pr-builder` label is on. Each builds only its own app: the Android
  builder runs when `android/` changes, the iPad builder when `ios/` or `server/` changes, so
  a pull request runs one, the other or both. Small fixes can go straight to
  `main`.
- Show UI changes with a short GIF, not a set of screenshots: record on the TV
  with `adb shell screenrecord --size 1280x720 /sdcard/k.mp4`, then
  `swift scripts/make-gif.swift k.mp4 docs/media/<name>.gif 720 8 <start> <end>`.
  Keep each under about 3 MB.
- `scripts/release.sh` builds the signed TV and phone APKs into `dist/`. Release notes list
  what changed for viewers and use the same GIFs.
- Releases come from annotated tags on `main`: `vX.Y.Z` (matching `denVersionName` in `android/gradle.properties`)
  publishes the TV and phone APKs, `ipad-vX.Y.Z` (matching `MARKETING_VERSION`) an unsigned
  iPad `.ipa` that is never marked latest. Each tag's message is its notes.
- The site describes the app, not how it was tested: no device names or test
  notes.
