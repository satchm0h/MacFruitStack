import FruitStackArt
import FruitStackCore
import SwiftUI

// MARK: Title (S-1, S-2)

struct TitleScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            Theme.paper.opacity(0.78).ignoresSafeArea()
            VStack(spacing: 30) {
                Logo(reducedMotion: model.settings.reducedMotion)
                MenuList(model: model)
                Text("Drop fruit · match pairs · don't overflow the crate")
                    .font(Theme.body(14, .bold))
                    .foregroundStyle(Theme.onBackground.opacity(0.7))
            }
        }
    }
}

struct Logo: View {
    var reducedMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reducedMotion)) { ctx in
            let t = reducedMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                // Ribbon banner behind the title.
                Ribbon(text: "Fresh from the crate")
                    .offset(y: 66)
                OutlinedText(text: "Fruit Stack", size: 92, width: 3.5)
                    .rotationEffect(.degrees(-2))
                fruit(11, r: 54, x: -300, y: 10, t: t, phase: 0)
                fruit(9, r: 40, x: 300, y: -6, t: t, phase: 1.3)
                fruit(1, r: 20, x: -218, y: -64, t: t, phase: 2.1)
                fruit(8, r: 28, x: 228, y: 66, t: t, phase: 0.7)
                fruit(2, r: 18, x: -238, y: 78, t: t, phase: 2.8)
            }
            .frame(height: 230)
        }
    }

    private func fruit(_ tier: Int, r: CGFloat, x: CGFloat, y: CGFloat, t: Double, phase: Double) -> some View {
        let bob = sin(t * 1.6 + phase) * 4
        let rot = sin(t * 1.1 + phase) * 4
        return Image(nsImage: ArtCache.shared.fruitImage(tier: tier, radiusPoints: r))
            .rotationEffect(.degrees(rot))
            .offset(x: x, y: y + bob)
    }
}

struct Ribbon: View {
    var text: String
    var body: some View {
        ZStack {
            HStack(spacing: 290) {
                RibbonTail().fill(Theme.danger.opacity(0.85)).overlay(RibbonTail().stroke(Theme.plum, lineWidth: 2)).frame(width: 44, height: 34)
                RibbonTail().fill(Theme.danger.opacity(0.85)).overlay(RibbonTail().stroke(Theme.plum, lineWidth: 2)).frame(width: 44, height: 34).scaleEffect(x: -1)
            }
            .offset(y: 10)
            Text(text.uppercased())
                .font(Theme.display(17)).tracking(2)
                .foregroundStyle(Theme.cream)
                .frame(width: 330, height: 36)
                .background(Rectangle().fill(Theme.danger))
                .overlay(Rectangle().strokeBorder(Theme.plum, lineWidth: 2))
        }
    }
}

struct RibbonTail: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.35, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: Pause (S-7)

struct PauseScreen: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ZStack {
            Theme.paper.opacity(0.72).ignoresSafeArea()
            PaperCard(tilt: -1, padding: 30) {
                VStack(spacing: 22) {
                    OutlinedText(text: "Paused", size: 52, width: 2.5)
                    Text("Score \(model.hud.score)").font(Theme.body(20, .heavy)).foregroundStyle(Theme.plum)
                    MenuList(model: model)
                }
            }
        }
    }
}

// MARK: Game over (S-10 – S-13)

struct GameOverScreen: View {
    @ObservedObject var model: AppModel
    @State private var appear = false

    var body: some View {
        let l = model.layout
        let r = model.result ?? GameResult(score: 0, best: 0, largestTier: 1, isRecord: false, merges: 0, longestChain: 0)
        let card = PaperCard(tilt: -1.2, padding: 24) {
            VStack(spacing: 14) {
                OutlinedText(text: "Crate full!", size: 40, width: 2.2, shadow: Theme.danger)
                VStack(spacing: 0) {
                    LabelHeading(text: "Final score", size: 14)
                    Text("\(r.score)").font(Theme.body(54, .black)).foregroundStyle(Theme.plum)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if r.isRecord && r.score > 0 {
                        Text("NEW RECORD")
                            .font(Theme.display(15)).foregroundStyle(Theme.danger)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.danger, lineWidth: 2.5))
                            .rotationEffect(.degrees(-4))
                            .scaleEffect(appear ? 1 : 2.2)
                            .opacity(appear ? 1 : 0)
                            .padding(.top, 2)
                    }
                }
                HStack(spacing: 18) {
                    VStack(spacing: 2) {
                        LabelHeading(text: "Best", size: 13, color: Theme.woodDark)
                        Text("\(r.best)").font(Theme.body(22, .heavy)).foregroundStyle(Theme.plum)
                    }
                    Rectangle().fill(Theme.plum.opacity(0.25)).frame(width: 1.5, height: 50)
                    VStack(spacing: 2) {
                        LabelHeading(text: "Biggest fruit", size: 13, color: Theme.woodDark)
                        HStack(spacing: 6) {
                            FruitSticker(tier: max(1, r.largestTier), size: 40, discovered: true)
                            Text(FruitNames.name(max(1, r.largestTier))).font(Theme.body(16, .heavy)).foregroundStyle(Theme.plum)
                        }
                    }
                }
                MenuList(model: model, minWidth: 200, spacing: 12, fontSize: 20)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: 330)
        .scaleEffect(appear ? 1 : 0.9)
        .opacity(appear ? 1 : 0)
        .onAppear {
            withAnimation(model.settings.reducedMotion ? .easeOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.65)) { appear = true }
        }

        // Keep the final pile visible (S-11): sit beside the crate when there's room.
        Group {
            if l.wide && l.leftPanel.width >= 300 {
                card.position(x: l.leftPanel.midX, y: l.size.height / 2)
            } else if l.wide {
                card.position(x: l.worldRect.minX / 2 + 160, y: l.size.height / 2)
            } else {
                card.position(x: l.size.width / 2, y: l.size.height / 2)
            }
        }
        .frame(width: l.size.width, height: l.size.height)
    }
}

