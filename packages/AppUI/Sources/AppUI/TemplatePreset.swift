import AutoEdit
import EditTools
import Foundation

/// A reusable set of AI-generation settings. Music and source assets are not
/// stored because they are project-specific; selecting a preset only restores
/// the creative knobs.
public struct TemplatePreset: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var template: EditTemplateKind
    public var title: String
    public var hostName: String
    public var tagline: String
    public var style: EditStyle
    public var pacing: EditPacing
    public var durationSeconds: Double
    public var typewriterTitle: Bool
    public var subtitles: Bool
    public var duckMusic: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        template: EditTemplateKind,
        title: String,
        hostName: String,
        tagline: String,
        style: EditStyle,
        pacing: EditPacing,
        durationSeconds: Double,
        typewriterTitle: Bool,
        subtitles: Bool,
        duckMusic: Bool
    ) {
        self.id = id
        self.name = name
        self.template = template
        self.title = title
        self.hostName = hostName
        self.tagline = tagline
        self.style = style
        self.pacing = pacing
        self.durationSeconds = durationSeconds
        self.typewriterTitle = typewriterTitle
        self.subtitles = subtitles
        self.duckMusic = duckMusic
    }
}

public struct TemplatePresetStore {
    public static let key = "com.multimodalnle.template-presets"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [TemplatePreset] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([TemplatePreset].self, from: data))
            ?? []
    }

    public func save(_ presets: [TemplatePreset]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
