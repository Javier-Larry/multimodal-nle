import SwiftUI

/// Feature map and shortcuts. Only lists things that actually work.
struct HelpPanelView: View {
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    shortcuts
                    featureMap
                    limits
                }
                .padding(18)
            }
        }
        .frame(width: 560, height: 560)
        .background(EditorPalette.background)
    }

    private var header: some View {
        HStack {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(EditorPalette.accent)
            Text("怎么用")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button("关闭", action: onClose)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var shortcuts: some View {
        section("快捷键") {
            row("空格", "播放 / 暂停")
            row("⌘Z / ⇧⌘Z", "撤销 / 重做")
            row("⌘B", "在播放头分割")
            row("⌫", "删除选中片段并收起间隙")
            row("M", "在播放头添加标记")
            row("鼠标滚轮 / 双指", "平移时间轴；捏合缩放")
        }
    }

    private var featureMap: some View {
        section("功能地图") {
            row("图片 / 贴纸", "导入图片、顶部「贴纸」或属性「基本」；默认 3 秒，可拖边缘延长")
            row("文字", "顶部「文字」→ 内容/字体/颜色/描边/背景，可再编辑")
            row("3D 标题", "命令行 nle-text3d 或媒体工具 generate_3d_text / apply_3d_text（SceneKit → 透明 ProRes 4444 .mov）")
            row("变速", "选中片段 → 工具条「变速」或属性「基本」")
            row("动画", "选中片段 → 工具条「动画」→ 预设或手动 K 帧 / 曲线")
            row("画面防抖", "动画 tab → 分析并生成防抖关键帧（需要真实视频）")
            row("文字追踪", "选中文字片段 → 动画 tab → 选人脸/中心点/自定义矩形，生成位置关键帧")
            row("遮罩跟踪", "属性「遮罩」→ 跟踪人脸，生成路径关键帧")
            row("RGB 曲线", "属性「调色」→ RGB 曲线，点空白加控制点并拖动")
            row("静音删除 / 响度", "音频 tab → 删除静音（ripple）/ 衰减到 -14 LUFS；音频页响度表")
            row("调色 / LUT / 二级限定器", "顶部「调色」页，或属性「调色」；二级限定器按 HSL 圈定区域调色")
            row("响度表", "音频页混音面板 → 测量响度（EBU R128，LUFS/真峰值/LRA）")
            row("抠像", "属性「抠像」→ 开启 → 绿幕/蓝幕或屏幕取色")
            row("遮罩", "属性「遮罩」→ 矩形/三角形/椭圆")
            row("转场", "两段相邻 → 属性「基本」→ 出点转场")
            row("嵌套序列", "媒体池「序列」→ 新建 / 插入；双击嵌套片段进入，面包屑返回")
            row("音量 / 淡化 / 交叉淡化", "属性「音频」；转场时音频自动等功率交叉淡化")
            row("音频电平表", "播放条右侧双条实时峰值")
            row("导出", "右上角橙色「导出」→ 交付页")
            row("工程", "右上角「⋯」或启动页最近工程")
        }
    }

    private var limits: some View {
        section("还没做的功能") {
            Text("标题模板、特效库、滤镜预设、多机位、Fusion/Fairlight、节点图、色轮、镜头匹配自动化；嵌套片段本身的变换/转场；时间轴内实时参数化的 3D/VFX 图层。\n这些没有放按钮，避免点了没反应。")
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(EditorPalette.secondaryText)
                .textCase(.uppercase)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9).fill(EditorPalette.panel)
        )
    }

    private func row(_ left: String, _ right: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(left)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(EditorPalette.accent)
                .frame(width: 110, alignment: .leading)
            Text(right)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
