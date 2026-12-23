---
name: den
description: Working on Den (this repository): the iPhone and iPad app (SwiftUI), the Android TV and phone apps (Kotlin, Compose, Media3) and the folder server (Python). Use before changing its UI, providers, player, site or docs, adding a feature, recording GIFs, or cutting a release.
---

Read [the development notes](../../../docs/web/content/docs/development.mdx) first. It is short and
holds the rules; this file only points at it.

- Layout, build, install on a TV, tests: *Where things are* and *Build, run,
  test*.
- UI rules (shared `Spacing`, one label per button, focus, cost): *UI
  conventions*. Offer to check a UI change on a real TV with the release
  build; ask before you do.
- What may be sent where: *Privacy*. A new service needs a Settings line that
  says what it gets.
- What a service accepts: [provider protocols](../../../docs/web/content/docs/provider-protocols.mdx).
- PRs, GIFs and releases: *Pull requests and releases*.
- Settings as viewers see them: the docs in `docs/web/content/docs/`. Change them
  with the setting.
