// swiftlint:disable file_length function_body_length function_parameter_count type_body_length cyclomatic_complexity
import EditTools
import Foundation
import TimelineCore

public enum CreativeArchetype: String, CaseIterable, Codable, Hashable, Sendable {
    case problemSolution
    case listCountdown
    case sensoryMontage
    case contrastReview
    case firstPersonStory
    case mythBust

    public var displayName: String {
        switch self {
        case .problemSolution: "痛点-反转-方案"
        case .listCountdown: "数字清单倒计时"
        case .sensoryMontage: "感官蒙太奇"
        case .contrastReview: "对比实测"
        case .firstPersonStory: "第一人称故事"
        case .mythBust: "反常识破题"
        }
    }
}

private extension CreativeArchetype {
    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

public struct CreativeRequest: Codable, Hashable, Sendable {
    public let topic: String
    public let tone: String
    public let targetDuration: RationalTime
    public let style: EditStyle
    public let pacing: EditPacing
    public let platform: EditPlatform
    public let musicAssetID: AssetID?
    public let maxConcepts: Int
    public let seed: UInt64
    public let frameRate: RationalTime

    public init(
        topic: String,
        tone: String = "真诚、有节奏感",
        targetDuration: RationalTime,
        style: EditStyle = .vlog,
        pacing: EditPacing = .moderate,
        platform: EditPlatform = .horizontal16x9,
        musicAssetID: AssetID? = nil,
        maxConcepts: Int = 6,
        seed: UInt64 = 42,
        frameRate: RationalTime = (try? RationalTime(num: 30, den: 1)) ?? .zero
    ) throws(CreativeBriefError) {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else {
            throw .invalid("topic must be 1...200 characters")
        }
        guard targetDuration > .zero, EditTime.seconds(targetDuration) <= 600 else {
            throw .invalid("target_duration must be within 0...600 seconds")
        }
        guard (1...12).contains(maxConcepts) else {
            throw .invalid("max_concepts must be between 1 and 12")
        }
        guard frameRate > .zero else {
            throw .invalid("frame_rate must be positive")
        }
        self.topic = trimmed
        self.tone = tone
        self.targetDuration = targetDuration
        self.style = style
        self.pacing = pacing
        self.platform = platform
        self.musicAssetID = musicAssetID
        self.maxConcepts = maxConcepts
        self.seed = seed
        self.frameRate = frameRate
    }
}

public enum CreativeBeatRole: String, Codable, Hashable, Sendable {
    case hook
    case context
    case turn
    case proof
    case payoff
    case cta
    case listItem
    case contrastA
    case contrastB
    case montage
}

public struct CreativeBeat: Codable, Hashable, Sendable {
    public let role: CreativeBeatRole
    public let duration: RationalTime
    public let assetID: AssetID?
    public let generatedClip: SupplementalClipSpec?
    public let textOverlay: String?
    public let motion: MotionRecipe
    public let editNote: String
}

public struct CreativeScore: Codable, Hashable, Sendable {
    public let hookStrength: Double
    public let structure: Double
    public let variety: Double
    public let feasibility: Double
    public let generatedRatio: Double
    public let overall: Double
}

public struct CreativeConcept: Codable, Hashable, Sendable {
    public let slug: String
    public let archetype: CreativeArchetype
    public let variant: Int
    public let title: String
    public let logline: String
    public let hookLine: String
    public let callToAction: String
    public let musicMood: String
    public let captionStyle: String
    public let keywords: [String]
    public let beats: [CreativeBeat]
    public let score: CreativeScore
    /// Structural expectations for the archetype. Advisory review data; never
    /// serialized into the timeline project.
    public let blueprint: EditBlueprint?
}

public struct CreativeCompileResult: Sendable {
    public let project: Project
    public let sequenceID: SequenceID
    public let assetURLs: [AssetID: URL]
    public let renderedClipURLs: [URL]
    public let concept: CreativeConcept
    public let score: EditScore
    public let findings: [EditFinding]
}

public enum CreativeCompileError: Error, Equatable, Sendable {
    case emptyBeats
    case invalidDuration
    case clipCreationFailed
    case timelineInvalid
}

/// Local, model-free creative director: invents several distinct editing
/// concepts for a topic, picks shots and generated filler clips, scores the
/// ideas deterministically, and compiles the winner into an ordinary project.
public struct CreativeDirector: Sendable {
    public init() {}

