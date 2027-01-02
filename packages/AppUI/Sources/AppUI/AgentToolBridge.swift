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
        "denoise_media_audio"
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
            )
        ]
    }

    private static func schema(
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
        （HDR 与 XML 交付、Lottie 渲染、音频降噪）。它们不经过云端模型，也不修改时间线；\
        输出只能写入当前工程目录。用户说“导出 HDR / 给 Premiere / 搜素材 / 看时间线文字”时优先调用这些工具。
        """
    }
}
