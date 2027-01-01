# Fruit Stack theme reference

The source of truth is the code: `FruitStack/Theme/ThemeManager.swift` (loading),
`FruitStack/Game/ArtCache.swift` (what each image is used for), and
`Packages/FruitStackArt/Sources/FruitStackArt/Palette.swift` (color roles and defaults). If this
file and the code disagree, the code wins. Update this file.

## Folder and lookup

- Each image is found by its base name, case-insensitively, with any of these extensions: png,
  jpg, jpeg, pdf, heic, tif, tiff, gif, webp, or svg where macOS can read it. If a `.pdf` and a
  raster share a name, the PDF wins.
- `theme.json` `"images": {"fruit_01": "art/cherry.png"}` maps an asset to another file. The path
  must stay inside the theme folder.
- Rasters larger than 4096 px are downsampled on load. Unreadable files are reported in Settings
  and replaced by built-in art.

## Assets

| File | Size (template) | Used for | Notes |
|---|---|---|---|
| `fruit_01` … `fruit_11` | see below | Fruit in the crate, the held fruit, the ladder, menus | Square; collision circle centered; diameter = `fruitCircleFraction` × width |
| `symbol_01` … `symbol_11` | 96×96 | Accessibility badge on each fruit when Fruit symbols is on | Drawn upright; must differ by shape |
| `crate_back` | 1792×2216 | Behind the fruit | Crate interior and back wall |
| `crate_front` | 1792×2216 | In front of the fruit | Walls and floor; transparent inside the walls |
| `background` | 2880×1800 | Whole window | Scaled to cover (edges may crop) |
| `particle_juice` | 64×64 | Merge splash drops | White; tinted by `juiceColor`; rotated to point along its motion |
| `particle_seed` | 48×48 | Two watermelons clearing | White if tinted |
| `particle_confetti` | 48×26 | First-watermelon celebration | White; flutters |
| `paper` | 256×256 | Texture tiled over menu cards and labels (multiply blend) | Keep it subtle |
| `icon` | 512×512 | Dock icon while the theme is active | Square |

### Fruit geometry

Tier, name and diameter in game units (the crate is 100 units wide):

| Tier | Fruit | Diameter | Template image (14 px/unit, fraction 0.5882) | Circle |
|---:|---|---:|---:|---:|
| 1 | Cherry | 6 | 144 px | 84 px |
| 2 | Strawberry | 8 | 192 px | 112 px |
| 3 | Grapes | 11 | 262 px | 154 px |
| 4 | Dekopon | 13 | 310 px | 182 px |
| 5 | Persimmon | 16 | 382 px | 224 px |
| 6 | Apple | 20 | 476 px | 280 px |
| 7 | Pear | 24 | 572 px | 336 px |
| 8 | Peach | 28 | 668 px | 392 px |
| 9 | Pineapple | 33 | 786 px | 462 px |
| 10 | Melon | 40 | 952 px | 560 px |
| 11 | Watermelon | 48 | 1144 px | 672 px |

- The rest of the image around the circle is room for stems, leaves, crowns and glow. None of it
  collides.
- Fruit rotate as they roll, so any "lighting" painted into the art rotates with them. Flat or
  rotation-neutral shading looks best.
- Use a different `fruitCircleFraction` (global or per fruit) if your art needs more or less
  margin. The image is scaled so its circle matches the physics circle.

### Crate geometry

Both crate images cover the same rectangle: the crate's outer box, from x = −6 to 106 and
y = −7 to 131.5 game units (112 × 138.5). At the template's 16 px/unit it's 1792×2216 px, and
the coordinates below are measured from the image's **bottom-left**:

- Left inner wall x = 96 px, right inner wall x = 1696 px (the 100-unit interior)
- Floor y = 112 px; wall tops y = 2192 px
- Overflow line y = 1952 px. The game draws it itself, using the `line` color, and pulses it
  in `danger`.
- The front art may overlap the interior by about 1 unit (16 px) for depth, as the wooden lip
  does in Classic.

The held fruit and its guide line hang above the crate, up to about 20 units above the wall tops.
Leave that band of the background calm.

## theme.json

Every key is optional.