    public func concepts(
        request: CreativeRequest,
        catalog: MediaCatalog
    ) throws -> [CreativeConcept] {
        let footage = catalog.assets.filter {
            $0.kind != .audio && $0.id != request.musicAssetID
        }
        let archetypes = Array(CreativeArchetype.allCases)
        var concepts: [CreativeConcept] = []
        for index in 0..<request.maxConcepts {
            let archetype = archetypes[index % archetypes.count]
            let variant = index / archetypes.count
            concepts.append(
                try makeConcept(
                    request: request,
                    archetype: archetype,
                    variant: variant,
                    footage: footage,
                    catalog: catalog
                )
            )
        }
        return concepts.sorted {
            if $0.score.overall != $1.score.overall {
                return $0.score.overall > $1.score.overall
            }
            return $0.slug < $1.slug
        }
    }

    public func compile(
        concept: CreativeConcept,
        request: CreativeRequest,
        catalog: MediaCatalog,
        outputDirectory: URL,
        renderGenerated: Bool = true
    ) async throws -> CreativeCompileResult {
        guard !concept.beats.isEmpty else {
            throw CreativeCompileError.emptyBeats
        }
        try FileManager.default.createDirectory(
            at: outputDirectory,
            withIntermediateDirectories: true
        )
        var assetURLs = catalog.urls
        var rendered: [URL] = []
        var videoClips: [Clip] = []
        var textClips: [Clip] = []
        var cursor = RationalTime.zero
        let renderer = SupplementalClipRenderer()
        for (index, beat) in concept.beats.enumerated() {
            let destEnd = try cursor + beat.duration
            let destRange = try TimeRange(start: cursor, end: destEnd)
            if let assetID = beat.assetID,
               let asset = catalog.asset(assetID),
               let sourceStart = beat.sourceStart(
                assetDuration: asset.duration
               ) {
                let sourceEnd = try sourceStart + beat.duration
                let sourceRange = try TimeRange(start: sourceStart, end: sourceEnd)
                let clip = try Clip(
                    assetID: assetID,
                    sourceKind: asset.kind == .image ? .image : .video,
                    sourceRange: sourceRange,
                    destRange: destRange,
                    audioMode: .embedded
                )
                videoClips.append(clip)
            } else if let spec = beat.generatedClip {
                let specURL = outputDirectory.appendingPathComponent(
                    String(format: "generated-%02d-%@.mov", index, spec.kind.rawValue)
                )
                let renderedURL: URL
                if renderGenerated {
                    renderedURL = try await renderer.render(spec, to: specURL)
                } else {
                    renderedURL = specURL
                }
                let assetID = AssetID()
                assetURLs[assetID] = renderedURL
                rendered.append(renderedURL)
                let sourceRange = try TimeRange(start: .zero, end: beat.duration)
                let clip = try Clip(
                    assetID: assetID,
                    sourceKind: .video,
                    sourceRange: sourceRange,
                    destRange: destRange
                )
                videoClips.append(clip)
            } else {
                throw CreativeCompileError.clipCreationFailed
            }
            if let overlay = beat.textOverlay,
               !overlay.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               beat.generatedClip == nil {
                let text = try ClipText(
                    content: overlay,
                    fontSize: 0.075,
                    color: .white,
                    alignment: .center,
                    strokeWidth: 0.012,
                    strokeColor: .black
                )
                let textClip = try Clip(
                    assetID: AssetID(),
                    sourceKind: .text,
                    text: text,
                    sourceRange: try TimeRange(start: .zero, end: beat.duration),
                    destRange: destRange
                )
                textClips.append(textClip)
            }
            cursor = destEnd
        }
        guard cursor == request.targetDuration else {
            throw CreativeCompileError.invalidDuration
        }
        var tracks: [Track] = []
        tracks.append(try Track(kind: .video, name: "画面", clips: videoClips))
        if !textClips.isEmpty {
            tracks.append(try Track(kind: .video, name: "花字", clips: textClips))
        }
        if let musicID = request.musicAssetID,
           let music = catalog.asset(musicID),
           music.duration >= request.targetDuration {
            let range = try TimeRange(start: .zero, end: request.targetDuration)
            let musicClip = try Clip(
                assetID: musicID,
                sourceRange: range,
                destRange: range,
                audio: try ClipAudioSettings(gain: 0.8)
            )
            tracks.append(try Track(kind: .audio, name: "音乐", clips: [musicClip]))
        }
        let sequenceID = SequenceID()
        let musicStructure: MusicStructure?
        if let musicID = request.musicAssetID,
           let music = catalog.asset(musicID) {
            musicStructure = try? await MusicStructureAnalyzer().analyze(url: music.url)
        } else {
            musicStructure = nil
        }
        do {
            let sequence = try Sequence(
                id: sequenceID,
                name: concept.title,
                frameRate: request.frameRate,
                tracks: tracks
            )
            let project = try Project(
                frameRate: request.frameRate,
                sequences: [sequence]
            )
            let aspectRatio = Double(request.platform.width)
                / Double(request.platform.height)
            let score = StructuralEvaluator.evaluate(
                sequence: sequence,
                context: EditScoreContext(
                    style: request.style,
                    pacing: request.pacing,
                    frameRate: request.frameRate,
                    beats: nil,
                    aspectRatio: aspectRatio,
                    musicStructure: musicStructure,
                    blueprint: concept.blueprint
                )
            )
            let findings = StructuralEvaluator.findings(
                sequence: sequence,
                aspectRatio: aspectRatio,
                frameRate: request.frameRate,
                blueprint: concept.blueprint
            )
            return CreativeCompileResult(
                project: project,
                sequenceID: sequenceID,
                assetURLs: assetURLs,
                renderedClipURLs: rendered,
                concept: concept,
                score: score,
                findings: findings
            )
        } catch {
            throw CreativeCompileError.timelineInvalid
        }
    }

