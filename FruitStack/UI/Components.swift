import FruitStackArt
import FruitStackCore
import SwiftUI

enum PaperTexture {
    /// Card texture from the active theme.
    static var tile: NSImage { ArtCache.shared.paperTile }
}

/// A paper label pasted onto the scene: slightly rounded, plum outline, flat offset shadow (spec 8.6).
struct PaperCard<Content: View>: View {
    var tilt: Double = 0
    var padding: CGFloat = 16
    var corner: CGFloat = 10
    var fill: Color = Theme.paperLight
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .padding(padding)
            .background(
                ZStack {
                    shape.fill(fill)
                    Image(nsImage: PaperTexture.tile).resizable(resizingMode: .tile).opacity(0.55).clipShape(shape)
                        .blendMode(.multiply)
                }
            )
            .overlay(shape.strokeBorder(Theme.plum, lineWidth: 2))
            .background(shape.fill(Theme.plum.opacity(0.16)).offset(x: 4, y: 5))
            .rotationEffect(.degrees(tilt))
    }
}

/// Plum-outlined display text, like a printed label.
struct OutlinedText: View {
    var text: String
    var size: CGFloat
    var fill: Color = Theme.titleFill
    var outline: Color = Theme.titleOutline
    var width: CGFloat = 2.5
    var shadow: Color? = Theme.titleShadow

    var body: some View {
        ZStack {
            if let shadow {
                stroked.foregroundStyle(shadow).offset(x: width * 1.6, y: width * 1.8)
            }
            stroked.foregroundStyle(outline)
            Text(text).font(Theme.display(size)).foregroundStyle(fill)
        }
    }

    private var stroked: some View {
        ZStack {
            ForEach(0 ..< 12, id: \.self) { i in
                let a = Double(i) / 12 * 2 * .pi
                Text(text).font(Theme.display(size)).offset(x: cos(a) * width, y: sin(a) * width)
            }
        }
    }
}

/// Small capitals heading in the display face.
struct LabelHeading: View {
    var text: String
    var size: CGFloat = 15
    var color: Color = Theme.accent
    var body: some View {
        Text(text.uppercased()).font(Theme.display(size)).tracking(1.5).foregroundStyle(color)
    }
}

struct LabelButtonStyle: ButtonStyle {
    var primary: Bool
    var destructive: Bool = false
    var selected: Bool
    var minWidth: CGFloat = 230
    var fontSize: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let pressed = configuration.isPressed
        let fill = primary ? Theme.accent : (destructive ? Theme.paperLight : Theme.paperLight)
        let text = primary ? Theme.accentText : (destructive ? Theme.danger : Theme.plum)
        return configuration.label
            .font(Theme.display(fontSize))
            .foregroundStyle(text)
            .frame(minWidth: minWidth)
            .padding(.vertical, 9)
            .padding(.horizontal, 18)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(Theme.plum, lineWidth: selected ? 3 : 2))
            .offset(y: pressed ? 3 : 0)
            .background(shape.fill(Theme.plum).offset(y: 4))
            .overlay(alignment: .leading) {
                if selected {
                    Image(systemName: "arrowtriangle.right.fill")
                        .font(.system(size: 12, weight: .black))
                        .foregroundStyle(Theme.plum)
                        .offset(x: -20)
                }
            }
            .scaleEffect(selected ? 1.03 : 1)
            .animation(.easeOut(duration: 0.1), value: selected)
            .contentShape(shape)
    }
}

/// Renders a list of `MenuItem`s with mouse and keyboard selection.
struct MenuList: View {
    @ObservedObject var model: AppModel
    /// Overlay menus (settings, confirm…) vs. the base screen's menu.
    var overlayLayer = false
    var minWidth: CGFloat = 230
    var spacing: CGFloat = 14
    var fontSize: CGFloat = 22

