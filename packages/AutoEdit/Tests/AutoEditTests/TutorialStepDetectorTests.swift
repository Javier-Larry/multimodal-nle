import Testing
@testable import AutoEdit

@Suite("Tutorial step detection")
struct TutorialStepDetectorTests {
    @Test("explicit markers win over the fixed cadence")
    func markers() {
        let indices = TutorialStepDetector.indices(
            texts: [
                "首先打开相机菜单。",
                "这里讲一下参数。",
                "然后切换对焦模式。",
                "最后拍一张测试。"
            ]
        )
        #expect(indices == [0, 2, 3])
    }

    @Test("unmarked scripts fall back to every third sentence")
    func fallback() {
        let texts = (0..<7).map { "第 \($0) 句普通说明。" }
        #expect(TutorialStepDetector.indices(texts: texts) == [0, 3, 6])
    }
}
