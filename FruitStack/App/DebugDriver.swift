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
        guard demo > 0 || show != nil || fill > 0 else { return }
        model.overlay = nil
        if demo > 0 || fill > 0 || ["pause", "gameover"].contains(show ?? "") {
            model.newGame()
        }
        if fill > 0 { model.debugFastFill(drops: fill) }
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
