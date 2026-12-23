# Working on Den

Den plays the videos in a folder on your computer. It has an iPhone and iPad
app, Android phone and TV apps, a web version with admin pages, and the folder
server they all talk to.

Read [the development notes](docs/web/content/docs/development.mdx) before changing anything. It has
the layout, the build and test commands, and the UI and privacy rules.

## When you change something people see or use

A change to how an app, the web version or the admin pages look or work isn't
finished until these match it:

1. **The Claude design.** Always update it, without asking: the boards of every
   screen that changed, adding or removing boards as screens come and go. Draw
   them from the code, or from the running app if the owner agreed to
   screenshots. The owner has the link to the canvas.
2. **The words.** `README.md` and the pages of the documentation site in
   `docs/web/content/docs/`, where they describe it. The site is the source of truth:
   every guide is a page there, development notes included, never a file elsewhere.

Ask the owner first, each time, before you:

- **Take screenshots**, or open an app, simulator or browser to look at a change.
- **Update the GitHub issues.** With a yes, and once the change is pushed, find
  the open issues it belongs to, usually the ones labelled `design`. Edit the
  description where it no longer fits, and comment with what changed. Close an
  issue only when all of it is done. If none covers the change, offer to open one.

If one of these can't be done, such as without access to the design, say so when
you report the change.

## Rules

- The name is "Den", never "The Den".
- The admin pages are the only place to manage the server: folders, keys,
  devices, requests and where to play from. The apps and the web version never
  link to them, name them, or tell a viewer to do something there. When something
  isn't set up, say only what isn't available. The one exception is
  *More options* in a private account's **Edit profile**, which shows what it keeps
  after a password. Keep it subtle: it never says what it is for.
- Never commit a key, token or password. `ios/Local.xcconfig`, `out/`, `.next/` and
  `node_modules/` in `web/` and `docs/web/` stay out of git.
- Run the tests of every part you changed. For a UI change, offer to look at it
  running.
