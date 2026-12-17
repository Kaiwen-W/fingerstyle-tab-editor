import Testing

@testable import TabKit

@Suite struct ScaffoldTests {
    @Test func engineReportsItsVersion() {
        #expect(TabKit.version == "0.1.0")
    }
}
