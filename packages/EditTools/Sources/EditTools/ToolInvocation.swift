// swiftlint:disable type_body_length
import Foundation
import TimelineCore

/// One atomic tool with its typed arguments.
public enum ToolInvocation: Sendable {
    case getTimeline(GetTimelineArgs)
    case insertClip(InsertClipArgs)
    case overwriteClip(OverwriteClipArgs)
    case rippleDelete(RippleDeleteArgs)
    case trimClip(TrimClipArgs)
    case splitClip(SplitClipArgs)
    case slideClip(SlideClipArgs)
    case slipClip(SlipClipArgs)
    case addMarker(AddMarkerArgs)
    case removeMarker(RemoveMarkerArgs)
    case addTrack(AddTrackArgs)
    case removeTrack(RemoveTrackArgs)
    case updateTrack(UpdateTrackArgs)
    case setClipTransform(SetClipTransformArgs)
    case setClipBlendMode(SetClipBlendModeArgs)
    case setClipTransition(SetClipTransitionArgs)
    case setClipSpeed(SetClipSpeedArgs)
    case setClipAnimation(SetClipAnimationArgs)
    case setClipAudio(SetClipAudioArgs)
    case setClipColor(SetClipColorArgs)
    case setClipLUT(SetClipLUTArgs)
    case setClipChromaKey(SetClipChromaKeyArgs)
    case setClipMasks(SetClipMasksArgs)
    case insertStillClip(InsertStillClipArgs)
    case insertTextClip(InsertTextClipArgs)
    case setClipText(SetClipTextArgs)
    case setClipColorCurves(SetClipColorCurvesArgs)
    case setClipMaskKeyframes(SetClipMaskKeyframesArgs)
    case setClipSecondaryGrade(SetClipSecondaryGradeArgs)
    case setClipEffects(SetClipEffectsArgs)

    /// Names accepted by `make(tool:arguments:)`. Kept next to the dispatch so a
    /// new case cannot be forgotten in the LLM-facing catalog.
    public static let knownTools: Set<String> = [
        "get_timeline",
        "insert_clip",
        "overwrite_clip",
        "ripple_delete",
        "trim_clip",
        "split_clip",
        "slide_clip",
        "slip_clip",
        "add_marker",
        "remove_marker",
        "add_track",
        "remove_track",
        "update_track",
        "set_clip_transform",
        "set_clip_blend_mode",
        "set_clip_transition",
        "set_clip_speed",
        "set_clip_animation",
        "set_clip_audio",
        "set_clip_color",
        "set_clip_lut",
        "set_clip_chroma_key",
        "set_clip_masks",
        "insert_still_clip",
        "insert_text_clip",
        "set_clip_text",
        "set_clip_color_curves",
        "set_clip_mask_keyframes",
        "set_clip_secondary_grade"
        , "set_clip_effects"
    ]

    public static func make(tool: String, arguments: JSONValue) throws -> ToolInvocation {
        if let invocation = try placementTool(tool, arguments) {
            return invocation
        }
        if let invocation = try clipTool(tool, arguments) {
            return invocation
        }
        if let invocation = try lookTool(tool, arguments) {
            return invocation
        }
        if let invocation = try gradeTool(tool, arguments) {
            return invocation
        }
        if let invocation = try stillTool(tool, arguments) {
            return invocation
        }
        if let invocation = try markerTool(tool, arguments) {
            return invocation
        }
        if let invocation = try trackTool(tool, arguments) {
            return invocation
        }
        throw ToolError(.invalidArgument, "Unknown tool: \(tool)")
    }