// MARK: Modal overlays

struct ModalBackdrop<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Theme.backdrop.ignoresSafeArea()
            content
        }
    }
}

struct SettingsScreen: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ModalBackdrop {
            PaperCard(tilt: 0.6, padding: 28) {
                VStack(spacing: 18) {
                    OutlinedText(text: "Settings", size: 42, width: 2.2)
                    MenuList(model: model, overlayLayer: true, minWidth: 200, spacing: 8, fontSize: 18)
                    if let notice = model.themeNotice {
                        Text(notice).font(Theme.body(13, .bold)).foregroundStyle(Theme.accent)
                            .multilineTextAlignment(.center).frame(maxWidth: 400)
                    }
                    ForEach(ThemeManager.shared.problems.filter { $0 != model.themeNotice }, id: \.self) { problem in
                        Text(problem).font(Theme.body(13, .bold)).foregroundStyle(Theme.danger)
                            .multilineTextAlignment(.center).frame(maxWidth: 400)
                    }
                    Text("Arrow keys to choose and adjust, Return to select, Esc to go back.")
                        .font(Theme.body(12, .bold)).foregroundStyle(Theme.plum.opacity(0.55))
                }
            }
        }
    }
}

struct ConfirmScreen: View {
    @ObservedObject var model: AppModel
    var kind: ConfirmKind

    var body: some View {
        let (title, msg): (String, String) = {
            switch kind {
            case .restart: return ("Restart?", "Your current crate will be emptied.")
            case .quitToTitle: return ("Quit game?", "This game will end and won't be saved.")
            case .resetScores: return ("Reset scores?", "All high scores and statistics will be erased.")
            }
        }()
        ModalBackdrop {
            PaperCard(tilt: -0.8, padding: 26) {
                VStack(spacing: 16) {
                    OutlinedText(text: title, size: 36, width: 2, shadow: Theme.danger)
                    Text(msg).font(Theme.body(16, .bold)).foregroundStyle(Theme.plum).multilineTextAlignment(.center)
                    MenuList(model: model, overlayLayer: true, minWidth: 200, spacing: 12, fontSize: 20)
                }
                .frame(width: 320)
            }
        }
    }
}

struct HighScoresScreen: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let df: DateFormatter = {
            let d = DateFormatter()
            d.dateStyle = .medium
            d.timeStyle = .none
            return d
        }()
        ModalBackdrop {
            PaperCard(tilt: -0.5, padding: 26) {
                VStack(spacing: 16) {
                    OutlinedText(text: "High Scores", size: 40, width: 2.2)
                    if model.scores.isEmpty {
                        Text("No scores yet. Go fill a crate!")
                            .font(Theme.body(17, .bold)).foregroundStyle(Theme.plum.opacity(0.7))
                            .padding(.vertical, 30)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(Array(model.scores.enumerated()), id: \.element.id) { i, s in
                                HStack(spacing: 12) {
                                    Text("\(i + 1).").font(Theme.display(18)).foregroundStyle(i == 0 ? Theme.danger : Theme.accent).frame(width: 34, alignment: .trailing)
                                    Text("\(s.score)").font(Theme.body(20, .black)).foregroundStyle(Theme.plum).frame(width: 90, alignment: .trailing)
                                    FruitSticker(tier: max(1, s.largestTier), size: 30, discovered: true)
                                    Text(FruitNames.name(max(1, s.largestTier))).font(Theme.body(14, .bold)).foregroundStyle(Theme.plum.opacity(0.8)).frame(width: 96, alignment: .leading)
                                    Text(df.string(from: s.date)).font(Theme.body(13, .semibold)).foregroundStyle(Theme.plum.opacity(0.6)).frame(width: 110, alignment: .trailing)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    StatsGrid(stats: model.stats)
                    MenuList(model: model, overlayLayer: true, minWidth: 180, fontSize: 19)
                }
                .frame(width: 440)
            }
        }
    }
}

struct StatsGrid: View {
    var stats: Stats
    var body: some View {
        let items: [(String, String)] = [
            ("Games", "\(stats.gamesPlayed)"), ("Average", "\(stats.averageScore)"), ("Merges", "\(stats.totalMerges)"),
            ("Watermelons", "\(stats.watermelonsMade)"), ("Pairs cleared", "\(stats.watermelonPairsCleared)"), ("Longest chain", "\(stats.longestChain)"),
        ]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(items, id: \.0) { item in
                VStack(spacing: 0) {
                    Text(item.1).font(Theme.body(20, .black)).foregroundStyle(Theme.plum)
                    Text(item.0.uppercased()).font(Theme.display(11)).tracking(1).foregroundStyle(Theme.woodDark)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.interior.opacity(0.7)))
            }
        }
        .padding(.top, 6)
    }
}

