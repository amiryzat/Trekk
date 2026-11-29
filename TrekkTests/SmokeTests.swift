import Testing

@Suite("Smoke")
struct SmokeTests {
    @Test func testTargetRuns() {
        #expect(1 + 1 == 2)
    }
}
