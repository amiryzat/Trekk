import Foundation
import Testing
@testable import Trekk

struct ReleaseNotesTests {
    @Test func showsOnlyUnacknowledgedIOSReleases() throws {
        let entries = try JSONDecoder().decode([ReleaseNotes].self, from: Data("""
        [
          {"iosBuild":"164","iosVersion":"1.0","improvements":["Current"]},
          {"iosBuild":"162","iosVersion":"1.0","fixes":["Earlier"]},
          {"iosBuild":"163","iosVersion":"1.0","features":["Skipped"]},
          {"androidBuild":91,"androidVersion":"0.18.2","fixes":["Android only"]},
          {"iosBuild":"165","iosVersion":"1.0","features":["Future"]}
        ]
        """.utf8))
        let update = try #require(ReleaseNotes.presentation(entries, version: "1.0", build: 164, after: 162))
        #expect(update.releases.compactMap(\.build) == [164, 163])
        #expect(ReleaseNotes.presentation(entries, version: "1.0", build: 164, after: 164) == nil)
        #expect(ReleaseNotes.presentation(entries, version: "1.0", build: 163, after: 164) == nil)
        #expect(ReleaseNotes.presentation(entries, version: "2.0", build: 164, after: 163) == nil)
        #expect(ReleaseNotes.presentation(entries, version: "1.0", build: 164, after: nil)?.releases.count == 3)
    }
}
