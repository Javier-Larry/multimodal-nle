// swiftlint:disable line_length
import Foundation

extension ToolCatalog {
    /// Additive tool entries for curves, animated masks, and the HSL
    /// secondary qualifier. Kept next to the JSON catalog so tool schemas stay
    /// small and reviewable; `ToolCatalogTests` checks them against the YAML.
    static let proEntries: [Entry] = [
        Entry(
            name: "set_clip_color_curves",
            summary: "Set or clear RGB tone curves on a clip.",
            description: "Patch master/red/green/blue tone curves as 0...1 control points with strictly increasing x. Omitted channels keep the existing curve; an empty array clears that channel.",
            parameters: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array([.string("clip_id"), .string("curves")]),
                "properties": .object([
                    "clip_id": .object(["type": .string("string")]),
                    "curves": .object([
                        "type": .string("object"),
                        "additionalProperties": .bool(false),
                        "properties": .object([
                            "master": curveArraySchema,
                            "red": curveArraySchema,
                            "green": curveArraySchema,
                            "blue": curveArraySchema
                        ])
                    ])
                ])
            ])
        ),
        Entry(
            name: "set_clip_mask_keyframes",
            summary: "Animate or clear one mask polygon with keyframes.",
            description: "Replaces one mask's keyframes (clip-local destination time). Every keyframe must have the same vertex count as the mask. An empty array clears the animation.",
            parameters: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array([.string("clip_id"), .string("mask_id"), .string("keyframes")]),
                "properties": .object([
                    "clip_id": .object(["type": .string("string")]),
                    "mask_id": .object(["type": .string("string")]),
                    "keyframes": .object([
                        "type": .string("array"),
                        "items": .object([
                            "type": .string("object"),
                            "additionalProperties": .bool(false),
                            "required": .array([.string("time"), .string("points")]),
                            "properties": .object([
                                "time": .object([
                                    "type": .string("object"),
                                    "additionalProperties": .bool(false),
                                    "required": .array([.string("num"), .string("den")]),
                                    "properties": .object([
                                        "num": .object(["type": .string("integer")]),
                                        "den": .object(["type": .string("integer")])
                                    ])
                                ]),
                                "points": .object([
                                    "type": .string("array"),
                                    "items": .object([
                                        "type": .string("object"),
                                        "additionalProperties": .bool(false),
                                        "required": .array([.string("x"), .string("y")]),
                                        "properties": .object([
                                            "x": .object(["type": .string("number")]),
                                            "y": .object(["type": .string("number")])
                                        ])
                                    ])
                                ]),
                                "easing": .object([
                                    "type": .string("string"),
                                    "enum": .array([
                                        .string("linear"),
                                        .string("ease_in"),
                                        .string("ease_out"),
                                        .string("ease_in_out")
                                    ])
                                ])
                            ])
                        ])
                    ])
                ])
            ])
        ),
        Entry(
            name: "set_clip_secondary_grade",
            summary: "Set or clear the HSL-qualified secondary grade.",
            description: "Selects pixels by hue/saturation/luminance and applies a bounded grade only there. secondary_grade null clears it.",
            parameters: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array([.string("clip_id"), .string("secondary_grade")]),
                "properties": .object([
                    "clip_id": .object(["type": .string("string")]),
                    "secondary_grade": .object([
                        "oneOf": .array([
                            .object([
                                "type": .string("object"),
                                "additionalProperties": .bool(false),
                                "required": .array([.string("hue_center"), .string("hue_width")]),
                                "properties": .object([
                                    "hue_center": .object(["type": .string("number")]),
                                    "hue_width": .object(["type": .string("number")]),
                                    "softness": .object(["type": .string("number")]),
                                    "saturation_low": .object(["type": .string("number")]),
                                    "saturation_high": .object(["type": .string("number")]),
                                    "luminance_low": .object(["type": .string("number")]),
                                    "luminance_high": .object(["type": .string("number")]),
                                    "invert": .object(["type": .string("boolean")]),
                                    "grade": .object(["type": .string("object")])
                                ])
                            ]),
                            .object(["type": .string("null")])
                        ])
                    ])
                ])
            ])
        ),
        Entry(
            name: "set_clip_effects",
            summary: "Set, append or clear a clip's visual effect chain.",
            description: "Effects apply in order to video, photo and text clips: blur(amount 0-64), sharpen(0-4), glow(amount 0-32, intensity 0-4), vignette(0-1), grain(0-1, seed), pixelate(block 1-64), halftone(cell 2-64, angle), edge_detect(0-1), chromatic_aberration(offset 0-32). effects [] clears; append true extends; max 16.",
            parameters: .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array([.string("clip_id"), .string("effects")]),
                "properties": .object([
                    "clip_id": .object(["type": .string("string")]),
                    "effects": .object([
                        "type": .string("array"),
                        "maxItems": .number(16),
                        "items": .object([
                            "type": .string("object"),
                            "additionalProperties": .bool(false),
                            "required": .array([.string("kind"), .string("amount")]),
                            "properties": .object([
                                "id": .object(["type": .string("string")]),
                                "kind": .object([
                                    "type": .string("string"),
                                    "enum": .array([
                                        .string("blur"),
                                        .string("sharpen"),
                                        .string("glow"),
                                        .string("vignette"),
                                        .string("grain"),
                                        .string("pixelate"),
                                        .string("halftone"),
                                        .string("edge_detect"),
                                        .string("chromatic_aberration")
                                    ])
                                ]),
                                "amount": .object(["type": .string("number")]),
                                "intensity": .object(["type": .string("number")]),
                                "angle": .object(["type": .string("number")]),
                                "seed": .object(["type": .string("integer")])
                            ])
                        ])
                    ]),
                    "append": .object(["type": .string("boolean")])
                ])
            ])
        )
    ]

    private static var curveArraySchema: JSONValue {
        .object([
            "type": .string("array"),
            "maxItems": .number(16),
            "items": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array([.string("x"), .string("y")]),
                "properties": .object([
                    "x": .object(["type": .string("number")]),
                    "y": .object(["type": .string("number")])
                ])
            ])
        ])
    }
}

// swiftlint:enable line_length