    // MARK: - Concept synthesis

    private func makeConcept(
        request: CreativeRequest,
        archetype: CreativeArchetype,
        variant: Int,
        footage: [MediaAsset],
        catalog: MediaCatalog
    ) throws -> CreativeConcept {
        let structure = Self.structure(for: archetype)
        let durations = try Self.allocate(
            total: request.targetDuration,
            weights: structure.map(\.weight)
        )
        var rng = SeededRandom(
            seed: request.seed &+ UInt64(archetype.index * 101 + variant * 17)
        )
        let hookLine = Self.hook(
            for: archetype,
            topic: request.topic,
            variant: variant,
            rng: &rng
        )
        let title = Self.title(for: archetype, topic: request.topic, hook: hookLine)
        let cta = Self.callToAction(topic: request.topic, variant: variant)
        let needsHookCard = [.problemSolution, .listCountdown, .mythBust].contains(archetype)
        var beats: [CreativeBeat] = []
        var previousAsset: AssetID?
        var assetSeconds = 0.0
        var totalSeconds = 0.0
        for (index, item) in structure.enumerated() {
            let duration = durations[index]
            let seconds = EditTime.seconds(duration)
            totalSeconds += seconds
            let overlay = Self.overlay(
                for: item.role,
                index: index,
                topic: request.topic,
                hook: hookLine,
                cta: cta,
                beatDuration: seconds
            )
            var assetID: AssetID?
            var generated: SupplementalClipSpec?
            let forceGenerated = item.generated
                || (needsHookCard && item.role == .hook)
            if !forceGenerated, let picked = pickAsset(
                footage: footage,
                duration: duration,
                previous: previousAsset,
                rng: &rng
            ) {
                assetID = picked.id
                previousAsset = picked.id
                assetSeconds += seconds
            } else {
                generated = try Self.generatedSpec(
                    role: item.role,
                    topic: request.topic,
                    title: title,
                    overlay: overlay ?? title,
                    subtitle: item.role == .hook ? request.tone : request.topic,
                    duration: duration,
                    request: request,
                    variant: variant,
                    index: index
                )
                previousAsset = nil
            }
            let textOverlay: String? = generated == nil
                ? overlay
                : nil
            let motion = Self.motion(for: item.role, rng: &rng)
            beats.append(
                CreativeBeat(
                    role: item.role,
                    duration: duration,
                    assetID: assetID,
                    generatedClip: generated,
                    textOverlay: textOverlay,
                    motion: motion,
                    editNote: Self.editNote(
                        for: item.role,
                        motion: motion,
                        generated: generated != nil
                    )
                )
            )
        }
        let generatedCount = beats.filter { $0.generatedClip != nil }.count
        let generatedRatio = Double(generatedCount) / Double(max(beats.count, 1))
        let distinctAssets = Set(beats.compactMap(\.assetID)).count
        let variety = beats.count <= 1
            ? 0.4
            : min(1.0, Double(distinctAssets) / Double(min(beats.count, 3)))
        let feasibility = totalSeconds > 0 ? assetSeconds / totalSeconds : 0
        let structureScore = min(1.0, Double(Set(beats.map(\.role)).count) / 4.0)
        let hookStrength = Self.hookStrength(hookLine, archetype: archetype)
        let pacingFit = Double(rng.next() % 100) / 1000.0
        let overall = 0.30 * hookStrength
            + 0.25 * structureScore
            + 0.20 * variety
            + 0.15 * feasibility
            + 0.10 * pacingFit
        let score = CreativeScore(
            hookStrength: hookStrength,
            structure: structureScore,
            variety: variety,
            feasibility: feasibility,
            generatedRatio: generatedRatio,
            overall: overall
        )
        let keywords = Self.keywords(topic: request.topic, archetype: archetype)
        return CreativeConcept(
            slug: "\(archetype.rawValue)-v\(variant + 1)",
            archetype: archetype,
            variant: variant,
            title: title,
            logline: Self.logline(for: archetype, topic: request.topic),
            hookLine: hookLine,
            callToAction: cta,
            musicMood: Self.musicMood(for: archetype, style: request.style),
            captionStyle: Self.captionStyle(for: archetype),
            keywords: keywords,
            beats: beats,
            score: score,
            blueprint: BlueprintLibrary.creative(
                archetype: archetype,
                beats: beats,
                targetDuration: request.targetDuration
            )
        )
    }

