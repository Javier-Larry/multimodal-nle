import Foundation
import TimelineCore

/// Why a caption failed the deterministic pre-flight gate. Echo kinds are
/// validation errors (the existing one-time repair runs); `ungrounded` is a
/// best-effort grounding warning that triggers a repair but never blocks a cut.
public enum CaptionFindingKind: String, Codable, Hashable, Sendable {
    case promptEcho
    case titleEcho
    case themeTemplate
    case ungrounded
}

/// One structured gate finding. Kept serializable so an agent or report can
/// show why a caption was rejected or repaired without re-running the gate.
public struct CaptionFinding: Codable, Hashable, Sendable {
    public let shotIndex: Int
    public let kind: CaptionFindingKind
    public let caption: String
    public let message: String

    public init(
        shotIndex: Int,
        kind: CaptionFindingKind,
        caption: String,
        message: String
    ) {
        self.shotIndex = shotIndex
        self.kind = kind
        self.caption = caption
        self.message = message
    }
}

/// Deterministic caption-vs-brief and caption-vs-shot checks. No model call is
/// involved, so the same captions and shot context always yield the same
/// findings; this is what keeps a caption from being just the user's theme or
/// from describing something that no shot metadata supports.
public enum CaptionGate {
    /// Returns every finding for the captions. Echo findings take priority over
    /// grounding warnings for the same caption.
    public static func inspect(
        _ captions: [ThemeCaptionLine],
        request: ThemeCaptionRequest
    ) -> [CaptionFinding] {
        let shots = Dictionary(
            request.shots.map { ($0.index, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var findings: [CaptionFinding] = []
        for line in captions {
            if let kind = echoKind(for: line.text, request: request) {
                findings.append(
                    CaptionFinding(
                        shotIndex: line.shotIndex,
                        kind: kind,
                        caption: line.text,
                        message: echoMessage(kind: kind, shotIndex: line.shotIndex)
                    )
                )
                continue
            }
            guard let shot = shots[line.shotIndex],
                  isUngrounded(line.text, shot: shot) else {
                continue
            }
            findings.append(
                CaptionFinding(
                    shotIndex: line.shotIndex,
                    kind: .ungrounded,
                    caption: line.text,
                    message: """
                    镜头 \(line.shotIndex) 的字幕「\(line.text)」与镜头描述、转写或场景标签没有可核对的内容关联，\
                    请改写为画面里实际出现或说到的东西。
                    """
                )
            )
        }
        return findings
    }

    /// Prompt/title echo or "以…为主题" template phrasing, if present.
    static func echoKind(
        for text: String,
        request: ThemeCaptionRequest
    ) -> CaptionFindingKind? {
        let caption = normalized(text)
        guard !caption.isEmpty else { return nil }
        let prompt = normalized(request.prompt)
        let title = normalized(request.title)
        if prompt.count >= 2 {
            // A short brief ("雨夜城市") reappearing inside a caption, or a
            // long brief copied verbatim, is theme copy rather than a caption.
            if caption == prompt || caption.contains(prompt) {
                return .promptEcho
            }
        } else if !prompt.isEmpty, caption == prompt {
            return .promptEcho
        }
        if containsThemeTemplate(text) {
            return .themeTemplate
        }
        if title.count >= 2, title != prompt, caption == title {
            return .titleEcho
        }
        return nil
    }

    static func normalized(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static let themeTemplatePatterns: [String] = [
        "以.{1,24}为主题",
        "以.{1,24}为题",
        "本期(视频|短片|内容|节目)?(的)?主题",
        "这期(视频|短片|内容|节目)?(的)?主题",
        "主题(是|为)",
        "视频主题",
        "短片的主题",
        "本片主题",
        "this (video|reel|film|clip) is about",
        "the theme (of (this|the) (video|reel|film|clip) )?is",
        "theme of (this|the) (video|reel|film|clip)",
        "(video|reel|film|clip) topic is",
        "topic is"
    ]

    private static func containsThemeTemplate(_ text: String) -> Bool {
        themeTemplatePatterns.contains { pattern in
            text.range(
                of: pattern,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
        }
    }

    private static func echoMessage(
        kind: CaptionFindingKind,
        shotIndex: Int
    ) -> String {
        switch kind {
        case .promptEcho:
            "镜头 \(shotIndex) 的字幕在照抄用户主题或 brief，没有描述这一镜实际看到或听到的内容。"
        case .titleEcho:
            "镜头 \(shotIndex) 的字幕直接重复了片名/主题，没有提供画面信息。"
        case .themeTemplate:
            "镜头 \(shotIndex) 的字幕用了「以…为主题」这类主题说明句式，而不是画面描述。"
        case .ungrounded:
            "镜头 \(shotIndex) 的字幕与镜头内容缺少关联。"
        }
    }

    /// Best-effort grounding: only runs when the shot carries richer context
    /// than a bare filename label (a description, transcript or scene labels),
    /// and only warns when no content token is shared with that context.
    /// Cross-language captions can still warn; the caller retries at most once
    /// and then accepts the result with warnings instead of failing the cut.
    static func isUngrounded(
        _ caption: String,
        shot: ThemeCaptionShot
    ) -> Bool {
        let description = shot.description?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let transcript = shot.transcript?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let labels = shot.sceneLabels
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !description.isEmpty || !transcript.isEmpty || !labels.isEmpty else {
            return false
        }
        let metadata = ([shot.label ?? "", description, transcript] + labels)
            .joined(separator: " ")
        let vocabulary = contentTokens(metadata)
        let captionTokens = contentTokens(caption)
        guard !captionTokens.isEmpty, !vocabulary.isEmpty else { return false }
        return captionTokens.isDisjoint(with: vocabulary)
    }

    private static let stopCharacters: Set<Character> = Set(
        "的了在是有和与就也都不我你他她它们这那一个之及着过为以于把被很更最又再还只才而但或如果然则所其此该每各些么吗呢吧啊呀哦嗯中上下里来到去时"
    )

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "into", "over",
        "under", "about", "video", "videos", "reel", "clip", "film", "shot",
        "scene", "captions", "caption", "subtitle", "subtitles", "is", "are",
        "was", "were", "an", "of", "in", "on", "to", "at", "by", "as", "it",
        "its", "be", "or", "but", "not", "no", "my", "our", "your", "their",
        "we", "you", "they", "me", "them", "his", "her", "she", "he", "has",
        "have", "had", "do", "does", "did", "will", "would", "can", "could",
        "should", "just", "very", "more", "most", "some", "any", "all", "one",
        "two", "three"
    ]

    /// Content unigrams for CJK (single characters minus stop characters) and
    /// Latin/digit words of two or more characters minus stop words. Single
    /// characters keep short Chinese captions comparable to shot metadata.
    static func contentTokens(_ text: String) -> Set<String> {
        let lower = text.lowercased()
        var tokens = Set<String>()
        var word = ""
        func flush() {
            if word.count >= 2, !stopWords.contains(word) {
                tokens.insert(word)
            }
            word = ""
        }
        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.value < 0x2E80 {
                word.append(Character(String(scalar)))
            } else {
                flush()
                guard scalar.value >= 0x2E80 else { continue }
                let character = Character(String(scalar))
                if character.isLetter, !stopCharacters.contains(character) {
                    tokens.insert(String(character))
                }
            }
        }
        flush()
        return tokens
    }
}
