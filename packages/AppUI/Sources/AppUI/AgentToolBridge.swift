import AutoEdit
import EditTools
import Foundation
import MediaTools
import TimelineCore

/// The single MCP catalogue served to the embedded DeepSeek Harness. It joins
/// the 29 pure timeline tools, the 13 media-aware tools and the 2 host tools;
/// the same tool names keep working whichever family owns them.
enum AppAgentToolBridge {
    static let hostToolNames: Set<String> = ["terminal", "web_search"]
    static let bottomLayerToolNames: Set<String> = [
        "index_media_library",
        "search_media_library",
        "get_timeline_transcript",
        "export_hdr_timeline",
        "export_timeline_xml",
        "render_lottie_file",
        "denoise_media_audio",
        "add_transcript_captions",
        "remove_transcript_words",
        "analyze_audio_sync",
        "diarize_timeline",
        "denoise_and_apply_clip"
    ]

    static func descriptors() -> [NLEToolDescriptor] {
        var result = NLEToolBridge.descriptors()
        result.append(contentsOf: MediaToolCatalog.all.map { entry in
            NLEToolDescriptor(
                name: entry.name,
                description: "[\(entry.summary)] \(entry.description)",
                inputSchema: entry.parameters
            )
        })
        result.append(contentsOf: AgentHostToolRunner.definitions.map { definition in
            NLEToolDescriptor(
                name: definition.name,
                description: definition.description,
                inputSchema: definition.parameters
            )
        })
        result.append(contentsOf: bottomLayerDescriptors())
        result.append(contentsOf: AppAgentEditingCatalog.descriptors())
        return result
    }

