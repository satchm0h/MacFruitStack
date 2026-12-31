#if DEBUG
import AppKit
import FruitStackCore

/// Debug-only launch arguments for automated visual checks, e.g.
///   -FSStore /tmp/fs   use a scratch save directory
///   -FSDemo 0.8        start a game and drop fruit every 0.8 s with a simple bot
///   -FSShow pause|settings|highscores|howto|title|gameover   (after -FSShowAfter seconds)
///   -FSFill 40         pre-fill the crate with this many dropped fruit (fast-forward)
@MainActor
enum DebugDriver {
    static var storeOverride: URL? {
        UserDefaults.standard.string(forKey: "FSStore").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func run(_ model: AppModel) {
        let d = UserDefaults.standard
        let demo = d.double(forKey: "FSDemo")
        let show = d.string(forKey: "FSShow")
        let after = d.object(forKey: "FSShowAfter") != nil ? d.double(forKey: "FSShowAfter") : 3
        let fill = d.integer(forKey: "FSFill")
        if d.bool(forKey: "FSMute") {
            model.audio.musicVolume = 0
            model.audio.sfxVolume = 0
        }
        if d.string(forKey: "FSStore") != nil { Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let line = "screen=\(model.screen) overlay=\(String(describing: model.overlay)) score=\(model.hud.score) best=\(model.hud.best) result=\(String(describing: model.result?.score)) active=\(NSApp.isActive) visible=\(NSApp.windows.first?.occlusionState.contains(.visible) ?? false)\n"
                try? line.write(toFile: "/tmp/fs-state.txt", atomically: true, encoding: .utf8)
            }
        } }
        if let sz = d.string(forKey: "FSSize") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                let parts = sz.split(separator: "x").compactMap { Double($0) }
                guard parts.count == 2, let w = NSApp.windows.first(where: { $0.frame.width > 300 && $0.frame.height > 300 }) else { return }
                var f = w.frame
                f.origin.y += f.height - parts[1]
                f.size = NSSize(width: parts[0], height: parts[1])
                w.setFrame(f, display: true)
            }
        }
        if d.bool(forKey: "FSSymbols") { model.settings.showSymbols = true }
        if let theme = d.string(forKey: "FSTheme") { model.settings.themeID = theme }
        if d.bool(forKey: "FSExportTemplate") { model.exportThemeTemplate() }
        guard demo > 0 || show != nil || fill > 0 || d.string(forKey: "FSScenario") != nil else { return }
        model.overlay = nil
        if demo > 0 || fill > 0 || ["pause", "gameover"].contains(show ?? "") {
            model.newGame()
        }
        if fill > 0 { model.debugFastFill(drops: fill) }
        if let sc = d.string(forKey: "FSScenario") {
            if model.screen != .playing { model.newGame() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { model.debugScenario(sc) }
        }
        if demo > 0 {
            var i = 0
            Timer.scheduledTimer(withTimeInterval: demo, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard model.screen == .playing else { return }
                    i += 1
                    let x = 10 + Double((i * 37) % 80)
                    model.scene.input.pointerMoved(toUnits: x)
                    model.scene.input.requestDrop()
                }
            }
        }
        if let show {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                switch show {
                case "pause": model.pause()
                case "settings": model.overlay = .settings
                case "highscores": model.overlay = .highScores
                case "howto": model.overlay = .howToPlay
                case "title": model.goToTitle()
                case "gameover": model.debugForceGameOver()
                case "confirm": model.pause(); model.overlay = .confirm(.restart)
                default: break
                }
            }
        }
    }
}
#endif