```json
{
  "name": "Ocean Pop",
  "author": "Someone",
  "description": "Shown in Settings",
  "version": 1,
  "fruitCircleFraction": 0.5882,
  "tintParticles": true,
  "blend": { "fruits": "alpha", "particles": "alpha", "crateFront": "alpha", "crateBack": "alpha" },
  "fonts": {
    "files": ["MyDisplay.ttf", "MyBody.otf"],
    "display": "My Display",
    "displayWeight": "black",
    "body": "My Body"
  },
  "colors": { "ink": "#1B2A41", "background": "#E8F6FF" },
  "fruits": [ { "name": "Cherry", "juiceColor": "#B3123A", "circleFraction": 0.6 } ],
  "images": { "fruit_01": "art/cherry.pdf" }
}
```

- **blend:** `"add"` is additive: overlapping art gets brighter, which suits glow on dark
  backgrounds. `"alpha"` is normal painting.
- **fonts:** `files` are registered when the theme activates. `display` is used for titles and
  buttons, and `body` for numbers and text. Use a family or PostScript name; check the real name
  with Font Book or Core Text. The body face should have tabular (equal-width) digits, so the
  score doesn't jitter as it changes. The `displayWeight` options are ultralight, thin, light,
  regular, medium, semibold, bold, heavy and black (useful for variable fonts).
- **fruits:** up to 11 entries, smallest first. `name` appears on the price tag, the game-over
  card and high scores. `juiceColor` tints particles.

### Color roles

Colors are `"#RRGGBB"` or `"#RRGGBBAA"`. Classic defaults are in brackets.

| Key | Role |
|---|---|
| `ink` [#3B2230] | Outlines, key lines, and text on cards |
| `background` [#FBF1DC] | Window background and the game-over fade color |
| `card` [#FFF8EA] | Menu cards, labels and stickers |
| `onBackground` [#3B2230] | Text drawn straight on the background |
| `interior` [#F3DFBC] | Stat cells, slider tracks, how-to pictures |
| `accent` [#1F7A78] | Primary buttons, headings, toggles |
| `accentText` [#FFF3D6] | Text on accent buttons and the banner |
| `danger` [#D62839] | Overflow warning, record stamp, destructive buttons |
| `cream` [#FFF3D6] | Text on `danger` badges and ribbons, and the symbol disc |
| `tag` / `tagText` [#E9B53C / #3B2230] | "Next fruit" price tag and its text |
| `woodDark` [#96622F] | Secondary labels on cards (Best, Biggest fruit, stat captions), and Classic crate shading |
| `titleFill` / `titleOutline` / `titleShadow` [#FFF3D6 / #3B2230 / #1F7A78] | Big outlined titles and score pop-ups |
| `line` [#3B22304D] | Overflow line when calm |
| `guide` [#3B223080] | Aim guide dots |
| `wood`, `woodLight`, `leaf`, `leafLight`, `leafOlive`, `stem`, `awningRed`, `hill` | Colors of the built-in Classic art; they only matter for assets your theme doesn't replace |

The validator enforces 4.5:1 contrast for these pairs: ink/card, ink/interior, woodDark/card,
accentText/accent, tagText/tag, onBackground/background and cream/danger.

## Minimal examples

**Recolor only** (no images; Classic art recolored where it reads these colors):

```json
{ "name": "Dusk Market", "colors": { "background": "#3A3450", "onBackground": "#F5E9D8", "hill": "#2B2740" } }
```

**Full reskin:** see `FruitStack/Resources/Themes/neon-grid/`. Its art comes from `NeonArt.swift`
and `art-export neon-theme <dir>`.

## Debug launch flags (Debug builds)

- `-FSStore <dir>`: scratch saves and themes (`<dir>/Themes`)
- `-FSTheme <id>`: select a theme (`neon-grid`, `classic`, `user:<folder>`)
- `-FSFill <n>`: pre-fill the crate with `n` bot drops
- `-FSShow title|settings|pause|gameover|highscores|howto|confirm`, together with
  `-FSShowAfter <s>`
- `-FSScenario melons|watermelons`: trigger a merge celebration
- `-FSSymbols YES`, `-FSSize WxH`, `-FSMute YES`

`Tools/shot.sh` wraps these. With `THEME_DIR=<folder>` it installs the folder and selects it.
