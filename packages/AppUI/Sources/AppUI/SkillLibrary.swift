import Foundation

struct SkillRecord: Codable, Hashable, Sendable {
    let name: String
    let description: String
    let body: String
    let path: String
    let builtin: Bool
}

enum SkillLibraryError: Error, LocalizedError {
    case invalidName(String)
    case reserved(String)
    case notFound(String)
    case emptyBody
    case descriptionTooLong

    var errorDescription: String? {
        switch self {
        case let .invalidName(name):
            return "技能名只能是 kebab-case（小写字母、数字、连字符），收到：\(name)"
        case let .reserved(name):
            return "内置技能 \(name) 为只读；请用新名字创建自定义技能。"
        case let .notFound(name):
            return "找不到技能：\(name)"
        case .emptyBody:
            return "技能正文不能为空。"
        case .descriptionTooLong:
            return "技能描述不能超过 500 个字符。"
        }
    }
}

/// Editing playbooks that the Harness can discover natively (DSH_HOME/skills)
/// and that the MCP bridge can read and manage explicitly.
enum SkillLibrary {
    static let maximumDescriptionLength = 500
    static let maximumBodyLength = 24_000

// swiftlint:disable:next large_tuple
    static let builtinSkills: [(name: String, description: String, body: String)] = [
        (
            "clip-grading",
            "分级调色：先确定画面基调，再用一级校正、二级限定和风格化效果收尾。",
            """
            # 分级调色

            ## 顺序
            1. 先看清素材：对目标片段调用 inspect_color（带 clip_id），确认平均亮度、偏色、高光溢出与当前调色字段。
            2. 一级校正优先：用 set_clip_color 调 exposure/contrast/saturation/temperature。曝光不足先提曝光，再谈风格。
            3. 需要局部强调时再用 set_clip_secondary_grade 或 set_clip_masks，不要一开始就堆限定器。
            4. 最后用 set_clip_lut 或 set_clip_effects 做风格；效果默认参数来自效果预设，不要无依据叠很多层。
            5. 每个片段改完再 inspect_color，确保亮度落在 0.2–0.8 的合理区间，肤色不偏绿。

            ## 约束
            - 每次调用都带 expected_timeline_version，先 inspect_timeline 取版本与 clip_id。
            - 调色只影响画面，不改变片段时长或顺序。
            """
        ),
        (
            "subtitle-styling",
            "字幕样式：根据画幅、画面亮度和题材选字号、位置、描边、背景与逐词动画。",
            """
            # 字幕样式

            ## 先看画面
            - 用 inspect_timeline 看是否已有字幕轨，用 inspect_color 看画面平均亮度和色调。
            - 亮背景或细节多的画面：使用半透明深色底（backgroundColor/backgroundOpacity）或描边，不要只靠纯白字。
            - 底部安全区通常 position_y 在 -0.78 到 -0.86；竖屏或人物居中时可以上移或放到留白处。

            ## 样式建议
            - 标题：字号 0.07–0.10、粗体、短行；正文：0.045–0.06。
            - 不要挡住人物眼睛或主体：先用 capture_frame 看当前画面，再决定位置。
            - 逐词字幕用 add_word_captions 的模板参数（pop/typewriter/karaoke/bounce/fade），普通整句用 add_transcript_captions。
            - 修改文字样式用 set_clip_text；设置位置用 set_clip_transform。
            """
        ),
        (
            "talking-head-rough-cut",
            "口播粗剪：用时间线转写删掉口误、重复和长停顿，再生成字幕并保留节奏。",
            """
            # 口播粗剪

            ## 工作流
            1. 先 index_media_library，再 get_timeline_transcript；不要凭空猜词或时间码。
            2. 标记要删的词（word_ids）或 destination 时间区间；单次删除控制在明确、可复核的范围。
            3. 调用 remove_transcript_words，传 expected_timeline_version；工具会 ripple 闭合所有轨道的空隙。
            4. 重复“查看转写 → 删除 → 再查看”，直到口播干净；随后用 add_transcript_captions 生成字幕。
            5. 最后 inspect_timeline 核对总时长、轨道与片段数。

            ## 注意
            - 不删掉关键词、数字、品牌名和承接句；删除前在回复中说明要删哪些词。
            - 版本冲突时重新 inspect_timeline，不要用旧版本号重试覆盖。
            """
        ),
        (
            "multicam-editing",
            "多机位剪辑：按时间或音频同步多条素材，做分屏/PiP 布局并可选链接片段。",
            """
            # 多机位

            ## 步骤
            1. 先 inspect_timeline / inspect_media，确认可用机位素材；没有多机位素材时只有一条视频轨，先用 add_clips 把其他机位放到 V2、V3。
            2. 对齐：用 sync_clips 指定 reference_clip_id 与其他 clip_ids，align 可选 start/end/center/source_start；需要音频偏移参考时先 analyze_audio_sync。
            3. 布局：用 apply_layout，clip_ids 按主画面、副画面顺序；preset 取 split_vertical、split_horizontal、pip_bottom_right、pip_top_right、grid_2x2。
            4. 如需一起移动，先用 manage_clip_links 的 link 动作把片段加入同一组；之后 move_clips 默认跟随链接。
            5. 完成后 capture_frame 抽一帧检查布局，inspect_timeline 核对轨道数量与片段顺序。

            ## 约束
            - 任何会破坏片段不重叠或越界的操作都应先失败再重试，不要静默覆盖。
            """
        ),
        (
            "timeline-to-skill",
            "从当前时间线反推可复用技能：读取片段、效果、调色和转写，提炼成带参数的剪辑步骤。",
            """
            # 从时间线反推技能

            ## 步骤
            1. 调用 inspect_timeline 获取所有轨道、片段、文字样式、动画、效果、链接与轨道标志。
            2. 对关键片段调用 inspect_color，记录调色参数、LUT/二级/遮罩和画面上看到的问题。
            3. 如果片段包含字幕或口播，调用 get_timeline_transcript 记录时间线与文字的关系。
            4. 将观察总结成可复用的参数与步骤：先做什么、再做什么、哪些数值是阈值或范围、失败时怎么回退。
            5. 用 manage_skills 的 save 动作写入新技能（name 用 kebab-case，description 不超过 500 字，body 用 Markdown）。

            ## 写作要求
            - 只写从这条时间线中真实观察到的模式，不编造未使用的工具或参数。
            - 每条技能都说明何时触发、需要哪些输入、具体工具调用顺序、验证方式。
            """
        )
    ]

