import FruitStackCore
import SwiftUI

/// Panels around the crate. Never covers the crate (S-5); moves between sides and top/bottom (S-6).
struct HUDView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let l = model.layout
        let showLeft = model.screen != .gameOver
        ZStack(alignment: .topLeading) {
            if l.wide {
                if showLeft {
                VStack(alignment: .center, spacing: 26) {
                    ScoreCard(hud: model.hud)
                    NextTag(tier: model.hud.nextTier, showSymbol: model.settings.showSymbols)
                    Spacer()
                    PauseButton(model: model)
                }
                .frame(width: min(230, l.leftPanel.width), height: l.leftPanel.height, alignment: .top)
                .position(x: l.leftPanel.midX, y: l.leftPanel.midY)
                .transition(.opacity)
                }

                VStack(spacing: 10) {
                    LabelHeading(text: "Fruit Ladder", size: 16, color: Theme.headingOnBackground)
                    LadderView(discovered: model.hud.discovered, vertical: true, length: min(l.rightPanel.height - 60, 640), showSymbols: model.settings.showSymbols)
                }
                .frame(width: l.rightPanel.width, height: l.rightPanel.height, alignment: .top)
                .position(x: l.rightPanel.midX, y: l.rightPanel.midY)
            } else if showLeft {
                HStack(alignment: .top, spacing: 18) {
                    ScoreCard(hud: model.hud, compact: true).fixedSize()
                    Spacer()
                    NextTag(tier: model.hud.nextTier, showSymbol: model.settings.showSymbols, compact: true)
                    PauseButton(model: model)
                }
                .frame(width: l.leftPanel.width, height: l.leftPanel.height, alignment: .top)
                .position(x: l.leftPanel.midX, y: l.leftPanel.midY)
            }
            if !l.wide {
                LadderView(discovered: model.hud.discovered, vertical: false, length: min(l.rightPanel.width, 700), showSymbols: model.settings.showSymbols)
                    .frame(width: l.rightPanel.width, height: l.rightPanel.height)
                    .position(x: l.rightPanel.midX, y: l.rightPanel.midY)
            }
        }
        .frame(width: l.size.width, height: l.size.height)
    }
}

struct ScoreCard: View {
    var hud: HUDState
    var compact = false

    var body: some View {
        PaperCard(tilt: -1.5, padding: compact ? 12 : 16) {
            VStack(alignment: .leading, spacing: 2) {
                LabelHeading(text: "Score", size: compact ? 13 : 15)
                Text("\(hud.score)")
                    .font(Theme.body(compact ? 34 : 44, .black))
                    .foregroundStyle(Theme.plum)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.15), value: hud.score)
                    .frame(minWidth: compact ? 110 : 150, alignment: .leading)
                Rectangle().fill(Theme.plum.opacity(0.25)).frame(height: 1.5).padding(.vertical, 4)
                HStack(spacing: 8) {
                    LabelHeading(text: "Best", size: compact ? 12 : 13, color: Theme.woodDark)
                    Text("\(hud.best)").font(Theme.body(compact ? 17 : 20, .heavy)).foregroundStyle(Theme.plum)
                    if hud.isRecord {
                        Text("NEW!").font(Theme.display(12)).foregroundStyle(Theme.cream)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.danger))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Score \(hud.score), best \(hud.best)")
    }
}

/// Price tag shape with a punched hole on the left.
struct TagShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let notch = min(r.height * 0.42, 26)
        p.move(to: CGPoint(x: r.minX + notch, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 8, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + 8), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 8))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 8, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + notch, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// "Next fruit" on a small hanging price tag (spec 8.6).
struct NextTag: View {
    var tier: Int
    var showSymbol: Bool
    var compact = false
    @State private var swing = false

    var body: some View {
        let w: CGFloat = compact ? 150 : 190, h: CGFloat = compact ? 80 : 98
        VStack(spacing: 0) {
            // String to a pin.
            ZStack {
                Rectangle().fill(Theme.plum.opacity(0.7)).frame(width: 2, height: compact ? 10 : 22)
            }
            Circle().fill(Theme.woodDark).overlay(Circle().strokeBorder(Theme.plum, lineWidth: 1.5)).frame(width: 9, height: 9)
                .offset(y: -(compact ? 14 : 26))
                .frame(height: 0)
            ZStack {
                TagShape().fill(Theme.mustard.opacity(0.95))
                Image(nsImage: PaperTexture.tile).resizable(resizingMode: .tile).opacity(0.5).blendMode(.multiply).clipShape(TagShape())
                TagShape().stroke(Theme.plum, lineWidth: 2)
                HStack(spacing: 10) {
                    Circle().fill(Theme.paper).overlay(Circle().strokeBorder(Theme.plum, lineWidth: 2)).frame(width: 12, height: 12)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("NEXT").font(Theme.display(compact ? 16 : 20)).foregroundStyle(Theme.tagText)
                            .lineLimit(1).minimumScaleFactor(0.6).fixedSize()
                        Text(FruitNames.name(tier)).font(Theme.body(compact ? 11 : 13, .heavy)).foregroundStyle(Theme.tagText.opacity(0.75))
                            .lineLimit(1).minimumScaleFactor(0.7).fixedSize()
                    }
                    Spacer(minLength: 0)
                    FruitSticker(tier: tier, size: compact ? 50 : 62, discovered: true, showSymbol: showSymbol)
                        .id(tier)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
            }
            .frame(width: w, height: h)
            .background(TagShape().fill(Theme.plum.opacity(0.16)).offset(x: 3, y: 4))
            .rotationEffect(.degrees(swing ? 2.5 : -2.5), anchor: .top)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: tier)
        .onChange(of: tier) { _, _ in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.3)) { swing.toggle() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next fruit: \(FruitNames.name(tier))")
    }
}

/// The full ladder as a winding row of stickers (S-4, spec 8.6).
struct LadderView: View {
    var discovered: [Bool]
    var vertical: Bool
    var length: CGFloat
    var showSymbols: Bool

    var body: some View {
        let n = 11
        let step = length / CGFloat(n)
        let size = min(step * 0.9, vertical ? 60 : 58)
        let amp = size * 0.32
        let pts: [CGPoint] = (0 ..< n).map { i in
            let along = step * (CGFloat(i) + 0.5)
            let off = sin(CGFloat(i) * 1.05) * amp
            return vertical ? CGPoint(x: amp + size / 2 + off, y: along) : CGPoint(x: along, y: amp + size / 2 + off)
        }
        let w = vertical ? amp * 2 + size : length
        let h = vertical ? length : amp * 2 + size
        ZStack(alignment: .topLeading) {
            Path { p in
                p.addLines(pts)
            }
            .stroke(Theme.inkOnBackground.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
            ForEach(0 ..< n, id: \.self) { i in
                let d = i < discovered.count ? discovered[i] : false
                FruitSticker(tier: i + 1, size: size, discovered: d, showSymbol: showSymbols)
                    .rotationEffect(.degrees(Double((i * 37) % 11) - 5))
                    .position(pts[i])
                    .animation(.spring(response: 0.35, dampingFraction: 0.55), value: d)
            }
        }
        .frame(width: w, height: h)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fruit ladder")
    }
}

struct PauseButton: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Button {
            model.pause()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "pause.fill").font(.system(size: 12, weight: .black))
                Text("Pause").font(Theme.display(16))
            }
        }
        .buttonStyle(LabelButtonStyle(primary: false, selected: false, minWidth: 0, fontSize: 16))
        .help("Pause (Esc)")
        .opacity(model.screen == .playing ? 1 : 0)
    }
}
