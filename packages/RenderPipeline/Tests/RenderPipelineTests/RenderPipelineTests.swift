import Testing
@testable import RenderPipeline

@Test func packageLoads() {
    #expect(RenderPipeline.version == "0.1.0")
    #expect(RenderPipeline.timelineVersion == "0.1.0")
}