    static let builtinNames = Set(builtinSkills.map(\.name))

    static func defaultRoot() -> URL {
        if let override = ProcessInfo.processInfo.environment["NLE_DSH_HOME"],
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
                .appendingPathComponent("skills", isDirectory: true)
        }
        if let support = try? DSHWebRuntime.supportDirectory() {
            return support.appendingPathComponent("skills", isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/MultimodalNLE/DSH/skills", isDirectory: true)
    }

    static func fileURL(name: String, root: URL) -> URL {
        root.appendingPathComponent(name, isDirectory: true).appendingPathComponent("SKILL.md")
    }

    static func validateName(_ name: String) throws {
        let pattern = "^[a-z0-9]+(-[a-z0-9]+)*$"
        let validLength = (1...48).contains(name.count)
        let validCharacters = name.range(of: pattern, options: .regularExpression) != nil
        guard validLength, validCharacters else {
            throw SkillLibraryError.invalidName(name)
        }
    }

    /// Writes missing built-in skills without touching files the user or an
    /// agent has already customised. Called before DSH launches.
    static func seedBuiltins(root: URL = defaultRoot()) {
        let fileManager = FileManager.default
        for item in builtinSkills {
            let url = fileURL(name: item.name, root: root)
            guard !fileManager.fileExists(atPath: url.path) else { continue }
            let document = markdown(
                name: item.name,
                description: item.description,
                body: item.body
            )
            try? fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? document.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func markdown(name: String, description: String, body: String) -> String {
        """
        ---
        name: \(name)
        description: \(description.replacingOccurrences(of: "\n", with: " "))
        ---

        \(body.trimmingCharacters(in: .whitespacesAndNewlines))
        """
    }

    static func list(root: URL = defaultRoot()) -> [SkillRecord] {
        seedBuiltins(root: root)
        let fileManager = FileManager.default
        let folders = (try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        )) ?? []
        return folders.compactMap { folder in
            let name = folder.lastPathComponent
            let url = folder.appendingPathComponent("SKILL.md")
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let parsed = parse(raw, name: name)
            return SkillRecord(
                name: name,
                description: parsed.description,
                body: parsed.body,
                path: url.path,
                builtin: builtinNames.contains(name)
            )
        }.sorted { $0.name < $1.name }
    }

    static func read(name: String, root: URL = defaultRoot()) throws -> SkillRecord {
        try validateName(name)
        seedBuiltins(root: root)
        let url = fileURL(name: name, root: root)
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            throw SkillLibraryError.notFound(name)
        }
        let parsed = parse(raw, name: name)
        return SkillRecord(
            name: name,
            description: parsed.description,
            body: parsed.body,
            path: url.path,
            builtin: builtinNames.contains(name)
        )
    }

    static func save(
        name: String,
        description: String,
        body: String,
        root: URL = defaultRoot()
    ) throws -> SkillRecord {
        try validateName(name)
        guard !builtinNames.contains(name) else {
            throw SkillLibraryError.reserved(name)
        }
        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBody.isEmpty else { throw SkillLibraryError.emptyBody }
        guard cleanBody.count <= maximumBodyLength else {
            throw SkillLibraryError.descriptionTooLong
        }
        guard cleanDescription.count <= maximumDescriptionLength else {
            throw SkillLibraryError.descriptionTooLong
        }
        let finalDescription = cleanDescription.isEmpty ? "自定义剪辑技能：\(name)" : cleanDescription
        let url = fileURL(name: name, root: root)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let document = markdown(name: name, description: finalDescription, body: cleanBody)
        try document.write(to: url, atomically: true, encoding: .utf8)
        return SkillRecord(
            name: name,
            description: finalDescription,
            body: cleanBody,
            path: url.path,
            builtin: false
        )
    }

    static func delete(name: String, root: URL = defaultRoot()) throws {
        try validateName(name)
        guard !builtinNames.contains(name) else {
            throw SkillLibraryError.reserved(name)
        }
        let folder = fileURL(name: name, root: root).deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw SkillLibraryError.notFound(name)
        }
        try FileManager.default.removeItem(at: folder)
    }

    private static func parse(_ raw: String, name: String) -> (description: String, body: String) {
        guard raw.hasPrefix("---\n"),
              let end = raw.dropFirst(4).range(of: "\n---") else {
            return ("", raw)
        }
        let frontmatter = String(raw.dropFirst(4)[..<end.lowerBound])
        var description = ""
        for line in frontmatter.split(separator: "\n") where line.hasPrefix("description:") {
            description = line.dropFirst("description:".count)
                .trimmingCharacters(in: .whitespaces)
        }
        let bodyStart = raw.index(end.upperBound, offsetBy: 1, limitedBy: raw.endIndex) ?? raw.endIndex
        let body = raw[bodyStart...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (description, body)
    }
}
