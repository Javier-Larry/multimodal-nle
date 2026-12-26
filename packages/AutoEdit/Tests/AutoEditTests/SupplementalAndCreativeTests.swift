import AVFoundation
import CoreGraphics
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

private func tempDirectory(_ label: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(label)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
        at: url,
        withIntermediateDirectories: true
    )
    return url
}

private func frameBytes(_ spec: SupplementalClipSpec, frame: Int) throws -> [UInt8] {
    let width = spec.width
    let height = spec.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let space = CGColorSpaceCreateDeviceRGB()
    try bytes.withUnsafeMutableBytes { raw in
        guard let context = CGContext(
            data: raw.baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        SupplementalClipFrameRenderer.draw(
            spec,
            frame: frame,
            frameCount: spec.frameCount,
            context: context
        )
    }
    return bytes
}

@Suite("Supplemental clip renderer")
struct SupplementalClipRendererTests {
    @Test("frame drawing is deterministic and animated")
    func deterministicFrames() throws {
        let spec = try SupplementalClipSpec(
            kind: .titleCard,
            title: "标题测试",
            subtitle: "副标题",
            duration: try RationalTime(num: 2, den: 1),
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 10, den: 1),
            seed: 7
        )
        let first = try frameBytes(spec, frame: 0)
        let again = try frameBytes(spec, frame: 0)
        let later = try frameBytes(spec, frame: 15)
        #expect(first == again)
        #expect(first != later)
        #expect(first.contains { $0 != 0 })
    }

    @Test("renders a real H.264 clip with the requested geometry and duration")
    func rendersVideo() async throws {
        let directory = try tempDirectory("supplemental")
        defer { try? FileManager.default.removeItem(at: directory) }
        let spec = try SupplementalClipSpec(
            kind: .gradientLoop,
            title: "",
            duration: try RationalTime(num: 1, den: 1),
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 10, den: 1),
            seed: 3
        )
        let url = directory.appendingPathComponent("loop.mov")
        let output = try await SupplementalClipRenderer().render(spec, to: url)
        #expect(output == url)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
        let size = try await tracks[0].load(.naturalSize)
        #expect(Int(size.width) == 320)
        #expect(Int(size.height) == 180)
        let duration = try await asset.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 1.0) < 0.15)
    }

    @Test("validates spec bounds")
    func validatesSpec() throws {
        #expect(throws: SupplementalClipError.invalidSpec) {
            _ = try SupplementalClipSpec(
                kind: .titleCard,
                title: "x",
                duration: .zero
            )
        }
        #expect(throws: SupplementalClipError.invalidSpec) {
            _ = try SupplementalClipSpec(
                kind: .titleCard,
                title: "x",
                duration: try RationalTime(num: 1, den: 1),
                width: 321
            )
        }
        #expect(throws: SupplementalClipError.invalidSpec) {
            _ = try SupplementalClipSpec(
                kind: .titleCard,
                title: String(repeating: "a", count: 81),
                duration: try RationalTime(num: 1, den: 1)
            )
        }
    }
}

@Suite("Creative director")
struct CreativeDirectorTests {
    private func makeRequest(
        topic: String = "城市夜跑",
        duration: Double = 8,
        maxConcepts: Int = 6
    ) throws -> CreativeRequest {
        try CreativeRequest(
            topic: topic,
            targetDuration: try RationalTime(num: Int64(duration), den: 1),
            style: .energetic,
            pacing: .moderate,
            maxConcepts: maxConcepts,
            seed: 9
        )
    }

    private func makeCatalog(directory: URL) async throws -> MediaCatalog {
        let renderer = SupplementalClipRenderer()
        var assets: [MediaAsset] = []
        for index in 0..<3 {
            let url = directory.appendingPathComponent("source-\(index).mov")
            let spec = try SupplementalClipSpec(
                kind: .gradientLoop,
                title: "",
                duration: try RationalTime(num: 6, den: 1),
                width: 320,
                height: 180,
                frameRate: try RationalTime(num: 5, den: 1),
                seed: UInt64(index + 1)
            )
            _ = try await renderer.render(spec, to: url)
            assets.append(
                MediaAsset(
                    url: url,
                    duration: try RationalTime(num: 6, den: 1),
                    kind: .video
                )
            )
        }
        return try MediaCatalog(assets: assets)
    }

