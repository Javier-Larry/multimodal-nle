import AppKit
import SwiftUI
@testable import AppUI

/// Renders a real SwiftUI page inside an offscreen AppKit window. Unlike
/// `ImageRenderer`, this keeps native text fields and buttons rendered as
/// actual controls, so review captures are representative of the app.
@MainActor
enum HostedSnapshot {
    static func capture<V: View>(
        _ view: V,
        size: CGSize,
        name: String
    ) throws -> URL {
        let hosting = NSHostingView(
            rootView: view
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark)
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.contentView = hosting
        defer {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()

        let bitmap = try requireBitmap(for: hosting)
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        let data = try encodePNG(bitmap)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(name)
        try data.write(to: url)
        print("hosted snapshot: \(url.path) \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
        return url
    }

    private static func requireBitmap(
        for view: NSView
    ) throws -> NSBitmapImageRep {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw SnapshotError.bitmapUnavailable
        }
        return bitmap
    }

    private static func encodePNG(_ bitmap: NSBitmapImageRep) throws -> Data {
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw SnapshotError.pngUnavailable
        }
        return data
    }

    private enum SnapshotError: Error {
        case bitmapUnavailable
        case pngUnavailable
    }
}

@MainActor
struct DisconnectedSettingsFixture {
    let store: LLMSettingsStore
    let defaults: UserDefaults
    let suiteName: String
}

@MainActor
func makeDisconnectedSettings() -> DisconnectedSettingsFixture {
    let suiteName = "ui-snapshots-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    let store = LLMSettingsStore(
        defaults: defaults,
        secrets: InMemorySecretStore()
    )
    return DisconnectedSettingsFixture(
        store: store,
        defaults: defaults,
        suiteName: suiteName
    )
}
