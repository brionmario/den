<p align="center">
  <a href="https://brionmario.github.io/den">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-on-dark.svg">
      <img src="docs/brand/logo-on-light.svg" width="220" alt="Den">
    </picture>
  </a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-Apache%202.0-C2578F" alt="Licence: Apache 2.0"></a>
  <img src="https://img.shields.io/badge/iOS%20%C2%B7%20iPadOS-18%2B-4A2C7A?logo=apple&logoColor=white" alt="iOS and iPadOS 18 or later">
  <img src="https://img.shields.io/badge/Android%20%C2%B7%20Android%20TV-7.0%2B-4A2C7A?logo=android&logoColor=white" alt="Android and Android TV 7.0 or later">
</p>

<p align="center">
  <b>Den</b> plays the videos in a folder on your own computer, with their artwork,<br>
  on your phone, tablet, TV and in any browser. No account, no ads, no tracking.
</p>

<p align="center">
  <a href="https://brionmario.github.io/den/docs"><b>Documentation</b></a> ·
  <a href="https://brionmario.github.io/den/docs/getting-started">Get started</a> ·
  <a href="https://brionmario.github.io/den/docs/roadmap">Roadmap</a> ·
  <a href="https://brionmario.github.io/den/docs/troubleshooting">Troubleshooting</a>
</p>

<p align="center">
  <a href="https://brionmario.github.io/den">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/banner-dark.webp">
      <img src="docs/screenshots/banner-light.webp" width="100%" alt="Den drawn on a TV, an iPad, an iPhone, an Android phone and in a browser, with the line: Your films, in every room of the house">
    </picture>
  </a><br>
  <sub>Drawings of the design. The TV app works today, but doesn't look like this yet.</sub>
</p>

---

## Quick start

On the Mac or Linux computer that has your videos:

```bash
git clone https://github.com/brionmario/den.git
cd den
make computer
```

Choose your folder, open the address it shows in a browser on any device at home, and type the six-digit code.

For an app, run `make iphone`, `make android` or `make tv`. On Windows, run
`powershell -ExecutionPolicy Bypass -File setup.ps1` instead of `make computer`. If something is missing, see
[Get started](https://brionmario.github.io/den/docs/getting-started).

## Documentation

Everything lives at **[brionmario.github.io/den](https://brionmario.github.io/den/docs)**:

|                                                                                 |                                                       |
| ------------------------------------------------------------------------------- | ----------------------------------------------------- |
| [Get started](https://brionmario.github.io/den/docs/getting-started)            | Share your videos and watch the first one             |
| [iPhone and iPad](https://brionmario.github.io/den/docs/iphone-ipad)            | Build the app and put it on your device               |
| [Android phone and TV](https://brionmario.github.io/den/docs/android)           | One app for touch, one for the remote                 |
| [In a browser](https://brionmario.github.io/den/docs/browser)                   | Any other device, with nothing to install             |
| [Name your files](https://brionmario.github.io/den/docs/name-your-files)        | So that each video gets the right poster              |
| [The admin page](https://brionmario.github.io/den/docs/admin)                   | Folders, keys, devices and profiles                   |
| [Requests](https://brionmario.github.io/den/docs/requests)                      | What happens when you play a title you don't have     |
| [Server options](https://brionmario.github.io/den/docs/server-options)          | For a server you start in a Terminal window           |
| [Privacy](https://brionmario.github.io/den/docs/privacy)                        | What stays at home, and what doesn't                  |

## Contributing

Bug reports, code and documentation improvements are all welcome. The [development notes](https://brionmario.github.io/den/docs/development) have the layout,
the commands and the conventions; `make help` lists the commands.

## Licence

Den began as a fork of [Filora](https://github.com/PasinduYeshan/filora) by Pasindu Yeshan, and is now developed independently. It also includes work
from Kinema by Thilina Lakshan.

Apache License 2.0. See [LICENSE](LICENSE), [NOTICE](NOTICE) and the
[credits](https://brionmario.github.io/den/docs/credits), also for the films pictured above.