    @Test("invents distinct scored concepts covering every archetype")
    func conceptGeneration() throws {
        let catalog = try MediaCatalog(assets: [])
        let request = try makeRequest()
        let director = CreativeDirector()
        let concepts = try director.concepts(request: request, catalog: catalog)
        #expect(concepts.count == 6)
        #expect(Set(concepts.map(\.archetype)).count == 6)
        #expect(concepts.allSatisfy { $0.hookLine.contains("城市夜跑") })
        #expect(concepts.allSatisfy { !$0.logline.isEmpty })
        #expect(concepts.allSatisfy { concept in
            concept.beats.reduce(RationalTime.zero) { total, beat in
                (try? total + beat.duration) ?? total
            } == request.targetDuration
        })
        #expect(concepts.allSatisfy { concept in
            concept.beats.allSatisfy { beat in
                beat.assetID != nil || beat.generatedClip != nil
            }
        })
        let scores = concepts.map(\.score.overall)
        #expect(scores == scores.sorted(by: >))
        // With no footage every beat is filled by a code-drawn clip.
        #expect(concepts.allSatisfy { $0.score.generatedRatio == 1.0 })
        #expect(concepts.allSatisfy { concept in
            concept.blueprint?.template == concept.archetype.rawValue
                && concept.blueprint?.slots.count == concept.beats.count
        })
        let again = try director.concepts(request: request, catalog: catalog)
        #expect(again == concepts)
    }

    @Test("compiles the chosen concept with generated clips and music")
    func compileConcept() async throws {
        let directory = try tempDirectory("creative")
        defer { try? FileManager.default.removeItem(at: directory) }
        let catalog = try await makeCatalog(directory: directory)
        let request = try makeRequest(duration: 4)
        let director = CreativeDirector()
        let concepts = try director.concepts(request: request, catalog: catalog)
        let concept = try #require(
            concepts.first { $0.archetype == .problemSolution }
        )
        let output = directory.appendingPathComponent("clips")
        let result = try await director.compile(
            concept: concept,
            request: request,
            catalog: catalog,
            outputDirectory: output
        )
        #expect(result.renderedClipURLs.count == 1)
        #expect(FileManager.default.fileExists(atPath: result.renderedClipURLs[0].path))
        let sequence = try #require(
            result.project.sequences.first(where: { $0.id == result.sequenceID })
        )
        let videoClips = sequence.tracks.first?.clips ?? []
        #expect(videoClips.count == concept.beats.count)
        #expect(videoClips.last?.destRange.end == request.targetDuration)
        #expect(result.assetURLs.count == catalog.assets.count + 1)
        #expect(result.concept.blueprint != nil)
        #expect(result.score.evaluatorVersion == EditScore.evaluatorVersion)
        #expect(result.score.blueprintFit != nil)
        #expect(result.findings == StructuralEvaluator.findings(
            sequence: sequence,
            aspectRatio: 16.0 / 9.0,
            frameRate: request.frameRate,
            blueprint: result.concept.blueprint
        ))
        let generated = try #require(
            videoClips.first { result.renderedClipURLs.map(\.path).contains(
                result.assetURLs[$0.assetID]?.path ?? ""
            ) }
        )
        #expect(generated.sourceKind == .video)
    }

    @Test("request and spec validation reject bad input")
    func validatesRequest() throws {
        #expect(throws: CreativeBriefError.self) {
            _ = try CreativeRequest(
                topic: "   ",
                targetDuration: try RationalTime(num: 5, den: 1)
            )
        }
        #expect(throws: CreativeBriefError.self) {
            _ = try CreativeRequest(
                topic: "x",
                targetDuration: .zero
            )
        }
    }
}