    // MARK: - Structure

    private struct BeatTemplate {
        let role: CreativeBeatRole
        let weight: Double
        let generated: Bool
    }

    private static func structure(
        for archetype: CreativeArchetype
    ) -> [BeatTemplate] {
        switch archetype {
        case .problemSolution:
            return [
                BeatTemplate(role: .hook, weight: 0.12, generated: true),
                BeatTemplate(role: .context, weight: 0.22, generated: false),
                BeatTemplate(role: .turn, weight: 0.2, generated: false),
                BeatTemplate(role: .proof, weight: 0.28, generated: false),
                BeatTemplate(role: .cta, weight: 0.18, generated: false)
            ]
        case .listCountdown:
            return [
                BeatTemplate(role: .hook, weight: 0.12, generated: true),
                BeatTemplate(role: .listItem, weight: 0.22, generated: false),
                BeatTemplate(role: .listItem, weight: 0.22, generated: false),
                BeatTemplate(role: .listItem, weight: 0.22, generated: false),
                BeatTemplate(role: .payoff, weight: 0.1, generated: false),
                BeatTemplate(role: .cta, weight: 0.12, generated: false)
            ]
        case .sensoryMontage:
            return [
                BeatTemplate(role: .hook, weight: 0.12, generated: false),
                BeatTemplate(role: .montage, weight: 0.19, generated: false),
                BeatTemplate(role: .montage, weight: 0.19, generated: false),
                BeatTemplate(role: .montage, weight: 0.19, generated: false),
                BeatTemplate(role: .montage, weight: 0.19, generated: false),
                BeatTemplate(role: .cta, weight: 0.12, generated: false)
            ]
        case .contrastReview:
            return [
                BeatTemplate(role: .hook, weight: 0.12, generated: false),
                BeatTemplate(role: .contrastA, weight: 0.24, generated: false),
                BeatTemplate(role: .contrastB, weight: 0.24, generated: false),
                BeatTemplate(role: .proof, weight: 0.24, generated: false),
                BeatTemplate(role: .cta, weight: 0.16, generated: false)
            ]
        case .firstPersonStory:
            return [
                BeatTemplate(role: .hook, weight: 0.12, generated: false),
                BeatTemplate(role: .context, weight: 0.22, generated: false),
                BeatTemplate(role: .turn, weight: 0.2, generated: false),
                BeatTemplate(role: .payoff, weight: 0.28, generated: false),
                BeatTemplate(role: .cta, weight: 0.18, generated: false)
            ]
        case .mythBust:
            return [
                BeatTemplate(role: .hook, weight: 0.14, generated: true),
                BeatTemplate(role: .context, weight: 0.2, generated: false),
                BeatTemplate(role: .turn, weight: 0.22, generated: false),
                BeatTemplate(role: .proof, weight: 0.28, generated: false),
                BeatTemplate(role: .cta, weight: 0.16, generated: false)
            ]
        }
    }

