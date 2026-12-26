// swiftlint:disable function_body_length type_body_length large_tuple
import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Music structure and blueprint scoring")
struct MusicStructureBlueprintTests {
    private func time(_ seconds: Double) throws -> RationalTime {
        try RationalTime(num: Int64((seconds * 1000).rounded()), den: 1000)
    }

    private func makeMontage(durations: [Double], distinctAssets: Bool = false) throws -> Sequence {
        var clips: [Clip] = []
        var cursor = 0.0
        let shared = AssetID()
        for duration in durations {
            let clip = try Clip(
                assetID: distinctAssets ? AssetID() : shared,
                sourceRange: try TimeRange(start: time(0), end: time(duration)),
                destRange: try TimeRange(start: time(cursor), end: time(cursor + duration))
            )
            clips.append(clip)
            cursor += duration
        }
        return try Sequence(
            name: "Montage",
            tracks: [try Track(kind: .video, clips: clips)]
        )
    }

    private func makeStructure(
        sections: [(MusicSection.Label, Double, Double, Double, Double)],
        boundaries: [Double] = [],
        confidence: Double = 0.9
    ) throws -> MusicStructure {
        let sections = try sections.map { label, start, end, energy, conf in
            try MusicSection(
                label: label,
                start: time(start),
                end: time(end),
                energy: energy,
                confidence: conf
            )
        }
        let fallback = try time(8)
        let total = sections.last?.end ?? fallback
        return try MusicStructure(
            bpm: 120,
            beatPeriod: time(0.5),
            duration: total,
            sections: sections,
            phraseBoundaries: try boundaries.map(time),
            confidence: confidence
        )
    }

    private func context(
        music: MusicStructure? = nil,
        blueprint: EditBlueprint? = nil
    ) throws -> EditScoreContext {
        EditScoreContext(
            style: .energetic,
            pacing: .fastCut,
            frameRate: try RationalTime(num: 24, den: 1),
            beats: nil,
            musicStructure: music,
            blueprint: blueprint
        )
    }

