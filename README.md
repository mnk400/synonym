<p>
  <img src="docs/icon.png" width="128" alt="Synonym icon">
</p>

<h1>Synonym</h1>

Intelligently rename screenshots and image files based on their content, completely locally on your Mac.

<p align="center">
  <img src="docs/hero.jpg" width="560" alt="Synonym suggesting names for a folder of film scans">
</p>

```
Screenshot 2026-12-08 at 8.59.05 PM.png  →  2026-12-08 - Terminal and a chat window.png
IMG_1193.jpg                             →  Mobile phone showing a music app.jpg
000213250007.jpg                         →  Path in the woods.jpg
macbook info.png                         →  Macbook Info - Macbook with a cityscape wallpaper.png
```

## What Synonym Can Do

- Synonym uses Apple's on-device models to rename your screenshots or really any photo inputs.
- Synonym tries to keep important details in the name, for example: dates and meaningful words in the old names are kept when relevant.
- Undo ability: Synonym let's you either undo a single rename or a whole batch, or restore original names from History at any time. Older names are attached to the pre-existing files and aren't lost.
- Synonym also allows for automation, where it can watch your screenshots folder, or any other folder, and name new image automatically.

<p align="center">
  <img src="docs/automations-history.webp" width="800" alt="Automations for Downloads and Screenshots, and the History of past renames">
</p>

## Requirements

macOS 27 with Apple Intelligence turned on.

## Install

1. Download the `.dmg` from [Releases](https://github.com/mnk400/synonym/releases/latest)
2. Open it and drag Synonym to Applications

> **Note:** Synonym isn't notarized, so macOS blocks it the first time. Open it once, then go to System Settings > Privacy & Security and click Open Anyway, or run `xattr -cr /Applications/Synonym.app`.

## Build

```sh
scripts/bundle.sh
```

Builds `Synonym.app` and installs it to `~/Applications`.