    private static func allocate(
        total: RationalTime,
        weights: [Double]
    ) throws -> [RationalTime] {
        let sum = weights.reduce(0, +)
        guard sum > 0, !weights.isEmpty else {
            throw CreativeCompileError.invalidDuration
        }
        let totalSeconds = EditTime.seconds(total)
        var result: [RationalTime] = []
        var used = RationalTime.zero
        for (index, weight) in weights.enumerated() {
            if index == weights.count - 1 {
                let remaining = try total - used
                guard remaining > .zero else {
                    throw CreativeCompileError.invalidDuration
                }
                result.append(remaining)
            } else {
                let seconds = totalSeconds * weight / sum
                guard let duration = EditTime.time(seconds: seconds, denominator: 1000),
                      duration > .zero
                else {
                    throw CreativeCompileError.invalidDuration
                }
                result.append(duration)
                used = try used + duration
            }
        }
        return result
    }

    // MARK: - Copywriting

    private static func hook(
        for archetype: CreativeArchetype,
        topic: String,
        variant: Int,
        rng: inout SeededRandom
    ) -> String {
        let options: [String]
        switch archetype {
        case .problemSolution:
            options = [
                "你是不是也被「\(topic)」困住了？",
                "关于\(topic)，90% 的人第一步就错了",
                "别再硬扛\(topic)了，先看这 30 秒"
            ]
        case .listCountdown:
            options = [
                "\(topic) 的 3 个关键真相",
                "倒计时：关于\(topic)你该知道的 3 件事",
                "3 个细节，决定\(topic)的成败"
            ]
        case .sensoryMontage:
            options = [
                "如果把\(topic)拍成一封信",
                "当\(topic)有了声音和光影",
                "30 秒，带你重新看见\(topic)"
            ]
        case .contrastReview:
            options = [
                "\(topic) A/B 实测：差别到底有多大？",
                "同一个\(topic)，为什么差这么多？",
                "左边还是右边？\(topic)真实对比"
            ]
        case .firstPersonStory:
            options = [
                "我用 30 天试了\(topic)，结果有点意外",
                "第一次认真面对\(topic)的那天",
                "我和\(topic)之间，发生过一件小事"
            ]
        case .mythBust:
            options = [
                "别再相信\(topic)的谣言了",
                "\(topic)的真相，可能和你想的相反",
                "关于\(topic)，你听到的可能是错的"
            ]
        }
        let base = options[Int(rng.next() % UInt64(options.count))]
        return variant == 0 ? base : options[(variant + 1) % options.count]
    }

    private static func title(
        for archetype: CreativeArchetype,
        topic: String,
        hook: String
    ) -> String {
        switch archetype {
        case .problemSolution: "\(topic)｜从卡住到解决"
        case .listCountdown: "\(topic)｜3 个关键点"
        case .sensoryMontage: "\(topic)｜感官蒙太奇"
        case .contrastReview: "\(topic)｜真实对比"
        case .firstPersonStory: "\(topic)｜我的亲身经历"
        case .mythBust: "\(topic)｜真相拆解"
        }
    }

