// swiftlint:disable function_body_length
import AVFoundation
import AutoEdit
import EditTools
import Foundation
import TimelineCore

extension MediaToolEngine {
    func generateSupplementalClip(
        _ args: GenerateClipArgs
    ) async throws -> (Project, JSONValue) {
        guard let kind = SupplementalClipKind(rawValue: args.kind) else {
            throw ToolError(.invalidArgument, "unknown clip kind: \(args.kind)")
        }
        guard let duration = EditTime.time(seconds: args.durationSeconds, denominator: 1000),
              duration > .zero
        else {
            throw ToolError(.invalidArgument, "duration_seconds must be positive")
        }
        let spec: SupplementalClipSpec
        do {
            spec = try SupplementalClipSpec(
                kind: kind,
                title: args.title,
                subtitle: args.subtitle,
                duration: duration,
                width: args.width ?? 1280,
                height: args.height ?? 720,
                primary: args.primary ?? .midnight,
                secondary: .indigo,
                accent: args.accent ?? .sun,
                seed: args.seed ?? 1
            )
        } catch {
            throw ToolError(.invalidArgument, "invalid clip spec: \(error)")
        }
        let output = args.outputPath.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("supplemental-\(UUID().uuidString).mov")
        do {
            let url = try await SupplementalClipRenderer().render(spec, to: output)
            return (
                project,
                .object([
                    "path": .string(url.path),
                    "kind": .string(kind.rawValue),
                    "duration_seconds": .number(args.durationSeconds),
                    "frame_count": .integer(Int64(spec.frameCount))
                ])
            )
        } catch {
            throw ToolError(.internalError, "clip render failed: \(error)")
        }
    }

    func planCreativeEdit(
        _ args: CreativePlanArgs
    ) async throws -> (Project, JSONValue) {
        let request = try makeCreativeRequest(args: args)
        let catalog = try await makeCatalog()
        do {
            let concepts = try CreativeDirector().concepts(request: request, catalog: catalog)
            return (project, .object(["concepts": conceptPayloads(concepts)]))
        } catch {
            throw ToolError(.invalidArgument, "creative planning failed: \(error)")
        }
    }

    mutating func applyCreativeEdit(
        _ args: CreativeApplyArgs
    ) async throws -> (Project, JSONValue) {
        let request = try makeCreativeRequest(args: args)
        let catalog = try await makeCatalog()
        let director = CreativeDirector()
        let concepts: [CreativeConcept]
        do {
            concepts = try director.concepts(request: request, catalog: catalog)
        } catch {
            throw ToolError(.invalidArgument, "creative planning failed: \(error)")
        }
        guard !concepts.isEmpty else {
            throw ToolError(.invariantViolation, "no concepts were generated")
        }
        let selected: CreativeConcept
        if let selector = args.concept {
            if let index = Int(selector), concepts.indices.contains(index) {
                selected = concepts[index]
            } else if let match = concepts.first(where: {
                $0.slug == selector || $0.archetype.rawValue == selector
            }) {
                selected = match
            } else {
                throw ToolError(.invalidArgument, "unknown concept: \(selector)")
            }
        } else {
            selected = concepts[0]
        }
        let directory = args.outputDirectory.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("nle-creative-tool-\(UUID().uuidString)")
        let compiled: CreativeCompileResult
        do {
            compiled = try await director.compile(
                concept: selected,
                request: request,
                catalog: catalog,
                outputDirectory: directory
            )
        } catch {
            throw ToolError(.internalError, "creative compile failed: \(error)")
        }
        let updated: Project
        do {
            updated = try Project(
                frameRate: project.frameRate,
                sequences: project.sequences + compiled.project.sequences
            )
        } catch {
            throw ToolError(.invariantViolation, "timeline invalid: \(error)")
        }
        var newAssets: [AssetID: URL] = [:]
        for (id, url) in compiled.assetURLs where assets[id] == nil {
            newAssets[id] = url
        }
        pendingAssets = newAssets
        return (
            updated,
            .object([
                "sequence_id": .string(compiled.sequenceID.description),
                "slug": .string(selected.slug),
                "title": .string(selected.title),
                "hook_line": .string(selected.hookLine),
                "logline": .string(selected.logline),
                "score": .number(selected.score.overall),
                "beat_count": .integer(Int64(selected.beats.count)),
                "generated_clips": .array(compiled.renderedClipURLs.map { .string($0.path) }),
                "concepts": conceptPayloads(concepts)
            ])
        )
    }

