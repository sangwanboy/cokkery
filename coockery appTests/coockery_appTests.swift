import Testing
@testable import coockery_app

struct CokkeryTestsRoot {
    @Test func sanity() {
        #expect(1 + 1 == 2)
    }

    // WP2: verify all custom fonts registered via UIAppFonts are visible to UIKit.
    // The test process is app-hosted (TEST_HOST), so UIAppFonts-registered fonts ARE
    // visible to UIFont here — this catches filename/PostScript-name divergences.
    @Test func allCustomFontsRegister() {
        #expect(FontAudit.missingFonts().isEmpty)
    }
}
