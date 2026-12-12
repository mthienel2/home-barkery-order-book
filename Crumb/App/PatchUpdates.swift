import Foundation
import PatchSDK

/// Over-the-air fixes via Patch (patchrelease.com). Changed Swift ships as WebAssembly and runs
/// inside the app; anything that can't run that way falls back to the code Apple reviewed.
/// Still needs a real App Store build: new packages, new permissions, SwiftData model changes,
/// and code that calls system frameworks (StoreKit, PhotosPicker, PDF drawing, ...).
enum PatchUpdates {
    private static var key: String {
        (Bundle.main.object(forInfoDictionaryKey: "PatchAppKey") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
    }
    private static var enabled: Bool { key.hasPrefix("pak_") }

    /// Early in launch. Sets up the local cache only; no network.
    static func configure() {
        guard enabled else { return }
        Patch.configure(.init(appKey: key))
    }

    /// Applies the newest downloaded fix right away, then checks for a newer one in the background.
    /// A new fix takes effect on the next launch.
    static func start() async {
        guard enabled else { return }
        _ = await Patch.shared.start()
    }
}
