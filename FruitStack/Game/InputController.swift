import Foundation
import FruitStackCore

/// Turns raw mouse/keyboard state into per-step `GameInput` (spec 5).
final class InputController {
    // Pointer (direct aiming).
    private(set) var pointerX: Double?
    private(set) var usePointer = false
    /// Mouse button is down over the crate: releasing drops (C-3).
    private(set) var armed = false

    // Directional aiming.
    private var leftHeld = false
    private var rightHeld = false
    private var holdTime = 0.0
    private var pendingDelta = 0.0
    private var fast = false

    private var dropRequested = false

    static let fineStep = 1.0
    static let holdDelay = 0.18

    func reset() {
        armed = false
        leftHeld = false
        rightHeld = false
        holdTime = 0
        pendingDelta = 0
        dropRequested = false
    }

    // MARK: Pointer

    func pointerMoved(toUnits x: Double) {
        if let p = pointerX, abs(p - x) < 0.05, !usePointer { return }
        pointerX = x
        usePointer = true
    }

    func pointerDown(atUnits x: Double) {
        pointerX = x
        usePointer = true
        armed = true
    }

    /// `inside` is false when released outside the play area, which cancels.
    func pointerUp(inside: Bool) {
        if armed && inside { dropRequested = true }
        armed = false
    }

    /// Right-click or Escape while holding cancels the drop.
    @discardableResult
    func cancelDrop() -> Bool {
        let was = armed
        armed = false
        return was
    }

    // MARK: Keys

    func directionDown(_ dir: Int, fast: Bool) {
        usePointer = false
        self.fast = fast
        if dir < 0 {
            if !leftHeld { pendingDelta -= InputController.fineStep * (fast ? 4 : 1); holdTime = 0 }
            leftHeld = true
        } else {
            if !rightHeld { pendingDelta += InputController.fineStep * (fast ? 4 : 1); holdTime = 0 }
            rightHeld = true
        }
    }

    func directionUp(_ dir: Int) {
        if dir < 0 { leftHeld = false } else { rightHeld = false }
        holdTime = 0
    }

    func requestDrop() { dropRequested = true }

    // MARK: Per step

    func makeInput(dt: Double) -> GameInput {
        var delta = pendingDelta
        pendingDelta = 0
        if leftHeld != rightHeld {
            holdTime += dt
            if holdTime > InputController.holdDelay {
                // Accelerates the longer the key is held (C-2).
                let t = holdTime - InputController.holdDelay
                let speed = min(fast ? 220 : 130, 38 + 170 * t)
                delta += (rightHeld ? 1 : -1) * speed * dt
            }
        }
        let drop = dropRequested
        dropRequested = false
        if usePointer, let x = pointerX {
            return GameInput(aimX: x, aimDelta: 0, drop: drop)
        }
        return GameInput(aimX: nil, aimDelta: delta, drop: drop)
    }
}
