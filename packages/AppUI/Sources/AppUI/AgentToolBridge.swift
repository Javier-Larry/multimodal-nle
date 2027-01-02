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
        return result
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
        """
    }
}
