# Fruit Stack

A native macOS fruit-merging physics puzzle. Drop fruit into a wooden crate; two of the same fruit merge into the next one up the ladder. Don't let the crate overflow.

All art, audio and the title are original. The look is a vintage printed fruit-crate label ("Market Crate").

## Build and run

Requires Xcode 16+ and macOS 14+. The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). The generated project is committed, so you only need XcodeGen after changing `project.yml`.

```sh
open FruitStack.xcodeproj           # then Run (⌘R)
# or from the command line:
xcodebuild -project FruitStack.xcodeproj -scheme FruitStack -configuration Release -derivedDataPath build/DerivedData build
open "build/DerivedData/Build/Products/Release/Fruit Stack.app"
```

Run the headless acceptance tests:

```sh
Tools/test.sh
```

## Controls

| Action | Mouse / trackpad | Keyboard |
|---|---|---|
| Aim | Move the pointer | ← → or A D (tap for fine steps, hold to speed up, Shift for faster) |
| Drop | Click and release | Space, ↓, S or Return |
| Cancel a click-drop | Right-click, or release outside the window | Esc |
| Pause | Pause button | Esc or P |
| Menus | Click | ↑ ↓ to choose, ← → to adjust, Return to select, Esc to go back |

The game pauses itself when the window loses focus.

## Layout

```text
Packages/FruitStackCore   Rules + physics. No UI dependencies; runs headless (swift test).
Packages/FruitStackArt    Core Graphics vector art: fruit, symbols, crate, background, icon.
                          `swift run -c release art-export sheet|scene|fruits|icon <out>`
FruitStack/               macOS app: SpriteKit scene, SwiftUI HUD/menus, audio, storage.
FruitStack/Resources/config.json   Every tunable (sizes, scores, physics, timers).
Tools/audio/synth.py      Offline synthesizer that renders all music and SFX.
Tools/shot.sh             Launches the debug build in a given state and screenshots it.
```

### Tuning

Edit `FruitStack/Resources/config.json`. Missing keys fall back to defaults, and an invalid file falls back entirely (for example, one that breaks the rule that every merge frees space).

### Debug launch arguments (Debug builds only)

`-FSStore <dir>` (scratch save folder), `-FSMute YES`, `-FSDemo <seconds>` (bot drops fruit), `-FSFill <n>` (pre-fill the crate), `-FSShow pause|settings|highscores|howto|gameover|confirm`, `-FSShowAfter <s>`, `-FSSize WxH`, `-FSSymbols YES`.

## Saved data

`~/Library/Application Support/FruitStack/` holds `settings.json`, `scores.json` (top 10), `stats.json` and `game.json` (an unfinished game). Each file carries a version number. Damaged files are set aside as `*.bad` and defaults are used.

## Credits

- Fonts: Lilita One and Nunito, SIL Open Font License (see `FruitStack/Resources/Fonts`).
- Music and sound effects: synthesized by `Tools/audio/synth.py` for this project.
