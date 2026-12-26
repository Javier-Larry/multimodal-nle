// swiftlint:disable function_body_length
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

struct Generate3DTextArgs: Codable {
    let text: String
    let style: String?
    let durationSeconds: Double
    let width: Int?
    let height: Int?
    let fps: Double?
    let material: String?
    let cameraMove: String?
    let extrusionDepth: Double?
    let chamferRadius: Double?
    let glowIntensity: Double?
    let accent: String?
    let backgroundColor: String?
    let transparentBackground: Bool?
    let fontName: String?
    let outputPath: String?

    private enum CodingKeys: String, CodingKey {
        case text
        case style
        case durationSeconds = "duration_seconds"
        case width
        case height
        case fps
        case material
        case cameraMove = "camera_move"
        case extrusionDepth = "extrusion_depth"
        case chamferRadius = "chamfer_radius"
        case glowIntensity = "glow_intensity"
        case accent
        case backgroundColor = "background_color"
        case transparentBackground = "transparent_background"
        case fontName = "font_name"
        case outputPath = "output_path"
    }
}

struct Apply3DTextArgs: Codable {
    let text: String
    let style: String?
    let durationSeconds: Double
    let width: Int?
    let height: Int?
    let fps: Double?
    let material: String?
    let cameraMove: String?
    let extrusionDepth: Double?
    let chamferRadius: Double?
    let glowIntensity: Double?
    let accent: String?
    let backgroundColor: String?
    let transparentBackground: Bool?
    let fontName: String?
    let outputPath: String?
    let sequenceID: SequenceID?
    let startSeconds: Double?

    private enum CodingKeys: String, CodingKey {
        case text
        case style
        case durationSeconds = "duration_seconds"
        case width
        case height
        case fps
        case material
        case cameraMove = "camera_move"
        case extrusionDepth = "extrusion_depth"
        case chamferRadius = "chamfer_radius"
        case glowIntensity = "glow_intensity"
        case accent
        case backgroundColor = "background_color"
        case transparentBackground = "transparent_background"
        case fontName = "font_name"
        case outputPath = "output_path"
        case sequenceID = "sequence_id"
        case startSeconds = "start_seconds"
    }
}

private struct Text3DOptions {
    let text: String
    let style: String?
    let durationSeconds: Double
    let width: Int?
    let height: Int?
    let fps: Double?
    let material: String?
    let cameraMove: String?
    let extrusionDepth: Double?
    let chamferRadius: Double?
    let glowIntensity: Double?
    let accent: String?
    let backgroundColor: String?
    let transparentBackground: Bool?
    let fontName: String?
    let outputPath: String?
}

private extension Generate3DTextArgs {
    var options: Text3DOptions {
        Text3DOptions(
            text: text,
            style: style,
            durationSeconds: durationSeconds,
            width: width,
            height: height,
            fps: fps,
            material: material,
            cameraMove: cameraMove,
            extrusionDepth: extrusionDepth,
            chamferRadius: chamferRadius,
            glowIntensity: glowIntensity,
            accent: accent,
            backgroundColor: backgroundColor,
            transparentBackground: transparentBackground,
            fontName: fontName,
            outputPath: outputPath
        )
    }
}

private extension Apply3DTextArgs {
    var options: Text3DOptions {
        Text3DOptions(
            text: text,
            style: style,
            durationSeconds: durationSeconds,
            width: width,
            height: height,
            fps: fps,
            material: material,
            cameraMove: cameraMove,
            extrusionDepth: extrusionDepth,
            chamferRadius: chamferRadius,
            glowIntensity: glowIntensity,
            accent: accent,
            backgroundColor: backgroundColor,
            transparentBackground: transparentBackground,
            fontName: fontName,
            outputPath: outputPath
        )
    }
}

extension MediaToolEngine {
    func generate3DText(
        _ args: Generate3DTextArgs
    ) async throws -> (Project, JSONValue) {
        let (direction, url) = try await render3DText(args.options)
        return (project, .object(text3DFields(direction, output: url)))
    }

    mutating func apply3DText(
        _ args: Apply3DTextArgs
    ) async throws -> (Project, JSONValue) {
        let sequence = try selectSequence(args.sequenceID)
        let startSeconds = args.startSeconds ?? 0
        guard startSeconds.isFinite, startSeconds >= 0,
              let start = EditTime.time(seconds: startSeconds, denominator: 1000)
        else {
            throw ToolError(
                .invalidArgument,
                "start_seconds must be a non-negative finite number"
            )
        }
        let (direction, url) = try await render3DText(args.options)
        let assetID = AssetID()
        let clipID = ClipID()
        let updated: Project
        let newTrackID: TrackID
        do {
            let existingTrackIDs = Set(sequence.tracks.map(\.id))
            let withTrack = try project.addingTrack(
                kind: .video,
                name: "3D 标题",
                in: sequence.id
            )
            guard
                let updatedSequence = withTrack.sequences.first(where: { $0.id == sequence.id }),
                let addedTrack = updatedSequence.tracks.first(where: {
                    !existingTrackIDs.contains($0.id)
                })
            else {
                throw ToolError(.invariantViolation, "New 3D title track was not created.")
            }
            newTrackID = addedTrack.id
            let sourceRange = try TimeRange(start: .zero, end: direction.spec.duration)
            updated = try withTrack.insertingClip(
                assetID: assetID,
                sourceRange: sourceRange,
                at: start,
                in: sequence.id,
                track: newTrackID,
                id: clipID
            )
        } catch {
            try? FileManager.default.removeItem(at: url)
            if let toolError = error as? ToolError {
                throw toolError
            }
            throw mapError(error)
        }
        pendingAssets[assetID] = url
        var fields = text3DFields(direction, output: url)
        fields["sequence_id"] = .string(sequence.id.description)
        fields["track_id"] = .string(newTrackID.description)
        fields["clip_id"] = .string(clipID.description)
        fields["asset_id"] = .string(assetID.description)
        fields["start_seconds"] = .number(startSeconds)
        return (updated, .object(fields))
    }

