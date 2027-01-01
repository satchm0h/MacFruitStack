---
name: fruit-stack-theme
description: Create a new visual theme for Fruit Stack, the macOS fruit-merging game in this repository. A theme replaces the fruit art, crate, background, particles, colors and fonts, and the game loads it at runtime with no rebuild. Use when asked to make, design, reskin or restyle the game, add or edit a theme, or change how the fruit, crate or background look.
---

# Make a Fruit Stack theme

A theme is a folder of images plus an optional `theme.json`. Every file is optional: anything
missing falls back to the built-in Classic art. Themes change looks only. Fruit sizes, physics
and scoring stay in `FruitStack/Resources/config.json`, so don't try to change gameplay here.

Read [reference.md](reference.md) before drawing anything. It has the file names, exact
geometry, every `theme.json` key and the color roles.

## Workflow

### 1. Settle the concept

Decide these before making files:

- **Name and folder.** The folder name becomes the id (lowercase-hyphenated, e.g. `ocean-pop`).
- **Mood and palette.** Is the background light or dark? This decides text colors and blend modes.
- **Where it lives:**
  - Bundled with the app: `FruitStack/Resources/Themes/<id>/`, with id `<id>`. It ships in the app and gets committed.
  - Personal: `~/Library/Application Support/FruitStack/Themes/<folder>/`, with id `user:<folder>`.
- **How much to replace.** A recolor needs only `theme.json`. A full reskin replaces every image.

If the request is vague, propose a concept (name, palette and motifs) and confirm it before
generating art.

### 2. Start from a template

Build the exporter once, then write a complete, editable theme folder. It includes every image at
reference resolution, a `theme.json` with every option, and a `README.txt` with pixel geometry:

```sh
cd Packages/FruitStackArt && swift build -c release --product art-export && cd ../..
Packages/FruitStackArt/.build/release/art-export theme-template <dir> classic   # printed-label base
Packages/FruitStackArt/.build/release/art-export theme-template <dir> neon      # laser-line base
```

If `swift` complains about the developer directory, prefix commands with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

You can also copy `FruitStack/Resources/Themes/neon-grid/`, a finished full-reskin example.

### 3. Make the art reproducibly

Generate images from code. Don't hand-edit rasters, so the theme can be regenerated and tweaked.
Put the generator next to the theme's source, e.g. `Tools/themes/<id>/`, or add it to the art
package.

- **Swift + Core Graphics (preferred, no dependencies).** Follow the Neon Grid example:
  `Packages/FruitStackArt/Sources/FruitStackArt/NeonArt.swift` draws the art, and the
  `neon-theme` mode in `Sources/ArtExport/main.swift` writes the files.
  `FruitArt.image(tier:radius:outline:style:)` reuses the real fruit shapes (styles `.normal`,
  `.neon`, `.rotten`). That's a quick way to get correctly fitted fruit in a new style.
  Dead Harvest (`ZombieArt.swift`, `art-export zombie-theme`) is a second worked example. It
  passes colors through a filter via `Draw.colorMap`, then paints decay on top of each fruit's
  body, clipped to its shape.
- **Python + Pillow**, or any tool that writes PNG. Make a local venv; don't install globally.
- **PDF** (vector) gives crisp art at every window size. PNG must follow the sizes in the reference.

Hard rules, which the validator enforces where it can:

- Fruit images are square, and the collision circle is centered with diameter =
  `fruitCircleFraction` × width (default 0.5882). **The visible body must fill that circle.**
  Fruit have to look like they touch when they collide and merge. Stems, leaves and glow can
  stick out beyond it.
- Draw each fruit at about **14 px per game unit**, so line weights match across sizes. The
  template's file sizes already do this.
- All 11 fruit must be told apart by **shape and markings, not color alone**. Check this in
  grayscale. They should read as a clear size ladder, from cherry (tier 1) to watermelon (tier 11).
- `crate_back` and `crate_front` are both stretched over the crate rectangle (1792×2216 px at the
  template scale). Keep `crate_front` **transparent inside the walls**.
- Particles are tinted by each fruit's `juiceColor`, so draw them **white** (or set
  `"tintParticles": false`).
- Keep the background quiet. The fruit should be the brightest, busiest thing on screen.
- Art, fonts and names must be original or properly licensed. Bundled fonts must allow
  redistribution (e.g. SIL OFL); ship their license text in the theme folder. Don't copy another
  game's artwork or look.

### 4. Write `theme.json`

Set `name`, `author` and `description`. If you bundle fonts, check that the body face has
equal-width digits (or a tabular-figures feature), or the score will jitter as it changes. The
validator can't check this. Measure the advance widths of 0–9 with Core Text, or pick a monospaced
face. Then set the `colors` for the UI roles (text on cards,
buttons, the price tag and the background all need **4.5:1 contrast**), `fonts`, per-fruit
`fruits[].juiceColor` (and `name` if the fruit are renamed), and `blend`. For glowing art on a
dark background, use `"add"` for `fruits` and `particles`. See the reference for every key.

### 5. Validate

```sh
python3 Tools/theme/validate_theme.py <dir>
```

Fix every ERROR. Fix WARNs too unless they're deliberate (for example, a theme that only
replaces a few images).

### 6. Look at it in the game

Build the debug app, then screenshot the theme in several states. `THEME_DIR` installs the
folder into a scratch store (your real saved data is untouched) and selects it:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project FruitStack.xcodeproj \
  -scheme FruitStack -configuration Debug -derivedDataPath build/DerivedData build
THEME_DIR=<dir> Tools/shot.sh /tmp/t-play.png 7 -FSFill 45                       # busy crate
THEME_DIR=<dir> Tools/shot.sh /tmp/t-title.png 4 -FSShow title -FSShowAfter 0.5
THEME_DIR=<dir> Tools/shot.sh /tmp/t-settings.png 4 -FSShow settings -FSShowAfter 0.5
THEME_DIR=<dir> Tools/shot.sh /tmp/t-over.png 16 -FSShow gameover -FSShowAfter 1
THEME_DIR=<dir> Tools/shot.sh /tmp/t-symbols.png 7 -FSFill 45 -FSSymbols YES
THEME_DIR=<dir> Tools/shot.sh /tmp/t-tall.png 7 -FSFill 30 -FSSize 820x1000
THEME_DIR=<dir> Tools/shot.sh /tmp/t-melon.png 2.6 -FSScenario melons           # watermelon celebration
```

Open each screenshot and check it critically:

- Do touching fruit look like they touch, with no gaps or overlaps?
- Can every fruit be told from its neighbors on the ladder?
- Is all text readable, and does the title wrap badly?
- Is the overflow line visible? Is the crate interior clear?
- Is the game-over card legible over the dimmed pile?
- Do decorations accidentally form faces? Two dark spots above a horizontal line read as a face.

If a capture shows a stale or empty frame, the window was covered or still busy; retake it with
a longer wait. `/tmp/fs-state.txt` reports what the app is really showing.

### 7. Deliver

- **Bundled theme:** the folder is picked up automatically (`Resources/Themes` is a folder
  reference, so the project needs no changes). Add the theme to the list in the README's
  "Themes" section, credit its fonts, and commit the theme folder together with its generator.
- **Personal theme:** copy the folder into `~/Library/Application Support/FruitStack/Themes/`.
  The player picks it under Settings → Theme and can reload edits with ⌘⇧R.
- Report what the theme replaces, what falls back to Classic, and any validator warnings left on
  purpose.
