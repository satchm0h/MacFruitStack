import AppKit
import Combine
import FruitStackCore
import SpriteKit
import SwiftUI
import UniformTypeIdentifiers

enum Screen: Equatable {
    case title, playing, paused, gameOver
}

enum ConfirmKind: Equatable {
    case restart, quitToTitle, resetScores
}

enum Overlay: Equatable {
    case howToPlay, highScores, settings
    case confirm(ConfirmKind)
}

struct HUDState: Equatable {
    var score = 0
    var best = 0
    var heldTier = 1
    var nextTier = 1
    var largestTier = 0
    var discovered = [Bool](repeating: false, count: 11)
    var isRecord = false
}

struct GameResult: Equatable {
    var score: Int
    var best: Int
    var largestTier: Int
    var isRecord: Bool
    var merges: Int
    var longestChain: Int
}

/// A keyboard- and mouse-navigable menu row.
struct MenuItem: Identifiable {
    enum Kind {
        case button(() -> Void)
        case toggle(get: () -> Bool, set: (Bool) -> Void)
        case slider(get: () -> Double, set: (Double) -> Void)
        /// A value picked from a list: shows `get()`, `step(±1)` cycles.
        case choice(get: () -> String, step: (Int) -> Void)
    }

    var id: String
    var title: String
    var kind: Kind
    var primary = false
    var destructive = false
}

@MainActor
final class AppModel: ObservableObject, GameSceneDelegate {
    @Published private(set) var screen: Screen = .title
    @Published var overlay: Overlay? { didSet { if overlay != oldValue { selection = defaultSelection() } } }
    @Published private(set) var hud = HUDState()
    @Published var settings: Settings { didSet { settingsChanged(oldValue) } }
    @Published private(set) var scores: [ScoreEntry]
    @Published private(set) var stats: Stats
    @Published private(set) var hasSavedGame: Bool
    @Published private(set) var banner: String?
    @Published private(set) var result: GameResult?
    @Published var selection = 0
    @Published var layout = GameLayout.compute(CGSize(width: 1200, height: 860))
    /// Set when menus are driven by the keyboard, so selection highlight shows.
    @Published var keyboardNav = false
    /// Changes whenever the theme is switched or reloaded; UI layers rebuild on it.
    @Published private(set) var themeGeneration = 0
    /// Last theme problem to show in Settings (nil when fine).
    @Published private(set) var themeNotice: String?

    let scene: GameScene
    let audio = AudioManager()
    let store: Store
    let config: GameConfig
    weak var skView: GameSKView?
    private var game: Game?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var bannerWork: DispatchWorkItem?
    private var fullscreenObserver: AnyCancellable?

