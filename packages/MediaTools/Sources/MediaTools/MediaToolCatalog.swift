// swiftlint:disable line_length
import EditTools
import Foundation

// Machine-readable catalog for media-aware tools. These share the
// `expected_timeline_version` / structured-error contract with `EditTools`,
// but are executed by `MediaToolEngine` because they decode video/audio.
// swiftlint:disable:next type_body_length
public enum MediaToolCatalog {
    public struct Entry: Sendable {
        public let name: String
        public let summary: String
        public let description: String
        public let parameters: JSONValue
    }

    public static let all: [Entry] = coreEntries + creativeEntries

    private static let coreEntries: [Entry] = [
        Entry(
            name: "analyze_music_structure",
            summary: "Analyze tempo, sections, energy and phrase boundaries of a music asset or clip.",
            description: "Read-only. Decodes audio with AVFoundation and returns a deterministic MusicStructure (BPM, beat grid, labeled sections 0...1 energy/confidence, phrase boundaries). Pass asset_id, clip_id, or sequence_id (default first audio clip). Low confidence is advisory.",
            parameters: object(
                required: [],
                properties: [
                    "asset_id": string(),
                    "clip_id": string(),
                    "sequence_id": string()
                ]
            )
        ),
        Entry(
            name: "measure_loudness",
            summary: "Measure EBU R128 loudness of a clip asset or a whole sequence.",
            description: "Read-only. Pass clip_id to analyze that clip's media file, or sequence_id (default first) to measure the mixed timeline.",
            parameters: object(
                required: [],
                properties: [
                    "clip_id": string(),
                    "sequence_id": string()
                ]
            )
        ),
        Entry(
            name: "measure_audio_levels",
            summary: "Return peak and loudness levels for a clip's audio track.",
            description: "Read-only. Reports sample peak, true peak, momentary and short-term maximum loudness.",
            parameters: object(
                required: ["clip_id"],
                properties: ["clip_id": string()]
            )
        ),
        Entry(
            name: "normalize_clip_loudness",
            summary: "Attenuate a clip's gain toward a target LUFS.",
            description: "Measures the clip's asset and multiplies its audio gain to reach target_lufs (default -14). Only attenuation is supported; boosting returns invariant_violation.",
            parameters: object(
                required: ["clip_id"],
                properties: [
                    "clip_id": string(),
                    "target_lufs": .object(["type": .string("number")])
                ]
            )
        ),
        Entry(
            name: "remove_silence",
            summary: "Detect silence in a clip's audio and ripple-delete it from the sequence.",
            description: "Analyzes the clip asset with RMS thresholding, maps kept spans into destination time, and ripples out the gaps across all tracks of the sequence.",
            parameters: object(
                required: ["clip_id"],
                properties: [
                    "clip_id": string(),
                    "threshold_db": .object(["type": .string("number")]),
                    "margin": .object(["type": .string("number")]),
                    "minimum_silence": .object(["type": .string("number")]),
                    "minimum_kept": .object(["type": .string("number")])
                ]
            )
        ),
        Entry(
            name: "track_text",
            summary: "Track a face, rect, or point and write transform keyframes on a text clip.",
            description: "Finds the video clip overlapping the text clip, tracks the selected target, and writes ordinary position/scale keyframes.",
            parameters: object(
                required: ["text_clip_id"],
                properties: [
                    "text_clip_id": string(),
                    "target": targetSchema,
                    "follow_scale": .object(["type": .string("number")]),
                    "smoothing_radius": .object(["type": .string("integer")]),
                    "simplify_tolerance": .object(["type": .string("number")])
                ]
            )
        ),
        Entry(
            name: "track_mask",
            summary: "Track a target and write polygon keyframes on a mask.",
            description: "Tracks the selected face/rect/point over the clip's source range and translates the mask polygon along the path.",
            parameters: object(
                required: ["clip_id", "mask_id"],
                properties: [
                    "clip_id": string(),
                    "mask_id": string(),
                    "target": targetSchema,
                    "smoothing_radius": .object(["type": .string("integer")]),
                    "simplify_tolerance": .object(["type": .string("number")])
                ]
            )
        ),
        Entry(
            name: "track_targets",
            summary: "Track several face/rect/point targets and return their paths.",
            description: "Read-only. Returns sample counts and first/last center per target; set include_samples to include every tracking sample.",
            parameters: object(
                required: ["clip_id", "targets"],
                properties: [
                    "clip_id": string(),
                    "targets": .object([
                        "type": .string("array"),
                        "items": targetSchema
                    ]),
                    "include_samples": .object(["type": .string("boolean")])
                ]
            )
        )
    ]

