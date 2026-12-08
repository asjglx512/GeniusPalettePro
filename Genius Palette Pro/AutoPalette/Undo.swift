import SwiftUI

extension UndoManager {
    /// Makes a change undoable (and redoable, from the Edit menu) by swapping a stored value back.
    func remember<T>(_ name: String, on target: AnyObject, was old: T, now current: @escaping () -> T, apply: @escaping (T) -> Void) {
        registerUndo(withTarget: target) { [weak self] _ in
            let redo = current()
            apply(old)
            self?.remember(name, on: target, was: redo, now: current, apply: apply)
        }
        setActionName(name)
    }
}