// MARK: How to play (S-14, S-15)

struct HowToPlayScreen: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ModalBackdrop {
            PaperCard(tilt: 0.4, padding: 28) {
                VStack(spacing: 22) {
                    OutlinedText(text: "How to Play", size: 42, width: 2.2)
                    HStack(alignment: .top, spacing: 18) {
                        Step(n: 1, title: "Drop", text: "Aim with the mouse or arrow keys. Click or press Space to drop.") { DropPicture() }
                        Step(n: 2, title: "Match", text: "Two of the same fruit merge into the next, bigger fruit.") { MatchPicture() }
                        Step(n: 3, title: "Don't overflow", text: "If fruit stays above the line for a second, the crate is full.") { OverflowPicture() }
                    }
                    MenuList(model: model, overlayLayer: true, minWidth: 200, fontSize: 20)
                    Text("Esc pauses · Right-click or Esc cancels a click-drop")
                        .font(Theme.body(12, .bold)).foregroundStyle(Theme.plum.opacity(0.55))
                }
            }
        }
    }

    struct Step<Picture: View>: View {
        var n: Int
        var title: String
        var text: String
        @ViewBuilder var picture: Picture
        var body: some View {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.interior)
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.plum, lineWidth: 2)
                    picture
                }
                .frame(width: 190, height: 150)
                HStack(spacing: 6) {
                    Text("\(n)").font(Theme.display(16)).foregroundStyle(Theme.accentText)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.accent)).overlay(Circle().strokeBorder(Theme.plum, lineWidth: 1.5))
                    Text(title).font(Theme.display(22)).foregroundStyle(Theme.plum)
                }
                Text(text).font(Theme.body(14, .bold)).foregroundStyle(Theme.plum.opacity(0.8))
                    .multilineTextAlignment(.center).frame(width: 190).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    struct DropPicture: View {
        var body: some View {
            ZStack {
                Image(nsImage: ArtCache.shared.fruitImage(tier: 3, radiusPoints: 16)).offset(y: -42)
                VStack(spacing: 5) { ForEach(0 ..< 5, id: \.self) { _ in Circle().fill(Theme.plum.opacity(0.35)).frame(width: 4, height: 4) } }.offset(y: 2)
                Image(systemName: "cursorarrow").font(.system(size: 20)).foregroundStyle(Theme.plum).offset(x: 22, y: -26)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 6, radiusPoints: 20)).offset(x: -40, y: 44)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 4, radiusPoints: 15)).offset(x: 30, y: 50)
            }
        }
    }

    struct MatchPicture: View {
        var body: some View {
            HStack(spacing: 4) {
                Image(nsImage: ArtCache.shared.fruitImage(tier: 1, radiusPoints: 14))
                Text("+").font(Theme.display(24)).foregroundStyle(Theme.plum)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 1, radiusPoints: 14))
                Image(systemName: "arrow.right").font(.system(size: 16, weight: .black)).foregroundStyle(Theme.accent)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 2, radiusPoints: 20))
            }
        }
    }

    struct OverflowPicture: View {
        var body: some View {
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 14, y: 52))
                    p.addLine(to: CGPoint(x: 176, y: 52))
                }
                .stroke(Theme.danger, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                Image(nsImage: ArtCache.shared.fruitImage(tier: 7, radiusPoints: 22)).offset(x: 10, y: -24)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 9, radiusPoints: 26)).offset(x: -40, y: 30)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 8, radiusPoints: 24)).offset(x: 46, y: 34)
            }
            .frame(width: 190, height: 150)
        }
    }
}

// MARK: Banner (spec 8.7: first watermelon, never blocks play)

struct BannerView: View {
    var text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: ArtCache.shared.fruitImage(tier: 11, radiusPoints: 16))
            Text(text).font(Theme.display(28)).foregroundStyle(Theme.accentText)
            Image(nsImage: ArtCache.shared.fruitImage(tier: 11, radiusPoints: 16))
        }
        .padding(.horizontal, 22).padding(.vertical, 6)
        .background(Capsule().fill(Theme.accent))
        .overlay(Capsule().strokeBorder(Theme.plum, lineWidth: 2.5))
        .background(Capsule().fill(Theme.plum.opacity(0.2)).offset(x: 3, y: 4))
        .allowsHitTesting(false)
    }
}