    private static func placementTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "get_timeline":
            return .getTimeline(try decode(GetTimelineArgs.self, from: arguments))
        case "insert_clip":
            return .insertClip(try decode(InsertClipArgs.self, from: arguments))
        case "overwrite_clip":
            return .overwriteClip(try decode(OverwriteClipArgs.self, from: arguments))
        case "ripple_delete":
            return .rippleDelete(try decode(RippleDeleteArgs.self, from: arguments))
        default:
            return nil
        }
    }

    private static func clipTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "trim_clip":
            return .trimClip(try decode(TrimClipArgs.self, from: arguments))
        case "split_clip":
            return .splitClip(try decode(SplitClipArgs.self, from: arguments))
        case "slide_clip":
            return .slideClip(try decode(SlideClipArgs.self, from: arguments))
        case "slip_clip":
            return .slipClip(try decode(SlipClipArgs.self, from: arguments))
        default:
            return nil
        }
    }

    private static func lookTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "set_clip_transform":
            return .setClipTransform(
                try decode(SetClipTransformArgs.self, from: arguments)
            )
        case "set_clip_blend_mode":
            return .setClipBlendMode(
                try decode(SetClipBlendModeArgs.self, from: arguments)
            )
        case "set_clip_transition":
            return .setClipTransition(
                try decode(SetClipTransitionArgs.self, from: arguments)
            )
        case "set_clip_speed":
            return .setClipSpeed(
                try decode(SetClipSpeedArgs.self, from: arguments)
            )
        default:
            return nil
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func gradeTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "set_clip_animation":
            return .setClipAnimation(
                try decode(SetClipAnimationArgs.self, from: arguments)
            )
        case "set_clip_audio":
            return .setClipAudio(
                try decode(SetClipAudioArgs.self, from: arguments)
            )
        case "set_clip_color":
            return .setClipColor(
                try decode(SetClipColorArgs.self, from: arguments)
            )
        case "set_clip_lut":
            return .setClipLUT(
                try decode(SetClipLUTArgs.self, from: arguments)
            )
        case "set_clip_chroma_key":
            return .setClipChromaKey(
                try decode(SetClipChromaKeyArgs.self, from: arguments)
            )
        case "set_clip_masks":
            return .setClipMasks(
                try decode(SetClipMasksArgs.self, from: arguments)
            )
        case "set_clip_color_curves":
            return .setClipColorCurves(
                try decode(SetClipColorCurvesArgs.self, from: arguments)
            )
        case "set_clip_mask_keyframes":
            return .setClipMaskKeyframes(
                try decode(SetClipMaskKeyframesArgs.self, from: arguments)
            )
        case "set_clip_secondary_grade":
            return .setClipSecondaryGrade(
                try decode(SetClipSecondaryGradeArgs.self, from: arguments)
            )
        case "set_clip_effects":
            return .setClipEffects(
                try decode(SetClipEffectsArgs.self, from: arguments)
            )
        default:
            return nil
        }
    }

    private static func stillTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "insert_still_clip":
            return .insertStillClip(
                try decode(InsertStillClipArgs.self, from: arguments)
            )
        case "insert_text_clip":
            return .insertTextClip(
                try decode(InsertTextClipArgs.self, from: arguments)
            )
        case "set_clip_text":
            return .setClipText(
                try decode(SetClipTextArgs.self, from: arguments)
            )
        default:
            return nil
        }
    }

    private static func markerTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "add_marker":
            return .addMarker(try decode(AddMarkerArgs.self, from: arguments))
        case "remove_marker":
            return .removeMarker(try decode(RemoveMarkerArgs.self, from: arguments))
        default:
            return nil
        }
    }

    private static func trackTool(
        _ tool: String,
        _ arguments: JSONValue
    ) throws -> ToolInvocation? {
        switch tool {
        case "add_track":
            return .addTrack(try decode(AddTrackArgs.self, from: arguments))
        case "remove_track":
            return .removeTrack(try decode(RemoveTrackArgs.self, from: arguments))
        case "update_track":
            return .updateTrack(try decode(UpdateTrackArgs.self, from: arguments))
        default:
            return nil
        }
    }

    private static func decode<T: Decodable>(
        _ type: T.Type,
        from value: JSONValue
    ) throws -> T {
        let data = try JSONEncoder().encode(value)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw ToolError(.invalidArgument, "Invalid arguments: \(error)")
        }
    }
}

/// Envelope for one tool call: tool name, typed arguments, and the version the
/// caller expects.
public struct ToolCall: Sendable {
    public let invocation: ToolInvocation
    public let expectedTimelineVersion: Int

    public init(
        invocation: ToolInvocation,
        expectedTimelineVersion: Int
    ) {
        self.invocation = invocation
        self.expectedTimelineVersion = expectedTimelineVersion
    }

    private enum CodingKeys: String, CodingKey {
        case tool
        case arguments
        case expectedTimelineVersion = "expected_timeline_version"
    }
}

extension ToolCall: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tool = try container.decode(String.self, forKey: .tool)
        let arguments = try container.decode(JSONValue.self, forKey: .arguments)
        self.invocation = try ToolInvocation.make(tool: tool, arguments: arguments)
        self.expectedTimelineVersion = try container.decode(
            Int.self,
            forKey: .expectedTimelineVersion
        )
    }
}

/// Multi-call transaction. All calls apply atomically; any failure leaves the
/// document untouched.
public struct ToolPlan: Sendable {
    public let planID: UUID
    public let expectedTimelineVersion: Int
    public let invocations: [ToolInvocation]

    public init(
        planID: UUID,
        expectedTimelineVersion: Int,
        invocations: [ToolInvocation]
    ) {
        self.planID = planID
        self.expectedTimelineVersion = expectedTimelineVersion
        self.invocations = invocations
    }
}

extension ToolPlan: Decodable {
    private enum CodingKeys: String, CodingKey {
        case planID = "plan_id"
        case expectedTimelineVersion = "expected_timeline_version"
        case calls
    }

    private struct Call: Decodable {
        let tool: String
        let arguments: JSONValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.planID = try container.decode(UUID.self, forKey: .planID)
        self.expectedTimelineVersion = try container.decode(
            Int.self,
            forKey: .expectedTimelineVersion
        )
        let calls = try container.decode([Call].self, forKey: .calls)
        self.invocations = try calls.map { call in
            try ToolInvocation.make(tool: call.tool, arguments: call.arguments)
        }
    }
}
// swiftlint:enable type_body_length