    @Test("music section rejects invalid ranges, overlap and out-of-bounds")
    func sectionValidation() throws {
        #expect(throws: MusicStructureError.self) {
            _ = try MusicSection(
                label: .intro,
                start: try time(1),
                end: try time(1),
                energy: 0.5,
                confidence: 0.5
            )
        }
        #expect(throws: MusicStructureError.self) {
            _ = try MusicSection(
                label: .intro,
                start: try time(0),
                end: try time(1),
                energy: 1.5,
                confidence: 0.5
            )
        }
        let sections = [
            try MusicSection(
                label: .intro,
                start: try time(0),
                end: try time(2),
                energy: 0.2,
                confidence: 0.8
            ),
            try MusicSection(
                label: .peak,
                start: try time(1.5),
                end: try time(3),
                energy: 0.9,
                confidence: 0.8
            )
        ]
        #expect(throws: MusicStructureError.self) {
            _ = try MusicStructure(
                bpm: 120,
                beatPeriod: try time(0.5),
                duration: try time(4),
                sections: sections
            )
        }
        #expect(throws: MusicStructureError.self) {
            _ = try MusicStructure(
                bpm: 120,
                beatPeriod: try time(0.5),
                duration: try time(4),
                sections: [sections[0]],
                phraseBoundaries: [try time(3), try time(2)]
            )
        }
        #expect(throws: MusicStructureError.self) {
            _ = try MusicStructure(
                bpm: 0,
                beatPeriod: try time(0.5),
                duration: try time(4),
                sections: [sections[0]]
            )
        }
        #expect(throws: MusicStructureError.self) {
            _ = try MusicStructure(
                bpm: 120,
                beatPeriod: try time(0.5),
                duration: try time(4),
                sections: [],
                confidence: 0.5
            )
        }
    }

    @Test("music structure round-trips through JSON with snake_case keys")
    func structureCodable() throws {
        let structure = try makeStructure(
            sections: [
                (.intro, 0, 2, 0.2, 0.8),
                (.peak, 2, 6, 0.9, 0.85),
                (.outro, 6, 8, 0.3, 0.7)
            ],
            boundaries: [4]
        )
        let data = try JSONEncoder().encode(structure)
        let json = String(bytes: data, encoding: .utf8) ?? ""
        #expect(json.contains("\"beat_period\""))
        #expect(json.contains("\"phrase_boundaries\""))
        let restored = try JSONDecoder().decode(MusicStructure.self, from: data)
        #expect(restored == structure)
        #expect(structure.label(atSeconds: 3) == .peak)
        #expect(abs(structure.energy(atSeconds: 3) - 0.9) < 0.001)
        #expect(structure.alignmentBoundaries.count == 3)
    }

    @Test("cuts on music section and phrase boundaries align; off-grid cuts do not")
    func sectionAlignment() throws {
        let structure = try makeStructure(
            sections: [
                (.intro, 0, 2, 0.2, 0.9),
                (.peak, 2, 6, 0.9, 0.9),
                (.outro, 6, 8, 0.3, 0.9)
            ],
            boundaries: [4]
        )
        let onGrid = try makeMontage(durations: [2, 2, 2, 2])
        let aligned = StructuralEvaluator.evaluate(
            sequence: onGrid,
            context: try context(music: structure)
        )
        let alignment = try #require(aligned.musicSectionAlignment)
        #expect(abs(alignment - 1) < 0.001)
        #expect(aligned.energyDensityFit != nil)

        let offGrid = try makeMontage(durations: [0.73, 0.73, 0.73, 0.73])
        let misaligned = StructuralEvaluator.evaluate(
            sequence: offGrid,
            context: try context(music: structure)
        )
        #expect(try #require(misaligned.musicSectionAlignment) < 0.001)

        let plain = StructuralEvaluator.evaluate(
            sequence: onGrid,
            context: try context()
        )
        #expect(plain.musicSectionAlignment == nil)
        #expect(plain.energyDensityFit == nil)
    }

    @Test("energy density fit rewards short shots in high-energy sections")
    func energyDensity() throws {
        let structure = try makeStructure(
            sections: [
                (.lowEnergy, 0, 4, 0.1, 0.9),
                (.peak, 4, 8, 1.0, 0.9)
            ]
        )
        let matched = try makeMontage(durations: [2, 2, 0.5, 0.5, 0.5, 0.5, 1, 1])
        let mismatched = try makeMontage(durations: Array(repeating: 0.8, count: 10))
        let matchedScore = StructuralEvaluator.evaluate(
            sequence: matched,
            context: try context(music: structure)
        )
        let mismatchedScore = StructuralEvaluator.evaluate(
            sequence: mismatched,
            context: try context(music: structure)
        )
        let good = try #require(matchedScore.energyDensityFit)
        let bad = try #require(mismatchedScore.energyDensityFit)
        #expect(good > bad)
    }

    @Test("music gates apply only when the metric is present")
    func musicGates() throws {
        let noMusic = try makeMontage(durations: [1, 1, 1, 1])
        let score = StructuralEvaluator.evaluate(
            sequence: noMusic,
            context: try context()
        )
        let gates = EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0,
            requireBeatAlignment: false,
            minimumMusicSectionAlignment: 0.9,
            minimumEnergyDensityFit: 0.9
        )
        #expect(gates.failures(for: score).isEmpty)
        #expect(score.musicSectionAlignment == nil)
    }

    @Test("blueprint conformance flags missing slots, repeats and short slots")
    func blueprintFindings() throws {
        let blueprint = try EditBlueprint(
            name: "Review",
            template: "review",
            targetDurationSeconds: 4,
            durationToleranceSeconds: 0.2,
            slots: [
                try BlueprintSlot(id: "intro", role: "intro", minimumSeconds: 0.5, anchor: .opening),
                try BlueprintSlot(id: "detail", role: "detail", minimumSeconds: 1.5),
                try BlueprintSlot(id: "closing", role: "closing", anchor: .closing)
            ]
        )
        let good = try makeMontage(durations: [1, 2, 1], distinctAssets: true)
        let goodScore = StructuralEvaluator.evaluate(
            sequence: good,
            context: try context(blueprint: blueprint)
        )
        #expect(try #require(goodScore.blueprintFit) == 1)
        let goodFindings = StructuralEvaluator.findings(sequence: good, blueprint: blueprint)
        #expect(goodFindings.isEmpty)

        let repeated = try makeMontage(durations: [1, 1, 2])
        let repeatedScore = StructuralEvaluator.evaluate(
            sequence: repeated,
            context: try context(blueprint: blueprint)
        )
        let repeatedFindings = StructuralEvaluator.findings(sequence: repeated, blueprint: blueprint)
        #expect(repeatedFindings.contains { $0.code == EditFinding.Code.adjacentRepeat })
        #expect(repeatedFindings.contains { $0.code == EditFinding.Code.blueprintDuration })
        #expect(try #require(repeatedScore.blueprintFit) < 1)

        let tooShort = try makeMontage(durations: [0.5, 0.5], distinctAssets: true)
        let missingFindings = StructuralEvaluator.findings(sequence: tooShort, blueprint: blueprint)
        #expect(missingFindings.contains { $0.code == EditFinding.Code.blueprintMissingSlot })
    }

    @Test("blueprint conformance passes with no slots matched in a clean single-slot cut")
    func blueprintRoundTrip() throws {
        let blueprint = try EditBlueprint(
            name: "Single",
            slots: [try BlueprintSlot(id: "only", role: "shot", anchor: .opening)]
        )
        let data = try JSONEncoder().encode(blueprint)
        let json = String(bytes: data, encoding: .utf8) ?? ""
        #expect(json.contains("\"target_duration_seconds\"") == false)
        #expect(json.contains("\"slots\""))
        let restored = try JSONDecoder().decode(EditBlueprint.self, from: data)
        #expect(restored == blueprint)

        let sequence = try makeMontage(durations: [2], distinctAssets: true)
        let result = StructuralEvaluator.blueprintConformance(
            blueprint: blueprint,
            shots: StructuralEvaluator.blueprintShots(sequence: sequence),
            totalDurationSeconds: 2
        )
        #expect(result.findings.isEmpty)
        #expect(result.fit == 1)
    }

    @Test("legacy v2 score JSON still decodes with nil music/blueprint fields")
    func legacyScoreDecodes() throws {
        let legacy = """
        {
          "evaluator_version": 2,
          "technical_pass": true,
          "technical_issues": [],
          "beat_alignment": 0.9,
          "pacing_fit": 0.8,
          "duration_variation": 0.1,
          "transition_density": 0.0,
          "shot_count": 3,
          "shot_durations": [],
          "mean_shot_duration": null,
          "jump_cuts": 0,
          "text_issues": [],
          "hook_seconds": 1.0
        }
        """
        let score = try JSONDecoder().decode(EditScore.self, from: Data(legacy.utf8))
        #expect(score.technicalPass)
        #expect(score.musicSectionAlignment == nil)
        #expect(score.energyDensityFit == nil)
        #expect(score.blueprintFit == nil)
        #expect(EditScore.evaluatorVersion == 3)
    }
}

// swiftlint:enable function_body_length type_body_length large_tuple
