# Fruit Stack

A native macOS fruit-merging physics puzzle. Drop fruit into a wooden crate, and two of the same fruit merge into the next one up the ladder. Don't let the crate overflow.

The title, art and audio are all original. Two looks ship with the game. **Neon Grid** (the default) is a dark synthwave night where every fruit is drawn in glowing laser lines. **Classic** is a vintage printed fruit-crate label, with flat inks, plum outlines, slight ink misregistration and paper grain.

## Build and run

Deploys to macOS 14 or later. It was built and tested with Xcode 27.3. The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) and committed, so you only need XcodeGen (`xcodegen generate`) after editing `project.yml` or adding files.

```sh
open FruitStack.xcodeproj           # then Run (⌘R)

# or from the command line:
xcodebuild -project FruitStack.xcodeproj -scheme FruitStack -configuration Release \
  -derivedDataPath build/DerivedData build
open "build/DerivedData/Build/Products/Release/Fruit Stack.app"
```

If `xcodebuild` complains that the active developer directory is the Command Line Tools, prefix commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

## Installer (DMG)

The **FruitStack DMG** scheme builds a Release app and wraps it in a disk image. Opening the image shows a styled installer window: the app and an Applications shortcut sit on glowing pads with an arrow between them, above the instruction "Drag Fruit Stack onto Applications to install".

```sh
# In Xcode: choose the "FruitStack DMG" scheme and Build (⌘B). Or from the command line:
xcodebuild -project FruitStack.xcodeproj -scheme "FruitStack DMG" -configuration Release \
  -derivedDataPath build/DerivedData build
# -> build/dmg/Fruit Stack 1.0.dmg

# Or package an app you already built:
Tools/dmg/make-dmg.sh "build/DerivedData/Build/Products/Release/Fruit Stack.app"
```

