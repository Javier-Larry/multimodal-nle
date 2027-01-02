import AutoEdit
import Foundation
// swiftlint:disable type_body_length

// MCP descriptions for workspace, inspection, layout, skill and preset tools.
enum AppAgentEditingCatalog {
    static let toolNames: Set<String> = [
        "inspect_timeline", "inspect_media", "inspect_color", "capture_frame",
        "manage_project", "move_clips", "remove_clips", "add_clips",
        "swap_clip_media", "copy_clip_settings", "undo_timeline", "redo_timeline",
        "apply_layout", "sync_clips", "manage_clip_links", "add_lottie_overlay",
        "add_word_captions", "list_effect_presets", "apply_effect_preset",
        "read_skill", "manage_skills",
        "get_multicam", "manage_multicam", "change_cam", "search_media", "organize_media",
        "export_project_package", "import_project_package"
    ]

    // swiftlint:disable:next function_body_length
    static func descriptors() -> [NLEToolDescriptor] {
        let object = { (type: String) -> [String: Any] in ["type": type] }
        let number = object("number")
        let integer = object("integer")
        let text = object("string")
        let boolean = object("boolean")
        return [
            NLEToolDescriptor(
                name: "inspect_timeline",
                description: "只读：返回当前工程与全部序列的完整快照，包括帧率、画幅、每条轨道的片段与真实起止秒、素材名、文字样式、动画、调色/效果摘要、链接组与当前选中片段。动手前先看它。",
                inputSchema: AppAgentToolBridge.schema([:])
            ),
            NLEToolDescriptor(
                name: "inspect_media",
                description: "只读：列出工程已导入的素材（asset_id、名称、路径、类型、时长、像素尺寸、被哪些片段引用），可传 asset_id 看单项详情。",
                inputSchema: AppAgentToolBridge.schema(["asset_id": text])
            ),
            NLEToolDescriptor(
                name: "inspect_color",
                description: "只读：用实际合成帧测量当前画面或指定 clip_id/时间点的平均 RGB、亮度、饱和度、偏色与高光/暗部截断，同时返回该片段的调色、LUT、二级限定、蒙版与效果链。调色前后都用它复核。",
                inputSchema: AppAgentToolBridge.schema([
                    "clip_id": text,
                    "time_seconds": number
                ])
            ),
            NLEToolDescriptor(
                name: "capture_frame",
                description: "只读渲染并保存当前序列的一帧为 PNG（output_path 限工程目录内，默认 frames/frame-<秒>.png），返回路径、尺寸和时间点，供你或用户核对画面。",
                inputSchema: AppAgentToolBridge.schema([
                    "clip_id": text,
                    "time_seconds": number,
                    "output_path": text,
                    "width": integer
                ])
            ),
            NLEToolDescriptor(
                name: "manage_project",
        description: "工程与序列管理。action=list_sequences 只读；create_sequence/select_sequence/duplicate_sequence/delete_sequence " +
            "管理序列；import_media 按 paths 导入本地视频/音频/图片并放进时间线；set_frame_rate 改 fps；set_resolution 设置导出画幅宽高（128–7680 " +
            "偶数）。会修改时间线的动作需要 expected_timeline_version。",
                inputSchema: AppAgentToolBridge.schema([
                    "action": ["type": "string", "enum": [
                        "list_sequences", "create_sequence", "select_sequence",
                        "duplicate_sequence", "delete_sequence", "import_media",
                        "set_frame_rate", "set_resolution"
                    ]],
                    "expected_timeline_version": integer,
                    "name": text,
                    "sequence_id": text,
                    "source_sequence_id": text,
                    "paths": ["type": "array", "items": text],
                    "fps": number,
                    "width": integer,
                    "height": integer
                ], required: ["action"])
            ),
            NLEToolDescriptor(
                name: "move_clips",
        description: "可写：把 clip_id 或 clip_ids 按同一时间增量移动到 start_seconds，可同时指定 track_id 换轨。默认 follow_links=true " +
            "时同链接组的伙伴一起移动；如发生重叠或越界会整体失败。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clip_id": text,
                    "clip_ids": ["type": "array", "items": text],
                    "start_seconds": number,
                    "track_id": text,
                    "follow_links": boolean
                ], required: ["expected_timeline_version", "start_seconds"])
            ),
            NLEToolDescriptor(
                name: "remove_clips",
                description: "可写：从时间线移除 clip_id/clip_ids；ripple=true 时用跨轨 ripple 删除闭合所有轨道的空隙，默认 false 仅删除并保留空隙。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clip_id": text,
                    "clip_ids": ["type": "array", "items": text],
                    "ripple": boolean
                ], required: ["expected_timeline_version"])
            ),
            NLEToolDescriptor(
                name: "add_clips",
        description: "可写：批量加入已导入素材的片段。clips 每项：asset_id、可选 track_id/start_seconds/source_in_seconds/duration_seconds/mode(" +
            "insert|overwrite|append，默认 append)。未指定轨道时视频/图片放 V1、纯音频放 A1，必要时自动建轨。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clips": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "asset_id": text,
                                "track_id": text,
                                "start_seconds": number,
                                "source_in_seconds": number,
                                "duration_seconds": number,
                                "mode": ["type": "string", "enum": ["insert", "overwrite", "append"]]
                            ],
                            "required": ["asset_id"],
                            "additionalProperties": false
                        ]
                    ]
                ], required: ["expected_timeline_version", "clips"])
            ),
            NLEToolDescriptor(
                name: "swap_clip_media",
                description: "可写：把现有 clip_id 的画面来源换成另一个已导入 asset_id，保留位置、时长与大多数样式；keep_duration=false 时改用新素材全长（从 source_in_seconds 起）。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clip_id": text,
                    "asset_id": text,
                    "keep_duration": boolean,
                    "source_in_seconds": number
                ], required: ["expected_timeline_version", "clip_id", "asset_id"])
            ),
            NLEToolDescriptor(
                name: "copy_clip_settings",
                description: "可写：把 source_clip_id 的视觉与风格设置（变换、混合、动画、音频、调色、LUT、二级、蒙版、效果、文字样式）复制到 target_clip_ids，保留目标素材、位置与时长。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "source_clip_id": text,
                    "target_clip_ids": ["type": "array", "items": text]
                ], required: ["expected_timeline_version", "source_clip_id", "target_clip_ids"])
            ),
            NLEToolDescriptor(
                name: "undo_timeline",
                description: "可写：撤销最近的 AI/用户时间线编辑（steps 默认 1，最多 20），同步递增时间线版本并立即保存。expected_timeline_version 必须等于当前版本。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "steps": integer
                ], required: ["expected_timeline_version"])
            ),
            NLEToolDescriptor(
                name: "redo_timeline",
                description: "可写：重做最近撤销的编辑（steps 默认 1，最多 20），同步递增时间线版本并立即保存。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "steps": integer
                ], required: ["expected_timeline_version"])
            ),
            NLEToolDescriptor(
                name: "apply_layout",
        description: "可写：用 clip_ids 排出画面布局。preset：split_vertical（左右各半）、split_horizontal（上下各半）、pip_bottom_right、" +
            "pip_top_right、grid_2x2。只改各片段 transform，不动时间与调色；可调 gap（默认 0.02）。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clip_ids": ["type": "array", "items": text],
                    "preset": ["type": "string", "enum": [
                        "split_vertical", "split_horizontal",
                        "pip_bottom_right", "pip_top_right", "grid_2x2"
                    ]],
                    "gap": number
                ], required: ["expected_timeline_version", "clip_ids", "preset"])
            ),
            NLEToolDescriptor(
                name: "sync_clips",
        description: "可写：把 clip_ids 的时间对齐到 reference_clip_id。align：start/end/center 按目标片段起止或中点对齐；source_start 按素材入点对齐。" +
            "link=true 时把参与片段加入同一链接组。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "reference_clip_id": text,
                    "clip_ids": ["type": "array", "items": text],
                    "align": ["type": "string", "enum": ["start", "end", "center", "source_start"]],
                    "link": boolean
                ], required: ["expected_timeline_version", "reference_clip_id", "clip_ids"])
            ),
            NLEToolDescriptor(
                name: "manage_clip_links",
        description: "可写：管理片段链接组。action=link 把 clip_ids 设成同一新链接组（至少 2 个）；unlink 解除组（对组内片段全部解除需列出全部，传 group_id 也可）；list " +
            "只读列出当前所有链接组。",
                inputSchema: AppAgentToolBridge.schema([
                    "action": ["type": "string", "enum": ["link", "unlink", "list"]],
                    "expected_timeline_version": integer,
                    "clip_ids": ["type": "array", "items": text],
                    "group_id": text
                ], required: ["action"])
            ),
            NLEToolDescriptor(
                name: "add_lottie_overlay",
        description: "可写：把工程目录内的 Lottie JSON 渲染为透明 ProRes 4444 mov，并作为新片段插入顶部视频轨（默认从 0 秒开始、时长取动画或 duration_seconds，默认轨道名 " +
            "Lottie 叠加）。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "input_path": text,
                    "output_path": text,
                    "start_seconds": number,
                    "duration_seconds": number
                ], required: ["expected_timeline_version", "input_path"])
            ),
            NLEToolDescriptor(
                name: "add_word_captions",
        description: "可写：用现有时间线转写生成逐词字幕，template 可选 pop/typewriter/karaoke/bounce/fade；从底部新字幕轨起逐词显示并带对应动画。没有转写时先用 " +
            "index_media_library。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "template": ["type": "string", "enum": ["pop", "typewriter", "karaoke", "bounce", "fade"]],
                    "font_size": number,
                    "position_y": number,
                    "max_words_per_line": integer,
                    "track_name": text
                ], required: ["expected_timeline_version"])
            ),
            NLEToolDescriptor(
                name: "list_effect_presets",
                description: "只读：列出内置效果预设（id、名称、分类、包含的效果与参数），可传 query 搜索名称或分类。",
                inputSchema: AppAgentToolBridge.schema(["query": text])
            ),
            NLEToolDescriptor(
                name: "apply_effect_preset",
        description: "可写：把内置效果预设应用到 clip_id（默认当前选中片段），mode 默认 replace，可选 append。调用前先 list_effect_presets 取 preset_id，再 " +
            "list_effect_presets 不能确认的参数不要猜。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "preset_id": text,
                    "clip_id": text,
                    "mode": ["type": "string", "enum": ["replace", "append"]]
                ], required: ["expected_timeline_version", "preset_id"])
            ),
            NLEToolDescriptor(
                name: "read_skill",
                description: "只读：读取剪辑技能库中某个 SKILL.md 的完整正文与来源路径。技能由 DSH 自动发现，也可以从此处按名字读取。",
                inputSchema: AppAgentToolBridge.schema(["name": text], required: ["name"])
            ),
            NLEToolDescriptor(
                name: "manage_skills",
        description: "管理剪辑技能库。action=list/read/save/delete。save 需要 kebab-case 的 name、description（≤500 字）与 Markdown body；" +
            "内置技能只读，自定义技能保存后 Harness 可直接通过原生 skill 机制发现。",
                inputSchema: AppAgentToolBridge.schema([
                    "action": ["type": "string", "enum": ["list", "read", "save", "delete"]],
                    "name": text,
                    "description": text,
                    "body": text
                ], required: ["action"])
            ),
            NLEToolDescriptor(
                name: "get_multicam",
                description: "只读：列出当前序列的多机位组（同一 link_group_id 下、位于不同视频轨的至少两个画面片段），返回每个机位的 clip_id、轨道、素材和起止时间，以及当前可见的激活机位。可传 group_id 只看一组。",
                inputSchema: AppAgentToolBridge.schema(["group_id": text])
            ),
            NLEToolDescriptor(
                name: "manage_multicam",
                description: "管理多机位组。create 可从 angles（至少两个机位：asset_id、可选 source_in_seconds/"
                    + "duration_seconds，配 start_seconds）新建独立机位轨道与片段，或把 clip_ids（不同视频轨、时长一致且各自独占轨道）链接成组；"
                    + "set_active 用 clip_id 切换当前机位；unlink 解除组并恢复轨道可见。会修改时间线，需要 expected_timeline_version。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "action": ["type": "string", "enum": ["create", "set_active", "unlink"]],
                    "group_id": text,
                    "clip_id": text,
                    "clip_ids": ["type": "array", "items": text],
                    "start_seconds": number,
                    "angles": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "asset_id": text,
                                "source_in_seconds": number,
                                "duration_seconds": number
                            ],
                            "required": ["asset_id"],
                            "additionalProperties": false
                        ]
                    ]
                ], required: ["expected_timeline_version", "action"])
            ),
            NLEToolDescriptor(
                name: "change_cam",
                description: "可写：切换多机位当前机位。传 clip_id 指向想显示的机位片段，同组其他机位轨道会被隐藏，"
                    + "目标轨道显示；整组共享同一时间范围，属于一次可撤销编辑。需要 expected_timeline_version。"
                    + "先用 get_multicam 查看可用 clip_id。",
                inputSchema: AppAgentToolBridge.schema([
                    "expected_timeline_version": integer,
                    "clip_id": text
                ], required: ["expected_timeline_version", "clip_id"])
            ),
            NLEToolDescriptor(
                name: "search_media",
                description: "只读：用自然语言在本机已索引的素材库中搜索画面/口播镜头，返回匹配的 asset_id、名称、"
                    + "源素材起止秒、相似度和当前序列中引用该素材的片段位置。query 例如「海浪 礁石 航拍」，"
                    + "可选 top_k（1–20，默认 8）。搜索前需先索引素材（index_media_library 或能力中心）。",
                inputSchema: AppAgentToolBridge.schema([
                    "query": text,
                    "top_k": integer
                ], required: ["query"])
            ),
            NLEToolDescriptor(
                name: "organize_media",
                description: "整理工程目录内的已导入素材文件：rename 用 name 重命名；move 用 folder 移动到工程目录内的相对子目录；"
                    + "delete 删除未被任何时间线片段引用的素材。只接受当前工程目录内的文件，拒绝覆盖已有文件和路径穿越；"
                    + "文件操作不进入时间线 undo，执行前先确认。成功后同步更新素材 URL 并保存工程。",
                inputSchema: AppAgentToolBridge.schema([
                    "asset_id": text,
                    "action": ["type": "string", "enum": ["rename", "move", "delete"]],
                    "name": text,
                    "folder": text
                ], required: ["asset_id", "action"])
            ),
            NLEToolDescriptor(
                name: "export_project_package",
                description: "只读：把当前工程和所有可访问的引用素材复制为自包含的 .mnlepackage 文件夹"
                    + "（Project.mnle + Media/），放在当前工程目录内，供备份或换机打开。可选 output_name 指定包名"
                    + "（不含路径）；不会修改当前时间线或保存路径。",
                inputSchema: AppAgentToolBridge.schema(["output_name": text])
            ),
            NLEToolDescriptor(
                name: "import_project_package",
                description: "打开当前工程目录内的 .mnlepackage：读取 Project.mnle，并从包的 Media 目录补链失效素材，"
                    + "替换当前打开的项目与素材表；属于打开工程操作，不递增当前时间线版本。"
                    + "需要 package_path（绝对路径或相对工程目录）。",
                inputSchema: AppAgentToolBridge.schema(["package_path": text], required: ["package_path"])
            )
        ]
    }

    static var instructions: String {
        """

        工作区与画面：先 inspect_timeline 获取 clip_id、轨道、版本、画幅与样式，再动手；
        需要判断画面时调用 inspect_color，需要留下可查看证据时调用 capture_frame。
        不要凭提示词或文件名想象画面。
        inspect_timeline / inspect_media / inspect_color / capture_frame / list_effect_presets
        / manage_clip_links(list) / manage_project(list_sequences) / read_skill(及 manage_skills list/read)
        / get_multicam / search_media / export_project_package / import_project_package 只读，不递增版本。

        工程与片段：manage_project 建/切/复制/删除序列、导入本地素材、改 fps 与导出画幅；
        add_clips 批量加片段，move_clips 显式移动（默认同链接组一起移动），remove_clips 删除（可选 ripple），swap_clip_media 换素材，
        copy_clip_settings 复制样式，undo_timeline / redo_timeline 可撤销与重做。
        apply_layout 做分屏/PiP/网格，sync_clips 对齐多机位，manage_clip_links 管理链接组。
        多机位组用 manage_multicam(create/set_active/unlink) 与 change_cam 管理：先 get_multicam 看机位 clip_id，
        change_cam 切当前机位；机位轨道须各自独立，切换整组生效。search_media 按画面语义找镜头，再配合 add_clips 或 swap_clip_media 使用。
        素材整理用 organize_media（仅工程目录内、rename/move/delete 同步更新引用，不进 undo）；交付备份用 export_project_package / import_project_package。
        所有可写工具必须带 expected_timeline_version，成功一次递增一次并立即保存。

        交付与动效：add_lottie_overlay 渲染 Lottie JSON 并插入顶部轨道；
        add_word_captions 用时间线转写生成逐词字幕动画（pop/typewriter/karaoke/bounce/fade）；
        list_effect_presets 列出内置效果预设，apply_effect_preset 应用到片段。
        需要转写时先 index_media_library。

        剪辑技能：技能库同时同步到 Harness 的 DSH_HOME/skills，原生 skill 工具可发现；
        也可以用 read_skill 读取、manage_skills 保存/删除自定义技能。
        内置技能覆盖调色、字幕样式、口播粗剪、多机位、从时间线反推技能。
        遇到流程性任务先加载对应技能。
        """
    }
}
// swiftlint:enable type_body_length