    private static func logline(
        for archetype: CreativeArchetype,
        topic: String
    ) -> String {
        switch archetype {
        case .problemSolution: "先戳中痛点，再用反转和证据给出可执行方案。"
        case .listCountdown: "用倒计时节奏把\(topic)拆成三个记忆点。"
        case .sensoryMontage: "弱化说教，用氛围镜头、音乐和短句让人先感受\(topic)。"
        case .contrastReview: "把两种选择并排比较，用看得见的差异代替结论。"
        case .firstPersonStory: "从一个具体的小瞬间出发，让观众跟着经历一次\(topic)。"
        case .mythBust: "先抛出反常识判断，再拆解误解并给出证据。"
        }
    }

    private static func callToAction(topic: String, variant: Int) -> String {
        let options = [
            "评论区聊聊你的\(topic)",
            "收藏这条，下次直接用",
            "关注看下一集拆解",
            "把这条转给需要的朋友"
        ]
        return options[variant % options.count]
    }

    private static func overlay(
        for role: CreativeBeatRole,
        index: Int,
        topic: String,
        hook: String,
        cta: String,
        beatDuration: Double
    ) -> String? {
        switch role {
        case .hook:
            return hook
        case .listItem:
            return String(format: "0%d  %@", index, topic)
        case .contrastA:
            return "A｜常见做法"
        case .contrastB:
            return "B｜另一种选择"
        case .turn:
            return "但是…"
        case .proof:
            return beatDuration > 1.2 ? "细节，放大看" : nil
        case .payoff:
            return "最后，记住这一句"
        case .cta:
            return cta
        case .context, .montage:
            return nil
        }
    }

    private static func keywords(
        topic: String,
        archetype: CreativeArchetype
    ) -> [String] {
        [topic, archetype.rawValue, archetype.displayName]
    }

    private static func musicMood(
        for archetype: CreativeArchetype,
        style: EditStyle
    ) -> String {
        switch archetype {
        case .problemSolution: "前低后高，反转处进入鼓点"
        case .listCountdown: "紧凑节拍，每项卡重拍"
        case .sensoryMontage: "氛围电子 / 钢琴铺底"
        case .contrastReview: "干净节奏，A/B 切换留停顿"
        case .firstPersonStory: "温和叙事，结尾上扬"
        case .mythBust: "悬疑铺垫，揭晓处骤停再爆点"
        }
    }

    private static func captionStyle(for archetype: CreativeArchetype) -> String {
        switch archetype {
        case .problemSolution, .mythBust: "大字幕 + 关键词变色"
        case .listCountdown: "序号标签 + 描边字幕"
        case .sensoryMontage: "低位细字幕，少即是多"
        case .contrastReview: "左右角标 A/B + 对比条"
        case .firstPersonStory: "底部字幕，情绪句单独放大"
        }
    }

    private static func hookStrength(
        _ hook: String,
        archetype: CreativeArchetype
    ) -> Double {
        var score = 0.55
        if hook.contains("？") || hook.contains("?") { score += 0.12 }
        if hook.rangeOfCharacter(from: .decimalDigits) != nil { score += 0.1 }
        if hook.contains("别") || hook.contains("真相") || hook.contains("意外") {
            score += 0.1
        }
        if hook.count <= 24 { score += 0.08 }
        switch archetype {
        case .problemSolution, .mythBust: score += 0.05
        default: break
        }
        return min(score, 1.0)
    }

    private static func motion(
        for role: CreativeBeatRole,
        rng: inout SeededRandom
    ) -> MotionRecipe {
        let options: [MotionRecipe] = [.pushIn, .pullOut, .panLeft, .panRight, .kenBurns]
        if role == .hook || role == .cta {
            return options[Int(rng.next() % UInt64(options.count))]
        }
        return (rng.next() % 3 == 0) ? .none : options[Int(rng.next() % UInt64(options.count))]
    }