- The window layout (size, icon positions, hidden toolbar and sidebar, Retina background) is written directly into the image by [dmgbuild](https://github.com/dmgbuild/dmgbuild), so building needs no Finder scripting or permissions. On first run the script sets dmgbuild up in `Tools/dmg/.venv`, which needs internet access once.
- Layout lives in `Tools/dmg/settings.py`. The background art is `Tools/dmg/background.tiff` (1x + 2x); rebuild it with `Tools/dmg/make-background.sh`.
- Icon labels sit on mid-tone plates, so Finder's label text reads in both Light and Dark mode.
- The `.dmg` file shows the game icon, and so does the mounted volume. The file's icon is a Finder custom icon: it survives zip archives and AirDrop, but most web downloads strip it. Once mounted, the volume still shows the game icon.
- **Distribution:** without signing, the app keeps Xcode's ad-hoc signature. It runs on the Mac that built it, but other Macs block it after download. To sign and notarize, set `SIGN_IDENTITY="Developer ID Application: …"` and optionally `NOTARY_PROFILE=<notarytool keychain profile>` before running the script or the scheme. This needs an Apple Developer account, and the signing path hasn't been exercised yet.

## How to play

1. **Drop.** Aim the fruit above the crate and drop it.
2. **Match.** Two touching fruit of the same kind merge into the next fruit, and you score points for each merge.
3. **Don't overflow.** If a fruit that has landed stays above the dashed line for a full second, the crate is full and the game ends.

Only the five smallest fruit are ever handed to you. Everything else comes from merging, all the way up to the watermelon. Two watermelons that touch clear each other.

| Tier | Fruit | Merge points |
|---:|---|---:|
| 1 | Cherry | 1 |
| 2 | Strawberry | 3 |
| 3 | Grapes | 6 |
| 4 | Dekopon | 10 |
| 5 | Persimmon | 15 |
| 6 | Apple | 21 |
| 7 | Pear | 28 |
| 8 | Peach | 36 |
| 9 | Pineapple | 45 |
| 10 | Melon | 55 |
| 11 | Watermelon | 66 (two clear each other) |

## Controls

| Action | Mouse / trackpad | Keyboard |
|---|---|---|
| Aim | Move the pointer | ← → or A D (tap for fine steps, hold to speed up, Shift for faster) |
| Drop | Click and release | Space, ↓, S or Return |
| Cancel a click-drop | Right-click, or release outside the window | Esc |
| Pause | Pause button | Esc or P |
| Menus | Click | ↑ ↓ to choose, ← → to adjust, Return to select, Esc to go back |

The game pauses itself when the window loses focus or the Mac goes to sleep.

## Features

- **Physics:** custom circle physics on a fixed 1/60 s step with 4 sub-steps. Fruit can't tunnel through walls, a settled pile goes to sleep without jitter, and fruit wakes when its support disappears. Rendering interpolates between physics steps, so motion stays smooth at any refresh rate, including 120 Hz.
- **Screens:** title, how to play (shown on first launch), pause, game over, settings, high scores and confirmation dialogs.
- **Layout:** in a wide window the panels sit beside the crate, and in a tall one they move to the top and bottom. The crate is never covered during play.
- **Motion:** pop-in for the held fruit, a landing squash scaled to the impact, merges that pull together and pop, juice drops, rising score numbers, confetti and a banner for the first watermelon, a seed burst when two watermelons clear, a pulsing overflow line, and a game-over fade that leaves the fruit responsible at full color.
- **Audio:** music is off by default (turn it up in Settings). Merge sounds rise in pitch with tier, chain reactions step up a scale, landing volume follows impact strength (with a voice limit), and the music track loops seamlessly.
- **Themes:** swap every graphic, color and font at runtime from a folder of images (see below).
- **Accessibility:** reduced motion (it also follows the system setting on first launch), optional fruit symbols so fruit is never identified by color alone, a guide-line toggle, and no flashing faster than 1.5 Hz.
- **Saving:** an unfinished game (Continue on the title screen), the top 10 scores, lifetime stats and settings.
- **Save Picture:** saves a PNG of the final pile from the game-over screen.

## Themes

Themes replace the game's graphics without rebuilding the app. Choose one under **Settings → Theme**. Two ship with the game:

- **Neon Grid** (default): a dark synthwave night with a laser-line crate, every fruit drawn in glowing laser lines, additive glow, and Orbitron and Exo 2 fonts.
- **Classic**: the printed fruit-crate label look ("Market Crate"), drawn in code at the exact screen size. Settings saved with the old `market-crate` id switch to it automatically.
- **Dead Harvest**: zombie fruit (drained of color, bruised, moldy, worm-eaten and stitched up) in a rusted, hazard-striped quarantine bin under a smog-choked, ruined skyline with a barbed-wire fence. Effects are slime splashes, maggots and falling ash. Fonts are Creepster and Courier Prime. Regenerate it with `art-export zombie-theme <dir>` (art in `ZombieArt.swift`).

### Making a theme

1. **Settings → Export Theme Template** writes the current theme to `~/Library/Application Support/FruitStack/Themes/My Theme/`. You get every image as an editable file, a `theme.json` with every option filled in, and a `README.txt` giving the exact pixel geometry (collision circles, crate walls, overflow line).
2. Edit or replace any image. Delete an image to fall back to the built-in art for that item.
3. Pick the theme in Settings. Press **⌘⇧R** (Game → Reload Theme) to see edits without restarting.

A theme is just a folder. Every file is optional, and files are found by name with any supported extension (PNG, JPEG, PDF, HEIC, TIFF, or SVG where macOS can read it). PDF is recommended for sharp vector art.

| File | What it is |
|---|---|
| `fruit_01` … `fruit_11` | Square fruit images. The collision circle is centered, with diameter `fruitCircleFraction` × width. |
| `crate_back`, `crate_front` | Drawn behind and in front of the fruit, both stretched over the crate rectangle. |
| `background` | Fills the window, scaled to cover. |
| `symbol_01` … `symbol_11` | Accessibility badges shown when Fruit symbols is on. |
| `particle_juice`, `particle_seed`, `particle_confetti` | Effects, tinted by juice color unless `"tintParticles": false`. |
| `paper` | Texture tiled over menu cards and labels. |
| `icon` | Dock icon while the theme is active. |

The optional `theme.json` can set:
- `name`, `author`, `description`
- `colors`: about 25 named roles, such as `ink`, `background`, `card`, `accent`, `accentText`, `danger`, `titleFill`, `line` and `guide`
- `fonts`: font files in the folder, display and body faces, and display weight
- `fruits`: per-fruit `name`, `juiceColor` and `circleFraction`
- `blend`: `alpha` or `add` for fruit, particles and the crate layers
- `images`: map an asset to a different file name

Bad or missing files never crash the game. Unreadable images are listed in Settings, and the built-in art is used in their place. Huge images are downsampled on load, and file names in `theme.json` can't point outside the theme folder. Themes only change looks. Fruit sizes, physics and scoring stay in `config.json`.

### Command-line tools and the agent skill

- `art-export theme-template <dir> [classic|neon]` writes a complete, editable theme folder without opening the game (build it with `swift build -c release --product art-export` in `Packages/FruitStackArt`).
- `python3 Tools/theme/validate_theme.py <dir>` checks a theme. It covers file names, square fruit images and their sizes, crate proportions, `theme.json` keys and values, font files, and 4.5:1 text contrast for each color pair. It exits with status 1 on errors.
- `THEME_DIR=<dir> Tools/shot.sh /tmp/out.png 7 -FSFill 45` previews a theme in the Debug build, using a scratch save folder.
- **Agent skill:** `.agents/skills/fruit-stack-theme/` (linked from `.claude/skills/`) walks a coding agent through creating a theme end to end. The steps are concept, template, reproducible art, `theme.json`, validation, screenshots of each game state, and delivery. `SKILL.md` follows the open Agent Skills format, and `reference.md` documents every file, pixel measurement and color role. Agents that read `.agents/skills` or `.claude/skills` pick it up automatically; others can be pointed at `SKILL.md`.

Text drawn straight on the background (the Fruit Ladder heading, and the outlines of fruit not yet made) switches to `onBackground` whenever the theme's accent or ink color would be too faint there.

The Neon Grid images are generated by code, then shipped as plain files exactly like a user theme. To rebuild them:

```sh
cd Packages/FruitStackArt
swift run -c release art-export neon-theme ../../FruitStack/Resources/Themes/neon-grid
```

## Project layout

```text
project.yml                         XcodeGen spec (app target + local packages)
Packages/FruitStackCore/            Rules and physics. No UI dependencies; runs headless.
  Sources/.../Config.swift          Fruit ladder and every tunable, with JSON overrides
  Sources/.../PhysicsWorld.swift    Sub-stepped sequential-impulse circle solver
  Sources/.../Game.swift            Dropping, merging, scoring, overflow, save snapshots
  Tests/                            Acceptance, engine and stability tests
Packages/FruitStackArt/             Core Graphics vector art (fruit, symbols, crate, icon)
  Sources/ArtExport/                `art-export` CLI for previews and icon PNGs
FruitStack/                         macOS app
  App/                              App entry, AppModel state machine, debug driver
  Game/                             SpriteKit scene, fruit nodes, input, texture cache
  Theme/                            Theme discovery, loading and template export
  UI/                               SwiftUI theme, components, HUD and screens
  Audio/                            AVAudioEngine sound effects and music
  Storage/                          Versioned JSON persistence
  Resources/                        config.json, fonts, audio, app icon
  Resources/Themes/neon-grid/       The bundled Neon Grid theme (plain files)
Tools/
  test.sh                           Runs the headless test suite
  dmg/                              Installer: make-dmg.sh, settings.py, background art
  theme/validate_theme.py           Theme checker
.agents/skills/fruit-stack-theme/   Agent skill for creating themes (also linked in .claude/skills)
  shot.sh                           Launches the Debug build in a given state and screenshots it
  audio/synth.py                    Offline synthesizer that renders all music and SFX
```

The layers are separate on purpose. Rules and physics know nothing about display, input, audio or storage, so any of those can be replaced.

## Testing

```sh
Tools/test.sh
```

This runs 29 tests in release mode (about 12 s):

- **Acceptance tests** from the requirements: drop distribution, merges, tie-breaking, watermelon pairs, scoring totals, overflow timing and reset, escape, merging in a corner, waking a resting fruit, pausing, save and reload, and a 60-second settled pile with no jitter or drift.
- **Engine tests:** determinism from a seed, fast fruit not tunnelling, the drop input buffer, aim clamping, config loading and an 80-fruit performance budget.
- **Match-contact tests:** a fruit dropped onto its match always merges, never bounces off it, from dead-centre to glancing hits, even with very bouncy settings. They also cover two matching fruit colliding fast, and a freshly merged fruit landing on its match during its merge delay.
- **Stability test:** 16 complete bot games, checking that no fruit is ever launched out of the pile.

### Visual checks

Debug builds accept launch arguments that put the app into a given state. `Tools/shot.sh` uses them to launch the app, wait, and capture its window:

```sh
Tools/shot.sh /tmp/shot.png 6 -FSFill 45                    # crate pre-filled with 45 drops
Tools/shot.sh /tmp/go.png 14 -FSShow gameover -FSShowAfter 1 # forced game over
Tools/shot.sh /tmp/tall.png 6 -FSFill 30 -FSSize 820x1000    # tall layout
KEEP=1 Tools/shot.sh /tmp/hs.png 4 -FSShow highscores        # reuse the last scratch store
```

`shot.sh` always passes `-FSStore /tmp/fs-store -FSMute YES`, so test runs never touch your real saved data and stay silent. On first run it compiles `Tools/winid.swift`, a small window-ID lookup helper.

| Argument | Effect |
|---|---|
| `-FSStore <dir>` | Use a scratch save folder and write live state to `/tmp/fs-state.txt` |
| `-FSMute YES` | Silence music and sound effects |
| `-FSDemo <seconds>` | Start a game and let a bot drop fruit at this interval |
| `-FSFill <n>` | Fast-forward a new game through `n` bot drops |
| `-FSShow <screen>` | Show `pause`, `settings`, `highscores`, `howto`, `title`, `gameover` or `confirm` |
| `-FSShowAfter <s>` | Delay before `-FSShow` (default 3 s) |
| `-FSScenario <name>` | `melons` (makes a watermelon) or `watermelons` (clears a pair) |
| `-FSSize WxH` | Resize the window |
| `-FSSymbols YES` | Turn on fruit symbols |
| `-FSTheme <id>` | Use a theme: `neon-grid` (default), `classic`, or `user:<folder name>` |
| `-FSExportTemplate YES` | Export a theme template at launch. With `-FSStore`, it goes into that scratch folder's `Themes`. |

A capture can come back stale if the window is covered by another app or the main thread is busy. Check `/tmp/fs-state.txt` to confirm what state the app is really in.

## Tuning

Every tunable value is in `FruitStack/Resources/config.json`: fruit sizes, points, drop weights, gravity, bounciness, friction, solver settings, the drop delay, the merge delay and the overflow time. Missing keys fall back to defaults. A file that can't be parsed, or that breaks the rule that every merge frees space, is ignored entirely.

To change the feel:

- If fruit behaves like rubber balls, lower `physics.restitution`.
- If piles lock in place, lower `physics.friction`.
- If the game feels too slow or too fast, change `physics.gravity`.

## Regenerating assets

```sh
# Audio (needs numpy; the script's README explains the venv setup)
Tools/audio/.venv/bin/python Tools/audio/synth.py

# Art previews and app icon
cd Packages/FruitStackArt
swift run -c release art-export sheet /tmp/sheet.png    # all fruit: normal, symbols, silhouette, outline
swift run -c release art-export scene /tmp/scene.png    # crate preview with a pile
swift run -c release art-export icon /tmp/icon          # icon PNGs for the asset catalog
```

## Saved data

`~/Library/Application Support/FruitStack/` holds `settings.json`, `scores.json` (top 10), `stats.json` and `game.json` (an unfinished game). Each file carries a version number so later releases can migrate it. A damaged file is set aside as `*.bad` and defaults are used.

## Status

The first full build is playable, with every required screen and feature from the requirements in place.

Still to do:

- Playtest and tune the physics feel. It hasn't been hand-played yet.
- Listen to and check the synthesized audio.
- Key remapping (X-7) and game-controller support.
- A color-blindness simulation pass (X-2). The grayscale check with symbols on passes.
- Optional modes: daily challenge, timed mode and an online leaderboard.

Known quirk: the first game you finish always shows "New Record".

## Credits

- Fonts: Lilita One and Nunito, SIL Open Font License (see `FruitStack/Resources/Fonts`). Neon Grid uses Orbitron and Exo 2, and Dead Harvest uses Creepster and Courier Prime. All of these are also SIL Open Font License; see each theme's folder under `FruitStack/Resources/Themes/`.
- Music and sound effects: synthesized for this project by `Tools/audio/synth.py`.
