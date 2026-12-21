# Development notes

Short rules for working on this app, for people and coding agents. The
README's [Build from source](../README.md#build-from-source) has the setup;
[provider-protocols.md](provider-protocols.md) has what each service sends and
accepts.

## Where things are

| Path | What |
| --- | --- |
| `android/shared` | What the TV and phone apps share: everything below except screens. Unit tested. |
| `android/app/.../ui` | The TV app: Compose for TV screens. `Theme.kt` holds `Palette` and `Spacing`. |
| `android/phone/.../ui` | The phone app: Material 3 touch screens, with its own `Palette` and `Spacing` in `Theme.kt`. `Palette` follows the profile's theme. |
| `android/shared/.../data/Profiles.kt`, `AppTheme.kt` | Who is watching, and the themes. The phone app uses them, with the same names and colours as iOS; `PhoneApp.use` swaps the library. The TV app has neither yet. |
| `android/shared/.../providers` | One class per service (catalogs, stream addons, debrid, IntroDB). |
| `android/shared/.../data` | Catalog, playback resolver, library, settings, the pass to the computer, `Http`. |
| `android/shared/.../model` | Plain rules in Kotlin, such as `SkipRule`. Unit tested. |
| `android/shared/.../core` | Rules adapted from Den: file choice, ranking, episode order, track labels. No network. |
| `ios/DenKit/.../AppTheme.swift` | The iPad and iPhone app's colour themes. Screens read them through `Palette` in `ios/Den/UI/Theme.swift`, never as fixed colours. |
| `ios/DenKit/.../Profiles.swift` | Who is watching. Each profile has its own `Library`, `RecentSearches` and theme; `AppModel.use` swaps them. The folder and the other settings are shared by all. |
| `ios/Den/UI/Glass.swift` | `glass(_:)`: Liquid Glass on iOS 26, material before it. Use it for controls that float over pictures, not for rows of content. |
| `server/` | The folder server: shares folders of videos with the apps. Standard library only. `den_server.py` has the library, pairing and files; `den_admin.py` the admin account, devices, service keys and `/admin/api`. |
| `server/web/` | Den in a browser, served at `/`. Plain files with no build step, written for iPadOS 15's Safari: no newer syntax. `names.js` has the rules of `FolderName.swift` and `FolderName.kt`; change the three together. |
| `android/shared/.../data/Folder*.kt` | The folder on Android: finding the server, pairing, the library and what plays. Both apps use it. |
| `site/` | The website (GitHub Pages): home, features, guide, roadmap. |
| `scripts/` | `tv-install.sh`, `ipad-install.sh`, `release.sh`, `make-gif.swift`. |

`core/` holds the plain rules (file choice, episodes, tracks, subtitles), changed
here directly. A rule that talks to a service goes in `data/`, other new plain rules in
`model/` or `core/`.

## Build, run, test

```sh
scripts/tv-install.sh <tv-ip>                     # release build, keeps the app's data
scripts/ipad-install.sh                           # signed with your Apple ID, on the connected iPad
scripts/ipad-install.sh --classic                 # an .ipa for iPadOS 15 and 16, to sideload
(cd android && ./gradlew testDebugUnitTest lintDebug)  # all three modules
```

The iPad app has two targets. `Den` needs iPadOS 18 and plays through
AetherEngine. `DenClassic` is the same screens for iPadOS 15 (an iPad Air 2),
built with the flag `CLASSIC`, and plays through AVPlayer from `ios/DenClassic/`.
State uses swift-perception (`@Perceptible`, and each view body in
`WithPerceptionTracking`), and features newer than iPadOS 15 go through
`ios/Den/UI/Compat.swift`. Build both targets after a UI change. Xcode can no
longer install on iPadOS 15, so the classic `.ipa` goes on with Sideloadly or
AltStore.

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
  admin page shows. It holds the title, which devices asked and when. Search asks the
  viewer's catalog for the words typed, in folder mode too.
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
