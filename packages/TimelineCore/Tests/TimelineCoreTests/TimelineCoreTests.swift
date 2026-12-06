import Testing
@testable import TimelineCore

@Test func packageLoads() {
    #expect(TimelineCore.version == "0.1.0")
    #expect(TimelineCore.versionString() == "0.1.0")
}
