import SwiftUI
import SwiftData

/// Deleting a SwiftData object while a screen that shows it is still on screen (or closing)
/// crashes: the screen re-reads a property of an object that no longer has a context
/// ("backing data was detached from a context", CRUMBLEBAKE-IOS-1). So: close first, delete
/// once the animation is done, and have those screens draw nothing for a deleted object.
enum SafeDelete {
    @MainActor
    static func afterClosing(_ dismiss: DismissAction? = nil, _ delete: @escaping @MainActor () -> Void) {
        dismiss?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { delete() }
    }
}

extension PersistentModel {
    /// False once the object is deleted or detached; screens check this before reading it.
    var isAlive: Bool { !isDeleted && modelContext != nil }
}