    // swiftlint:disable:next function_body_length
    private static func bottomLayerDescriptors() -> [NLEToolDescriptor] {
        [
            NLEToolDescriptor(
                name: "index_media_library",
                description: "本机索引素材池（转写 + 画面语义 embedding），不调用云端模型。结果写入本机缓存供语义搜索与时间线转写使用。",
                inputSchema: schema([:])
            ),
            NLEToolDescriptor(
                name: "search_media_library",
                description: "按自然语言语义搜索已索引的本地素材，返回素材名、镜头起止秒与相似度。只读；需先 index_media_library。",
                inputSchema: schema(
                    ["query": ["type": "string"], "top_k": ["type": "integer"]],
                    required: ["query"]
                )
            ),
            NLEToolDescriptor(
                name: "get_timeline_transcript",
                description: "获取当前时间线经修剪/变速后的逐词与分段时间文字（destination 时间）。只读；素材需已有本机转写。",
                inputSchema: schema([:])
            ),
            NLEToolDescriptor(
                name: "export_hdr_timeline",
                description: "把当前时间线导出为 HDR HEVC Main10（HLG 或 PQ，BT.2020）mov；output_path 必须在工程目录内。",
                inputSchema: schema(
                    [
                        "output_path": ["type": "string"],
                        "transfer": ["type": "string", "enum": ["hlg", "pq"]],
                        "width": ["type": "integer"],
                        "height": ["type": "integer"]
                    ],
                    required: ["output_path"]
                )
            ),
            NLEToolDescriptor(
                name: "export_timeline_xml",
                description: "把当前时间线导出为剪辑交换 XML：format=fcpxml（Final Cut Pro FCPXML 1.9）或 xmeml（Premiere）。output_path 必须在工程目录内。",
                inputSchema: schema(
                    [
                        "output_path": ["type": "string"],
                        "format": ["type": "string", "enum": ["fcpxml", "xmeml"]]
                    ],
                    required: ["output_path"]
                )
            ),
            NLEToolDescriptor(
                name: "render_lottie_file",
                description: "把工程目录内的 Lottie/bodymovin JSON 渲染为透明 ProRes 4444 mov；input_path/output_path 必须在工程目录内。",
                inputSchema: schema(
                    ["input_path": ["type": "string"], "output_path": ["type": "string"]],
                    required: ["input_path", "output_path"]
                )
            ),
            NLEToolDescriptor(
                name: "denoise_media_audio",
                description: "用本机谱减法降噪素材音轨并写出 WAV；不修改时间线。input_path 可省略表示第一个已导入素材；路径须在工程目录内或为已导入素材。",
                inputSchema: schema(
                    [
                        "input_path": ["type": "string"],
                        "output_path": ["type": "string"],
                        "strength": ["type": "number"]
                    ],
                    required: ["output_path"]
                )
            ),
            NLEToolDescriptor(
                name: "add_transcript_captions",
                description: "可写：用现有时间线转写生成字幕，在序列顶部新建「字幕」文字轨道并按时间插入文字片段"
                    + "（一次 undo、递增版本、立即保存）。font_size 0.02–0.4（默认 0.055），"
                    + "position_y -0.9–0.9（默认 -0.8 靠下），可选 max_chars_per_line 与 track_name。"
                    + "无转写时返回中文错误且不改时间线；需先索引素材。",
                inputSchema: schema(
                    [
                        "expected_timeline_version": ["type": "integer"],
                        "font_size": ["type": "number", "minimum": 0.02, "maximum": 0.4],
                        "position_y": ["type": "number", "minimum": -0.9, "maximum": 0.9],
                        "max_chars_per_line": ["type": "integer", "minimum": 1],
                        "track_name": ["type": "string"]
                    ],
                    required: ["expected_timeline_version"]
                )
            ),
            NLEToolDescriptor(
                name: "remove_transcript_words",
                description: "可写：按 get_timeline_transcript 的词 id（word_ids，优先）、精确文字（texts）"
                    + "或 destination 时间区间（ranges）从当前序列所有轨道 ripple 删除对应片段区间并闭合音画"
                    + "（一次 undo、递增版本、立即保存）。可调 padding_seconds（默认 0.02，0–0.5）。"
                    + "无匹配返回中文错误且不改时间线。",
                inputSchema: schema(
                    [
                        "expected_timeline_version": ["type": "integer"],
                        "word_ids": ["type": "array", "items": ["type": "string"]],
                        "texts": ["type": "array", "items": ["type": "string"]],
                        "ranges": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "start_seconds": ["type": "number"],
                                    "end_seconds": ["type": "number"]
                                ],
                                "required": ["start_seconds", "end_seconds"]
                            ]
                        ],
                        "padding_seconds": ["type": "number", "minimum": 0, "maximum": 0.5]
                    ],
                    required: ["expected_timeline_version"]
                )
            ),
            NLEToolDescriptor(
                name: "analyze_audio_sync",
                description: "只读：用互相关分析两段已导入音频/视频素材的同步偏移，返回 offset_seconds"
                    + "（正值表示 target 内容比 reference 晚开始，target 应左移）、confidence、"
                    + "suggested_target_shift_seconds 与中文建议。用 reference_asset_id/target_asset_id "
                    + "或 reference_clip_id/target_clip_id 指定，不修改时间线。",
                inputSchema: schema(
                    [
                        "reference_asset_id": ["type": "string"],
                        "reference_clip_id": ["type": "string"],
                        "target_asset_id": ["type": "string"],
                        "target_clip_id": ["type": "string"],
                        "search_range_seconds": ["type": "number"],
                        "minimum_confidence": ["type": "number", "minimum": 0, "maximum": 1]
                    ]
                )
            ),
            NLEToolDescriptor(
                name: "diarize_timeline",
                description: "只读：对当前时间线引用的已导入音视频素材调用本机说话人分离（sidecar diarize），"
                    + "按素材返回 speakers（人数）与 turns[start_seconds/end_seconds/speaker]、失败原因；"
                    + "max_speakers 1–8（默认 4），可选 num_speakers。模型/接口不可用时返回中文错误，不修改时间线。",
                inputSchema: schema(
                    [
                        "max_speakers": ["type": "integer", "minimum": 1, "maximum": 8],
                        "num_speakers": ["type": "integer", "minimum": 1, "maximum": 8]
                    ]
                )
            ),
            NLEToolDescriptor(
                name: "denoise_and_apply_clip",
                description: "可写：对 clip_id（默认当前选中片段）的源素材谱减降噪，WAV 写入工程目录内 output_path"
                    + "（默认 降噪音频-<片段ID前8位>.wav），再作为新音频片段插入新建「降噪音频」轨，"
                    + "从原片段 destination 起点开始并对齐到不超过原片段时长；原视频/音频片段保留。"
                    + "需要 expected_timeline_version，成功递增版本并立即保存；strength 0–1（默认 0.8）。",
                inputSchema: schema(
                    [
                        "expected_timeline_version": ["type": "integer"],
                        "clip_id": ["type": "string"],
                        "output_path": ["type": "string"],
                        "strength": ["type": "number", "minimum": 0, "maximum": 1]
                    ],
                    required: ["expected_timeline_version"]
                )
            )
        ]
    }

    static func schema(
        _ properties: [String: [String: Any]],
        required: [String] = []
    ) -> JSONValue {
        let data = try? JSONSerialization.data(withJSONObject: properties)
        let props = data.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:]
        return .object([
            "type": .string("object"),
            "properties": .object(props),
            "required": .array(required.map(JSONValue.string)),
            "additionalProperties": .bool(false)
        ])
    }

    static var serverInstructions: String {
        NLEToolBridge.serverInstructions + """

        媒体工具（与时间线工具同一服务器）：analyze_music_structure、measure_loudness、\
        measure_audio_levels、normalize_clip_loudness、remove_silence、track_text、track_mask、\
        track_targets、generate_supplemental_clip、plan_creative_edit、apply_creative_edit、\
        generate_3d_text、apply_3d_text。需要媒体路径时直接传 asset_id / clip_id；\
        只读分析工具不修改时间线，其余工具同样需要 expected_timeline_version。

        联网工具：web_search（DeepSeek 搜索）与 terminal（只解析 curl/wget 下载，写入工程目录沙箱，无 shell）。\
        只有当用户在本页打开「允许联网工具」后才会真正执行；未打开时调用会返回错误，\
        请提示用户在 AI 页右上角开启，绝不能声称已经搜索或下载。

        本机能力工具：index_media_library / search_media_library / get_timeline_transcript（本机语义索引、\
        搜索与时间线转写）；export_hdr_timeline / export_timeline_xml / render_lottie_file / denoise_media_audio\
        （HDR 与 XML 交付、Lottie 渲染、音频降噪）；analyze_audio_sync / diarize_timeline（只读音画同步偏移与\
        说话人分离）。这些不经过云端模型，也不修改时间线；输出只能写入当前工程目录。

        可写能力工具：add_transcript_captions（时间线转写 → 顶部「字幕」文字轨）、remove_transcript_words\
        （按词 id/文字/时间区间 ripple 删除并闭合音画）、denoise_and_apply_clip（降噪并插入新「降噪音频」轨，\
        保留原片段）。三者必须携带 expected_timeline_version 且等于当前版本；先索引素材、再用\
        get_timeline_transcript 查看词 id 与时间，删除口播口误/停顿或生成字幕时调用。无转写/无匹配/版本冲突时\
        工具会返回中文错误且不修改时间线，应把错误如实告知用户，不要声称成功。\
        用户说“生成字幕/加字幕”调用 add_transcript_captions；“删掉某个词/这句话/这段口播”调用\
        remove_transcript_words；“给这段音频降噪并放进时间线”调用 denoise_and_apply_clip；\
        “对齐两段音频/谁说话/区分说话人”分别调用 analyze_audio_sync / diarize_timeline。
        """
            + AppAgentEditingCatalog.instructions
    }
}