    private func selectSequence(_ id: SequenceID?) throws -> Sequence {
        if let id {
            guard let found = project.sequences.first(where: { $0.id == id }) else {
                throw ToolError(.notFound, "Sequence \(id) not found.")
            }
            return found
        }
        guard let first = project.sequences.first else {
            throw ToolError(.notFound, "Project has no sequence.")
        }
        return first
    }

    private func render3DText(
        _ options: Text3DOptions
    ) async throws -> (Text3DDirection, URL) {
        let request = try makeText3DRequest(options)
        let direction: Text3DDirection
        do {
            direction = try Text3DDirector().direct(request)
        } catch {
            throw ToolError(.invalidArgument, "invalid 3D text spec: \(error)")
        }
        let outputURL = options.outputPath.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("nle-text3d-\(UUID().uuidString).mov")
        do {
            let url = try await Text3DRenderer().render(direction.spec, to: outputURL)
            return (direction, url)
        } catch let error as Text3DError {
            if error == .invalidSpec {
                throw ToolError(.invalidArgument, "invalid 3D text spec (font or text).")
            }
            throw ToolError(.internalError, "3D text render failed: \(error)")
        } catch {
            throw ToolError(.internalError, "3D text render failed: \(error)")
        }
    }

    private func makeText3DRequest(_ options: Text3DOptions) throws -> Text3DRequest {
        let material: Text3DMaterialPreset?
        if let raw = options.material {
            guard let value = Text3DMaterialPreset(rawValue: raw) else {
                throw ToolError(.invalidArgument, "unknown material: \(raw)")
            }
            material = value
        } else {
            material = nil
        }
        let cameraMove: Text3DCameraMove?
        if let raw = options.cameraMove {
            guard let value = Text3DCameraMove(rawValue: raw) else {
                throw ToolError(.invalidArgument, "unknown camera_move: \(raw)")
            }
            cameraMove = value
        } else {
            cameraMove = nil
        }
        let accent: Text3DColor?
        if let raw = options.accent {
            guard let color = Text3DColor(hex: raw) else {
                throw ToolError(.invalidArgument, "accent must be #RRGGBB or #RRGGBBAA")
            }
            accent = color
        } else {
            accent = nil
        }
        let backgroundColor: Text3DColor?
        if let raw = options.backgroundColor {
            guard let color = Text3DColor(hex: raw) else {
                throw ToolError(.invalidArgument, "background_color must be #RRGGBB or #RRGGBBAA")
            }
            backgroundColor = color
        } else {
            backgroundColor = nil
        }
        return Text3DRequest(
            text: options.text,
            style: options.style ?? "科技感",
            durationSeconds: options.durationSeconds,
            width: options.width ?? 1280,
            height: options.height ?? 720,
            fps: options.fps ?? 30,
            transparentBackground: options.transparentBackground ?? true,
            backgroundColor: backgroundColor,
            accent: accent,
            fontName: options.fontName,
            material: material,
            cameraMove: cameraMove,
            extrusionDepth: options.extrusionDepth,
            chamferRadius: options.chamferRadius,
            glowIntensity: options.glowIntensity
        )
    }

    private func text3DFields(
        _ direction: Text3DDirection,
        output url: URL
    ) -> [String: JSONValue] {
        let spec = direction.spec
        let fps = Double(spec.frameRate.num) / Double(spec.frameRate.den)
        let durationSeconds = Double(spec.duration.num) / Double(spec.duration.den)
        return [
            "path": .string(url.path),
            "preset_name": .string(direction.presetName),
            "material": .string(spec.material.rawValue),
            "camera_move": .string(spec.cameraMove.rawValue),
            "matched_keywords": .array(direction.matchedKeywords.map { .string($0) }),
            "summary": .string(direction.summary),
            "duration_seconds": .number(durationSeconds),
            "frame_count": .integer(Int64(spec.frameCount)),
            "width": .integer(Int64(spec.width)),
            "height": .integer(Int64(spec.height)),
            "fps": .number(fps),
            "transparent_background": .bool(spec.transparentBackground),
            "background_color": .string(spec.backgroundColor.hexString),
            "accent": .string(spec.accent.hexString),
            "extrusion_depth": .number(spec.extrusionDepth),
            "chamfer_radius": .number(spec.chamferRadius),
            "glow_intensity": .number(spec.glowIntensity)
        ]
    }
}

// swiftlint:enable function_body_length