    func makeCreativeRequest(args: CreativePlanArgs) throws -> CreativeRequest {
        guard let duration = EditTime.time(
            seconds: args.durationSeconds,
            denominator: 1000
        ), duration > .zero else {
            throw ToolError(.invalidArgument, "duration_seconds must be positive")
        }
        guard let request = try? CreativeRequest(
            topic: args.topic,
            tone: args.tone ?? "真诚、有节奏感",
            targetDuration: duration,
            style: EditStyle(rawValue: args.style ?? "vlog") ?? .vlog,
            pacing: EditPacing(rawValue: args.pacing ?? "moderate") ?? .moderate,
            platform: .horizontal16x9,
            musicAssetID: args.musicAssetID,
            maxConcepts: args.maxConcepts ?? 6,
            seed: args.seed ?? 42,
            frameRate: project.frameRate
        ) else {
            throw ToolError(.invalidArgument, "invalid creative request")
        }
        return request
    }

    func makeCreativeRequest(args: CreativeApplyArgs) throws -> CreativeRequest {
        try makeCreativeRequest(
            args: CreativePlanArgs(
                topic: args.topic,
                durationSeconds: args.durationSeconds,
                tone: args.tone,
                style: args.style,
                pacing: args.pacing,
                seed: args.seed,
                maxConcepts: args.maxConcepts,
                musicAssetID: args.musicAssetID
            )
        )
    }

    func conceptPayloads(_ concepts: [CreativeConcept]) -> JSONValue {
        .array(concepts.map { concept in
            .object([
                "slug": .string(concept.slug),
                "archetype": .string(concept.archetype.rawValue),
                "display_name": .string(concept.archetype.displayName),
                "title": .string(concept.title),
                "logline": .string(concept.logline),
                "hook_line": .string(concept.hookLine),
                "call_to_action": .string(concept.callToAction),
                "music_mood": .string(concept.musicMood),
                "caption_style": .string(concept.captionStyle),
                "overall": .number(concept.score.overall),
                "generated_ratio": .number(concept.score.generatedRatio),
                "beats": .array(concept.beats.map { beat in
                    .object([
                        "role": .string(beat.role.rawValue),
                        "duration_seconds": .number(
                            Double(beat.duration.num) / Double(beat.duration.den)
                        ),
                        "generated_kind": beat.generatedClip.map {
                            .string($0.kind.rawValue)
                        } ?? .null,
                        "text_overlay": beat.textOverlay.map { .string($0) } ?? .null,
                        "edit_note": .string(beat.editNote)
                    ])
                })
            ])
        })
    }

    func makeCatalog() async throws -> MediaCatalog {
        var media: [MediaAsset] = []
        for (id, url) in assets {
            if MediaAsset.isImageURL(url) {
                guard let duration = try? RationalTime(num: 30, den: 1) else { continue }
                media.append(MediaAsset(id: id, url: url, duration: duration, kind: .image))
                continue
            }
            let avAsset = AVURLAsset(url: url)
            guard let cmDuration = try? await avAsset.load(.duration) else { continue }
            let seconds = CMTimeGetSeconds(cmDuration)
            guard seconds.isFinite, seconds > 0,
                  let duration = EditTime.time(seconds: seconds, denominator: 600)
            else {
                continue
            }
            let ext = url.pathExtension.lowercased()
            let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "flac", "aiff", "aif"]
            let kind: MediaAssetKind = audioExtensions.contains(ext) ? .audio : .video
            media.append(MediaAsset(id: id, url: url, duration: duration, kind: kind))
        }
        do {
            return try MediaCatalog(assets: media)
        } catch {
            throw ToolError(.invalidArgument, "catalog failed: \(error)")
        }
    }
}

// swiftlint:enable function_body_length