    private static var creativeEntries: [Entry] {
        [
            Entry(
                name: "generate_supplemental_clip",
                summary: "Render a code-drawn supplemental video clip to a file.",
                description: "Read-only. Draws a deterministic title card, gradient loop, countdown, quote card, or accent sweep with CoreGraphics and writes an H.264 .mov.",
                parameters: object(
                    required: ["kind", "title", "duration_seconds"],
                    properties: [
                        "kind": .object([
                            "type": .string("string"),
                            "enum": .array([
                                .string("titleCard"),
                                .string("gradientLoop"),
                                .string("countdown"),
                                .string("quoteCard"),
                                .string("accentSweep")
                            ])
                        ]),
                        "title": string(),
                        "subtitle": string(),
                        "duration_seconds": .object(["type": .string("number")]),
                        "width": .object(["type": .string("integer")]),
                        "height": .object(["type": .string("integer")]),
                        "output_path": string(),
                        "seed": .object(["type": .string("integer")])
                    ]
                )
            ),
            Entry(
                name: "plan_creative_edit",
                summary: "Invent scored creative edit concepts for a topic.",
                description: "Read-only. Generates several distinct editing concepts (hook, structure, shot/filler plan, captions, edit notes) from the project assets.",
                parameters: object(
                    required: ["topic", "duration_seconds"],
                    properties: [
                        "topic": string(),
                        "duration_seconds": .object(["type": .string("number")]),
                        "tone": string(),
                        "style": string(),
                        "pacing": string(),
                        "seed": .object(["type": .string("integer")]),
                        "max_concepts": .object(["type": .string("integer")]),
                        "music_asset_id": string()
                    ]
                )
            ),
            Entry(
                name: "apply_creative_edit",
                summary: "Compile the best (or chosen) creative concept into a new sequence.",
                description: "Generates concepts, renders supplemental clips for missing beats, appends the compiled sequence to the project, and registers generated assets.",
                parameters: object(
                    required: ["topic", "duration_seconds"],
                    properties: [
                        "topic": string(),
                        "duration_seconds": .object(["type": .string("number")]),
                        "tone": string(),
                        "style": string(),
                        "pacing": string(),
                        "seed": .object(["type": .string("integer")]),
                        "max_concepts": .object(["type": .string("integer")]),
                        "music_asset_id": string(),
                        "concept": string(),
                        "output_directory": string()
                    ]
                )
            ),
            Entry(
                name: "generate_3d_text",
                summary: "Render a style-driven 3D text clip to a ProRes 4444 .mov.",
                description: "Read-only. Maps style keywords to a material and camera preset, extrudes real SCNText with bevel and lighting, and writes a .mov via SceneKit/Metal. Transparent alpha by default so the clip overlays footage; does not modify the timeline.",
                parameters: object(
                    required: ["text", "duration_seconds"],
                    properties: text3DProperties
                )
            ),
            Entry(
                name: "apply_3d_text",
                summary: "Render a 3D text clip and insert it on a new top video track.",
                description: "Mutating. Renders the clip like generate_3d_text, adds a video track named 3D 标题 at index 0, inserts the clip at start_seconds (default 0), registers the generated asset, and increments timeline_version once; failures leave the project unchanged.",
                parameters: object(
                    required: ["text", "duration_seconds"],
                    properties: text3DProperties.merging([
                        "sequence_id": string(),
                        "start_seconds": .object(["type": .string("number")])
                    ]) { _, new in new }
                )
            )
        ]
    }

    private static var text3DProperties: [String: JSONValue] {
        [
            "text": string(),
            "style": string(),
            "duration_seconds": .object(["type": .string("number")]),
            "width": .object(["type": .string("integer")]),
            "height": .object(["type": .string("integer")]),
            "fps": .object(["type": .string("number")]),
            "material": .object([
                "type": .string("string"),
                "enum": .array([
                    .string("chrome"),
                    .string("gold"),
                    .string("metal"),
                    .string("glass"),
                    .string("neon"),
                    .string("matte")
                ])
            ]),
            "camera_move": .object([
                "type": .string("string"),
                "enum": .array([
                    .string("pushIn"),
                    .string("pullOut"),
                    .string("orbit"),
                    .string("tilt"),
                    .string("dramatic")
                ])
            ]),
            "extrusion_depth": .object(["type": .string("number")]),
            "chamfer_radius": .object(["type": .string("number")]),
            "glow_intensity": .object(["type": .string("number")]),
            "accent": string(),
            "background_color": string(),
            "transparent_background": .object(["type": .string("boolean")]),
            "font_name": string(),
            "output_path": string()
        ]
    }

    public static func entry(named name: String) -> Entry? {
        all.first { $0.name == name }
    }

    private static func object(
        required: [String],
        properties: [String: JSONValue]
    ) -> JSONValue {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": .array(required.map { .string($0) }),
            "properties": .object(properties)
        ])
    }

    private static func string() -> JSONValue {
        .object(["type": .string("string")])
    }

    private static var targetSchema: JSONValue {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": .array([.string("kind")]),
            "properties": .object([
                "kind": .object([
                    "type": .string("string"),
                    "enum": .array([
                        .string("face"),
                        .string("rect"),
                        .string("point")
                    ])
                ]),
                "x": .object(["type": .string("number")]),
                "y": .object(["type": .string("number")]),
                "width": .object(["type": .string("number")]),
                "height": .object(["type": .string("number")])
            ])
        ])
    }
}

// swiftlint:enable line_length