    private static func editNote(
        for role: CreativeBeatRole,
        motion: MotionRecipe,
        generated: Bool
    ) -> String {
        let cut: String
        switch role {
        case .hook: cut = "开场 0.5 秒内给信息，可用定格 + 放大"
        case .turn: cut = "反转点卡拍，切点留 1 帧黑/停顿"
        case .listItem: cut = "每项对齐节拍，序号大字出现"
        case .contrastA, .contrastB: cut = "同景别并置，用分屏或快速切换对照"
        case .montage: cut = "慢推 + 叠化，保持呼吸感"
        case .proof: cut = "给特写或细节镜头，节奏放慢"
        case .payoff: cut = "情绪最高点，音乐留白后收束"
        case .cta: cut = "结尾定格，文字停留 1 秒"
        case .context: cut = "交代背景，避免连续同景别跳切"
        }
        let source = generated ? "代码生成补充片段" : "实拍素材"
        if motion == .none {
            return "\(cut)；\(source)"
        }
        return "\(cut)；运动：\(motion.rawValue)；\(source)"
    }

    // MARK: - Footage selection

    private func pickAsset(
        footage: [MediaAsset],
        duration: RationalTime,
        previous: AssetID?,
        rng: inout SeededRandom
    ) -> MediaAsset? {
        let eligible = footage.filter { $0.duration >= duration }
        guard !eligible.isEmpty else {
            return nil
        }
        var index = Int(rng.next() % UInt64(eligible.count))
        if eligible.count > 1, eligible[index].id == previous {
            index = (index + 1) % eligible.count
        }
        return eligible[index]
    }

    private static func generatedSpec(
        role: CreativeBeatRole,
        topic: String,
        title: String,
        overlay: String,
        subtitle: String,
        duration: RationalTime,
        request: CreativeRequest,
        variant: Int,
        index: Int
    ) throws -> SupplementalClipSpec {
        let kind: SupplementalClipKind
        let headline: String
        switch role {
        case .hook: kind = .titleCard; headline = overlay
        case .turn: kind = .quoteCard; headline = overlay == "但是…" ? "真相往往在反面" : overlay
        case .listItem: kind = .accentSweep; headline = overlay
        case .cta: kind = .titleCard; headline = overlay
        case .montage, .context, .proof, .payoff, .contrastA, .contrastB:
            kind = .gradientLoop
            headline = ""
        }
        let seed = request.seed &+ UInt64(index * 31 + variant * 7 + 3)
        let primary: ClipColorRGBA
        let secondary: ClipColorRGBA
        let accent: ClipColorRGBA
        switch request.style {
        case .energetic:
            primary = .midnight; secondary = ClipColorRGBA(red: 0.35, green: 0.1, blue: 0.3)
            accent = .sun
        case .cinematic:
            primary = .midnight; secondary = ClipColorRGBA(red: 0.08, green: 0.2, blue: 0.28)
            accent = .mint
        case .vlog:
            primary = .indigo; secondary = ClipColorRGBA(red: 0.1, green: 0.35, blue: 0.45)
            accent = .coral
        case .documentary:
            primary = ClipColorRGBA(red: 0.08, green: 0.08, blue: 0.1)
            secondary = .indigo
            accent = .sun
        }
        do {
            return try SupplementalClipSpec(
                kind: kind,
                title: headline,
                subtitle: subtitle.isEmpty ? nil : subtitle,
                duration: duration,
                width: request.platform.width,
                height: request.platform.height,
                frameRate: request.frameRate,
                primary: primary,
                secondary: secondary,
                accent: accent,
                seed: seed
            )
        } catch {
            throw CreativeCompileError.clipCreationFailed
        }
    }
}

private extension CreativeBeat {
    func sourceStart(assetDuration: RationalTime) -> RationalTime? {
        guard assetDuration >= duration else {
            return nil
        }
        let remaining = (try? assetDuration - duration) ?? .zero
        let remainingSeconds = EditTime.seconds(remaining)
        guard remainingSeconds > 0 else {
            return .zero
        }
        // Deterministic offset from the beat's duration and asset window.
        let fraction = Double((duration.num &* 37 &+ duration.den &* 11) % 1000) / 1000
        guard let offset = EditTime.time(
            seconds: remainingSeconds * fraction,
            denominator: 600
        ), let end = try? offset + duration, end <= assetDuration else {
            return .zero
        }
        return offset
    }

}

// swiftlint:enable file_length function_body_length function_parameter_count type_body_length cyclomatic_complexity
