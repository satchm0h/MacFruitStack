import AppKit
import SpriteKit
import SwiftUI

/// SKView that turns mouse events into aiming and dropping (direct pointing, C-3).
final class GameSKView: SKView {
    weak var model: AppModel?
    private var tracking: NSTrackingArea?

    var gameScene: GameScene? { scene as? GameScene }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    private func unitsX(_ event: NSEvent) -> Double? {
        guard let scene = gameScene else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let sp = scene.convertPoint(fromView: p)
        return scene.units(fromScene: sp).x
    }

    private var canPlay: Bool { model?.screen == .playing && model?.overlay == nil }

    override func mouseMoved(with event: NSEvent) {
        guard canPlay, let x = unitsX(event) else { return }
        gameScene?.input.pointerMoved(toUnits: x)
    }

    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseDown(with event: NSEvent) {
        // Only presses that begin during play can drop (C-6).
        guard canPlay, let x = unitsX(event) else { return }
        gameScene?.input.pointerDown(atUnits: x)
    }

    override func mouseUp(with event: NSEvent) {
        guard canPlay else { return }
        let p = convert(event.locationInWindow, from: nil)
        gameScene?.input.pointerUp(inside: bounds.contains(p))
    }

    override func rightMouseDown(with event: NSEvent) {
        gameScene?.input.cancelDrop()
    }
}

struct GameViewRepresentable: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> GameSKView {
        let v = GameSKView(frame: .zero)
        v.model = model
        v.ignoresSiblingOrder = false
        v.shouldCullNonVisibleNodes = true
        v.allowsTransparency = false
        v.preferredFramesPerSecond = NSScreen.main?.maximumFramesPerSecond ?? 60
        v.presentScene(model.scene)
        model.skView = v
        return v
    }

    func updateNSView(_ nsView: GameSKView, context: Context) {}
}
