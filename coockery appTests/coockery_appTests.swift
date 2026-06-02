import Testing
@testable import coockery_app

struct CokkeryTestsRoot {
    @Test func sanity() {
        #expect(1 + 1 == 2)
    }
}
