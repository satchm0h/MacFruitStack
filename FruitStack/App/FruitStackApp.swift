import AppKit
import SwiftUI

@main
struct FruitStackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel

    init() {
        Theme.registerFonts()
        _model = StateObject(wrappedValue: AppModel())
    }

    var body: some Scene {
        WindowGroup("Fruit Stack") {
            RootView(model: model)
                .frame(minWidth: 760, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 880)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Game") { model.newGame() }.keyboardShortcut("n")
            }
            CommandMenu("Game") {
                Button("Pause") { model.pause() }.keyboardShortcut("p", modifiers: [.command])
                    .disabled(model.screen != .playing)
                Button("Resume") { model.resume() }.disabled(model.screen != .paused)
                Divider()
                Button("How to Play") { model.overlay = .howToPlay }
                Button("High Scores") { model.overlay = .highScores }
                Button("Settings…") { model.overlay = .settings }.keyboardShortcut(",")
                Divider()
                Button("Reload Theme") { model.reloadTheme() }.keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Open Themes Folder") { model.openThemesFolder() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct RootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            ZStack {
                GameViewRepresentable(model: model)
                    .onAppear { model.updateLayout(size: geo.size, scale: displayScale) }
                    .onChange(of: geo.size) { _, s in model.updateLayout(size: s, scale: displayScale) }
                    .onChange(of: displayScale) { _, sc in model.updateLayout(size: geo.size, scale: sc) }

                // Interface layers are rebuilt when the theme changes; the game view is not.
                ZStack {
                    if model.screen != .title {
                        HUDView(model: model)
                            .allowsHitTesting(model.screen == .playing)
                    }

                    switch model.screen {
                    case .title: TitleScreen(model: model)
                    case .paused: PauseScreen(model: model)
                    case .gameOver: GameOverScreen(model: model)
                    case .playing: EmptyView()
                    }

                    if let overlay = model.overlay {
                        switch overlay {
                        case .howToPlay: HowToPlayScreen(model: model)
                        case .highScores: HighScoresScreen(model: model)
                        case .settings: SettingsScreen(model: model)
                        case let .confirm(kind): ConfirmScreen(model: model, kind: kind)
                        }
                    }
                }
                .id(model.themeGeneration)

                if let banner = model.banner {
                    BannerView(text: banner)
                        .position(x: geo.size.width / 2, y: max(40, model.layout.worldRect.minY + 10))
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: model.screen)
            .animation(.easeOut(duration: 0.15), value: model.overlay)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.banner)
        }
        .ignoresSafeArea()
        .background(Theme.paper)
        .preferredColorScheme(Theme.isDark ? .dark : .light)
    }
}