    var body: some View {
        let items = overlayLayer ? model.overlayMenuItems : model.screenMenuItems
        let active = overlayLayer == (model.overlay != nil)
        VStack(spacing: spacing) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                row(item, index: i, selected: active && model.keyboardNav && model.selection == i)
                    .onHover { inside in
                        if inside && active {
                            model.keyboardNav = false
                            model.selection = i
                        }
                    }
            }
        }
    }

    private var active: Bool { overlayLayer == (model.overlay != nil) }

    @ViewBuilder
    private func row(_ item: MenuItem, index: Int, selected: Bool) -> some View {
        switch item.kind {
        case .button:
            Button(item.title) { if active { model.activate(index) } }
                .buttonStyle(LabelButtonStyle(primary: item.primary, destructive: item.destructive, selected: selected, minWidth: minWidth, fontSize: fontSize))
        case let .toggle(get, set):
            SettingRow(title: item.title, selected: selected) {
                PaperToggle(isOn: Binding(get: get, set: { set($0); model.objectWillChange.send() }))
            }
        case let .slider(get, set):
            SettingRow(title: item.title, selected: selected) {
                PaperSlider(value: Binding(get: get, set: { set($0); model.objectWillChange.send() }))
            }
        case let .choice(get, step):
            SettingRow(title: item.title, selected: selected) {
                HStack(spacing: 8) {
                    ChoiceArrow(left: true) { step(-1) }
                    Text(get()).font(Theme.body(16, .heavy)).foregroundStyle(Theme.plum)
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: 130)
                    ChoiceArrow(left: false) { step(1) }
                }
            }
        }
    }
}

struct SettingRow<Control: View>: View {
    var title: String
    var selected: Bool
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 16) {
            Text(title).font(Theme.body(18, .heavy)).foregroundStyle(Theme.plum)
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.accent.opacity(0.12) : .clear)
        )
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2))
    }
}

struct ChoiceArrow: View {
    var left: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: left ? "chevron.left" : "chevron.right")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(Theme.plum)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Theme.interior))
                .overlay(Circle().strokeBorder(Theme.plum, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

struct PaperToggle: View {
    @Binding var isOn: Bool
    var body: some View {
        let w: CGFloat = 54, h: CGFloat = 28
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? Theme.accent : Theme.interior)
            Capsule().strokeBorder(Theme.plum, lineWidth: 2)
            Circle().fill(Theme.paperLight).overlay(Circle().strokeBorder(Theme.plum, lineWidth: 2))
                .frame(width: h - 6, height: h - 6).padding(3)
        }
        .frame(width: w, height: h)
        .contentShape(Capsule())
        .onTapGesture { isOn.toggle() }
        .animation(.easeOut(duration: 0.12), value: isOn)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

struct PaperSlider: View {
    @Binding var value: Double
    var body: some View {
        let w: CGFloat = 170, h: CGFloat = 28
        GeometryReader { geo in
            let trackW = geo.size.width - h
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.interior).frame(height: 10).overlay(Capsule().strokeBorder(Theme.plum, lineWidth: 2)).padding(.horizontal, h / 2 - 4)
                Capsule().fill(Theme.accent).frame(width: max(10, trackW * value + 8), height: 10)
                    .overlay(Capsule().strokeBorder(Theme.plum, lineWidth: 2)).padding(.leading, h / 2 - 4)
                Image(nsImage: ArtCache.shared.fruitImage(tier: 1, radiusPoints: 11))
                    .offset(x: trackW * value - 4, y: -1)
            }
            .frame(height: h)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = min(1, max(0, (g.location.x - h / 2) / trackW))
            })
        }
        .frame(width: w, height: h)
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// A die-cut fruit sticker for the ladder. Fruits not yet made show as dashed outlines (spec 8.6).
struct FruitSticker: View {
    var tier: Int
    var size: CGFloat
    var discovered: Bool
    var showSymbol: Bool = false

    var body: some View {
        let fr = size * 0.36
        ZStack {
            Circle().fill(Theme.plum.opacity(discovered ? 0.18 : 0)).offset(x: 2, y: 3)
            Circle().fill(discovered ? Theme.paperLight : Theme.paper.opacity(0.4))
            if discovered {
                Circle().strokeBorder(Theme.plum, lineWidth: 2)
            } else {
                Circle().strokeBorder(Theme.inkOnBackground.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            Image(nsImage: ArtCache.shared.fruitImage(tier: tier, radiusPoints: fr, style: discovered ? .normal : .outline))
                .offset(y: fr * 0.08)
            if showSymbol && discovered {
                Image(nsImage: ArtCache.shared.symbolImage(tier: tier, size: max(8, size * 0.2)))
                    .padding(2)
                    .background(Circle().fill(Theme.cream))
                    .overlay(Circle().strokeBorder(Theme.plum, lineWidth: 1))
                    .offset(x: size * 0.32, y: size * 0.32)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(FruitNames.name(tier) + (discovered ? "" : ", not made yet"))
    }
}

enum FruitNames {
    /// Theme name if provided, else the config name.
    static func name(_ tier: Int) -> String {
        let c = GameConfig.standard
        guard tier >= 1, tier <= c.maxTier else { return "" }
        return ThemeManager.shared.fruitName(tier, fallback: c.fruit(tier).name)
    }
}