    init() {
        #if DEBUG
        store = Store(directory: DebugDriver.storeOverride)
        if let o = DebugDriver.storeOverride { ThemeManager.shared.userFolderOverride = o.appendingPathComponent("Themes") }
        #else
        store = Store()
        #endif
        let url = Bundle.main.url(forResource: "config", withExtension: "json")
        config = GameConfig.load(from: url.flatMap { try? Data(contentsOf: $0) })
        let loadedSettings = store.loadSettings()
        settings = loadedSettings
        // Activate the theme before the scene exists so its palette is in place.
        let initialTheme = ThemeManager.shared.activate(id: loadedSettings.themeID)
        scores = store.loadScores()
        stats = store.loadStats()
        hasSavedGame = store.hasSavedGame
        scene = GameScene(size: CGSize(width: 1200, height: 860))
        scene.sceneDelegate = self
        scene.audio = audio
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("settings.json").path) {
            settings.reducedMotion = true
        }
        applySettings()
        hud.best = scores.first?.score ?? 0
        installKeyMonitor()
        installObservers()
        audio.startMusic()
        audio.setDucked(true)
        if !settings.hasSeenHowToPlay { overlay = .howToPlay }
        selection = defaultSelection()
        themeNotice = initialTheme.warnings.first
        #if DEBUG
        DispatchQueue.main.async { [weak self] in if let self { DebugDriver.run(self) } }
        #endif
    }

    #if DEBUG
    private func botStep(_ g: Game, _ i: Int) {
        g.step(GameInput(aimX: 8 + Double((i * 7919) % 84), drop: g.isHeldReady))
    }

    func debugFastFill(drops: Int) {
        guard let g = game else { return }
        var i = 0
        let target = drops
        var dropped = 0
        while dropped < target && g.state == .playing && i < 60 * 600 {
            let ready = g.isHeldReady
            botStep(g, i)
            if ready { dropped += 1 }
            for e in g.drainEvents() { if case .gameOver = e { break } }
            i += 1
        }
        for _ in 0 ..< 180 where g.state == .playing { g.step(); _ = g.drainEvents() }
        scene.start(game: g)
    }

    func debugScenario(_ name: String) {
        guard let g = game else { return }
        switch name {
        case "melons":
            g.spawnFruit(tier: 10, at: Vec2(30, 60), velocity: Vec2(0, -40))
            g.spawnFruit(tier: 10, at: Vec2(70, 60), velocity: Vec2(0, -40))
            g.spawnFruit(tier: 10, at: Vec2(50, 100))
        case "watermelons":
            g.spawnFruit(tier: 11, at: Vec2(30, 24))
            g.spawnFruit(tier: 11, at: Vec2(72, 60))
        default: break
        }
    }

    func debugForceGameOver() {
        guard let g = game else { return }
        var i = 0
        while g.state == .playing && i < 60 * 900 {
            _ = g.drainEvents()
            botStep(g, i)
            i += 1
        }
        scene.start(game: g)
    }
    #endif

    // MARK: Settings

    private func settingsChanged(_ old: Settings) {
        guard settings != old else { return }
        store.saveSettings(settings)
        if settings.themeID != old.themeID { applyTheme() }
        applySettings()
    }

    // MARK: Themes

    var themeName: String { ThemeManager.shared.active.name }

    /// Switches to the next/previous installed theme.
    func stepTheme(_ dir: Int) {
        let tm = ThemeManager.shared
        tm.discover()
        let list = tm.themes
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == tm.active.id } ?? 0
        settings.themeID = list[(i + dir + list.count) % list.count].id
    }

    /// Re-reads the active theme from disk (for theme authors editing files).
    func reloadTheme() { applyTheme() }

    private func applyTheme() {
        let pack = ThemeManager.shared.activate(id: settings.themeID)
        themeNotice = pack.warnings.first
        if pack.id != (ThemeManager.aliases[settings.themeID] ?? settings.themeID) {
            themeNotice = "Theme not found; using \(pack.name)."
        }
        scene.themeChanged()
        themeGeneration += 1
    }

    func openThemesFolder() {
        let folder = ThemeManager.shared.userFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    func exportThemeTemplate() {
        do {
            let url = try ThemeExporter.exportTemplate(scale: skView?.window?.backingScaleFactor ?? 2)
            themeNotice = "Template saved as \"\(url.lastPathComponent)\" in the Themes folder."
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            themeNotice = "Couldn't export the template: \(error.localizedDescription)"
        }
    }

    private func applySettings() {
        audio.musicVolume = Float(settings.musicVolume)
        audio.sfxVolume = Float(settings.sfxVolume)
        scene.showGuide = settings.showGuide
        scene.showSymbols = settings.showSymbols
        scene.reducedMotion = settings.reducedMotion
    }

    // MARK: Layout

    func updateLayout(size: CGSize, scale: CGFloat) {
        let l = GameLayout.compute(size)
        if l != layout { layout = l }
        scene.apply(layout: l, scale: scale)
    }

    // MARK: Flow (spec 6.1)

    func newGame() {
        store.clearGame()
        hasSavedGame = false
        var rng = SystemRandomNumberGenerator()
        let g = Game(config: config, seed: rng.next())
        begin(g)
    }

    func continueGame() {
        guard let snap = store.loadGame() else { newGame(); return }
        begin(Game(config: config, snapshot: snap))
    }

    private func begin(_ g: Game) {
        game = g
        result = nil
        overlay = nil
        banner = nil
        hud = HUDState()
        hud.best = scores.first?.score ?? 0
        scene.start(game: g)
        screen = .playing
        scene.running = true
        audio.setDucked(false)
        audio.play("sfx_menu_confirm", volume: 0.6)
    }

    func pause() {
        // A finished game is showing its game-over fade; nothing to pause (S-9 edge case).
        guard screen == .playing, game?.state == .playing else { return }
        scene.running = false
        scene.input.reset()
        screen = .paused
        overlay = nil
        selection = defaultSelection()
        saveInProgress()
        audio.setDucked(true)
        audio.play("sfx_menu_back", volume: 0.6)
    }

    func resume() {
        guard screen == .paused else { return }
        overlay = nil
        scene.input.reset()
        screen = .playing
        scene.running = true
        audio.setDucked(false)
        audio.play("sfx_menu_confirm", volume: 0.6)
    }

    func requestRestart() {
        if screen == .paused, game?.state == .playing { overlay = .confirm(.restart) } else { newGame() }
    }

    func requestQuitToTitle() {
        if screen == .paused, game?.state == .playing { overlay = .confirm(.quitToTitle) } else { goToTitle() }
    }

    func goToTitle() {
        if screen == .paused { saveInProgress() }
        scene.running = false
        scene.clearBoard()
        game = nil
        overlay = nil
        screen = .title
        hasSavedGame = store.hasSavedGame
        selection = defaultSelection()
        audio.setDucked(true)
    }

    func quitApp() {
        saveInProgress()
        NSApp.terminate(nil)
    }

    private func saveInProgress() {
        guard let game, game.state == .playing, screen == .playing || screen == .paused else { return }
        store.saveGame(game.snapshot())
        hasSavedGame = true
    }

    func resetScores() {
        scores = []
        stats = Stats()
        store.saveScores(scores)
        store.saveStats(stats)
        hud.best = game?.score ?? 0
    }

    func finishHowToPlay() {
        if !settings.hasSeenHowToPlay { settings.hasSeenHowToPlay = true }
        overlay = nil
    }

    func confirm(_ kind: ConfirmKind) {
        overlay = nil
        switch kind {
        case .restart: newGame()
        case .quitToTitle:
            store.clearGame()
            game = nil
            goToTitle()
        case .resetScores:
            resetScores()
            overlay = .settings
        }
    }

    // MARK: GameSceneDelegate

    func sceneHUDChanged() {
        guard let game else { return }
        var h = hud
        h.score = game.score
        h.heldTier = game.heldTier
        h.nextTier = game.nextTier
        h.largestTier = game.largestTier
        h.discovered = game.discovered
        let prevBest = scores.first?.score ?? 0
        h.best = max(prevBest, game.score)
        h.isRecord = game.score > prevBest && prevBest > 0
        if h != hud { hud = h }
    }

    func sceneMerged(_ m: MergeEvent) {
        if settings.haptics, (m.newTier ?? 12) >= 7 {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    func sceneFirstWatermelon() {
        showBanner("Watermelon!")
    }

    private func showBanner(_ text: String) {
        bannerWork?.cancel()
        banner = text
        let w = DispatchWorkItem { [weak self] in self?.banner = nil }
        bannerWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }

    func sceneGameOverSequenceFinished() {
        guard let game, screen == .playing else { return }
        scene.running = false
        let prevBest = scores.first?.score ?? 0
        let entry = ScoreEntry(score: game.score, date: Date(), largestTier: game.largestTier)
        if game.score > 0 {
            scores = Array((scores + [entry]).sorted { $0.score > $1.score }.prefix(10))
            store.saveScores(scores)
        }
        stats.gamesPlayed += 1
        stats.totalMerges += game.mergeCount
        stats.watermelonsMade += game.topTierMade
        stats.watermelonPairsCleared += game.topTierPairsCleared
        stats.longestChain = max(stats.longestChain, game.longestChain)
        stats.totalScore += game.score
        store.saveStats(stats)
        store.clearGame()
        hasSavedGame = false
        result = GameResult(score: game.score, best: max(prevBest, game.score), largestTier: game.largestTier,
                            isRecord: game.score > prevBest, merges: game.mergeCount, longestChain: game.longestChain)
        screen = .gameOver
        selection = defaultSelection()
        audio.setDucked(true)
    }

    // MARK: Picture (S-13)

    func savePicture() {
        guard let view = skView, let img = scene.snapshotImage(in: view) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH.mm"
        panel.nameFieldStringValue = "Fruit Stack \(df.string(from: Date())).png"
        panel.begin { resp in
            guard resp == .OK, let url = panel.url else { return }
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    // MARK: Menus

    /// Items of the active menu layer (overlay if present, else the screen).
    var menuItems: [MenuItem] { overlay != nil ? overlayMenuItems : screenMenuItems }

    var overlayMenuItems: [MenuItem] {
        if let overlay {
            switch overlay {
            case .howToPlay:
                return [MenuItem(id: "gotit", title: settings.hasSeenHowToPlay ? "Back" : "Let's Play", kind: .button { [weak self] in self?.finishHowToPlay() }, primary: true)]
            case .highScores:
                return [MenuItem(id: "back", title: "Back", kind: .button { [weak self] in self?.overlay = nil }, primary: true)]
            case .settings:
                return settingsItems
            case let .confirm(kind):
                let yes: String
                switch kind {
                case .restart: yes = "Restart"
                case .quitToTitle: yes = "Quit"
                case .resetScores: yes = "Reset"
                }
                return [
                    MenuItem(id: "no", title: "Cancel", kind: .button { [weak self] in
                        self?.overlay = kind == .resetScores ? .settings : nil
                    }, primary: true),
                    MenuItem(id: "yes", title: yes, kind: .button { [weak self] in self?.confirm(kind) }, destructive: true),
                ]
            }
        }
        return []
    }

    var screenMenuItems: [MenuItem] {
        switch screen {
        case .title:
            var items: [MenuItem] = []
            if hasSavedGame {
                items.append(MenuItem(id: "continue", title: "Continue", kind: .button { [weak self] in self?.continueGame() }, primary: true))
            }
            items.append(MenuItem(id: "play", title: hasSavedGame ? "New Game" : "Play", kind: .button { [weak self] in self?.newGame() }, primary: !hasSavedGame))
            items.append(MenuItem(id: "how", title: "How to Play", kind: .button { [weak self] in self?.overlay = .howToPlay }))
            items.append(MenuItem(id: "scores", title: "High Scores", kind: .button { [weak self] in self?.overlay = .highScores }))
            items.append(MenuItem(id: "settings", title: "Settings", kind: .button { [weak self] in self?.overlay = .settings }))
            items.append(MenuItem(id: "quit", title: "Quit", kind: .button { [weak self] in self?.quitApp() }))
            return items
        case .paused:
            return [
                MenuItem(id: "resume", title: "Resume", kind: .button { [weak self] in self?.resume() }, primary: true),
                MenuItem(id: "restart", title: "Restart", kind: .button { [weak self] in self?.requestRestart() }),
                MenuItem(id: "settings", title: "Settings", kind: .button { [weak self] in self?.overlay = .settings }),
                MenuItem(id: "quit", title: "Quit to Title", kind: .button { [weak self] in self?.requestQuitToTitle() }),
            ]
        case .gameOver:
            return [
                MenuItem(id: "again", title: "Play Again", kind: .button { [weak self] in self?.newGame() }, primary: true),
                MenuItem(id: "picture", title: "Save Picture", kind: .button { [weak self] in self?.savePicture() }),
                MenuItem(id: "title", title: "Title", kind: .button { [weak self] in self?.goToTitle() }),
            ]
        case .playing:
            return []
        }
    }

    private var settingsItems: [MenuItem] {
        [
            MenuItem(id: "music", title: "Music", kind: .slider(get: { [unowned self] in settings.musicVolume }, set: { [unowned self] in settings.musicVolume = $0 })),
            MenuItem(id: "sfx", title: "Sound effects", kind: .slider(get: { [unowned self] in settings.sfxVolume }, set: { [unowned self] in
                settings.sfxVolume = $0
            })),
            MenuItem(id: "motion", title: "Reduced motion", kind: .toggle(get: { [unowned self] in settings.reducedMotion }, set: { [unowned self] in settings.reducedMotion = $0 })),
            MenuItem(id: "guide", title: "Guide line", kind: .toggle(get: { [unowned self] in settings.showGuide }, set: { [unowned self] in settings.showGuide = $0 })),
            MenuItem(id: "symbols", title: "Fruit symbols", kind: .toggle(get: { [unowned self] in settings.showSymbols }, set: { [unowned self] in settings.showSymbols = $0 })),
            MenuItem(id: "haptics", title: "Trackpad haptics", kind: .toggle(get: { [unowned self] in settings.haptics }, set: { [unowned self] in settings.haptics = $0 })),
            MenuItem(id: "theme", title: "Theme", kind: .choice(get: { [unowned self] in themeName }, step: { [unowned self] in stepTheme($0) })),
            MenuItem(id: "themesFolder", title: "Open Themes Folder", kind: .button { [weak self] in self?.openThemesFolder() }),
            MenuItem(id: "themeTemplate", title: "Export Theme Template", kind: .button { [weak self] in self?.exportThemeTemplate() }),
            MenuItem(id: "reset", title: "Reset scores…", kind: .button { [weak self] in self?.overlay = .confirm(.resetScores) }, destructive: true),
            MenuItem(id: "done", title: "Done", kind: .button { [weak self] in self?.overlay = nil }, primary: true),
        ]
    }

    private func defaultSelection() -> Int {
        let items = menuItems
        return items.firstIndex { $0.primary } ?? 0
    }

    func activate(_ index: Int) {
        let items = menuItems
        guard items.indices.contains(index) else { return }
        selection = index
        switch items[index].kind {
        case let .button(action):
            audio.play("sfx_menu_confirm", volume: 0.6)
            action()
        case let .toggle(get, set):
            set(!get())
            audio.play("sfx_menu_move", volume: 0.6)
        case let .choice(_, step):
            step(1)
            audio.play("sfx_menu_move", volume: 0.6)
        case .slider:
            break
        }
    }

    private func back() {
        if let overlay {
            audio.play("sfx_menu_back", volume: 0.6)
            switch overlay {
            case .howToPlay: finishHowToPlay()
            case .confirm(.resetScores): self.overlay = .settings
            default: self.overlay = nil
            }
            return
        }
        switch screen {
        case .paused: resume()
        case .gameOver: goToTitle()
        default: break
        }
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            if event.modifierFlags.contains(.command) { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        let down = e.type == .keyDown
        let code = e.keyCode
        if screen == .playing && overlay == nil {
            return handlePlayKey(code: code, down: down, repeat: e.isARepeat, shift: e.modifierFlags.contains(.shift))
        }
        guard down else { return true }
        let items = menuItems
        guard !items.isEmpty else { return false }
        keyboardNav = true
        switch code {
        case 125, 1, 48: // down, s, tab
            selection = (selection + 1) % items.count
            audio.play("sfx_menu_move", volume: 0.5)
        case 126, 13: // up, w
            selection = (selection - 1 + items.count) % items.count
            audio.play("sfx_menu_move", volume: 0.5)
        case 123, 124, 0, 2: // left/right adjust sliders and toggles
            let dir: Double = (code == 124 || code == 2) ? 1 : -1
            if items.indices.contains(selection) {
                switch items[selection].kind {
                case let .slider(get, set):
                    set(min(1, max(0, (get() + dir * 0.1) * 10).rounded() / 10))
                    audio.play("sfx_menu_move", volume: 0.6)
                case let .toggle(get, set):
                    set(!get())
                    audio.play("sfx_menu_move", volume: 0.6)
                case let .choice(_, step):
                    step(Int(dir))
                    audio.play("sfx_menu_move", volume: 0.6)
                default:
                    break
                }
            }
        case 36, 76, 49: // return, enter, space
            if !e.isARepeat { activate(selection) }
        case 53: // escape
            back()
        default:
            return false
        }
        return true
    }

    private func handlePlayKey(code: UInt16, down: Bool, repeat isRepeat: Bool, shift: Bool) -> Bool {
        let input = scene.input
        switch code {
        case 123, 0: // left, a
            if down { if !isRepeat { input.directionDown(-1, fast: shift) } } else { input.directionUp(-1) }
        case 124, 2: // right, d
            if down { if !isRepeat { input.directionDown(1, fast: shift) } } else { input.directionUp(1) }
        case 49, 125, 1, 36, 76: // space, down, s, return, enter
            if down && !isRepeat { input.requestDrop() }
        case 53, 35: // escape, p
            if down && !isRepeat {
                if code == 53, input.cancelDrop() { return true }
                pause()
            }
        default:
            return false
        }
        return true
    }

    // MARK: Focus (S-9)

    private func installObservers() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        })
        observers.append(nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveInProgress() }
        })
        observers.append(nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        })
    }
}
