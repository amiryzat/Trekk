import SwiftUI

struct ReleaseNotes: Decodable {
    let iosBuild: String
    let iosVersion: String
    var features: [String] = []
    var improvements: [String] = []
    var fixes: [String] = []

    static var current: Self? {
        let bundle = Bundle.main
        guard let file = bundle.url(forResource: "releases", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let notes = try? JSONDecoder().decode([Self].self, from: data) else { return nil }
        return notes.first {
            $0.iosBuild == bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String &&
            $0.iosVersion == bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        }
    }

    var sections: [(String, [String])] {
        [("New features", features), ("Improvements", improvements), ("Fixes", fixes)].filter { !$0.1.isEmpty }
    }

    var summary: String {
        ([ "Build \(iosBuild)" ] + [
            (features.count, "feature"), (improvements.count, "improvement"), (fixes.count, "fix")
        ].compactMap { count, name in
            count > 0 ? "\(count) \(name)\(count == 1 ? "" : name == "fix" ? "es" : "s")" : nil
        }).joined(separator: " · ")
    }

    init(from decoder: Decoder) throws {
        enum Key: String, CodingKey { case iosBuild, iosVersion, features, improvements, fixes }
        let values = try decoder.container(keyedBy: Key.self)
        iosBuild = try values.decodeIfPresent(String.self, forKey: .iosBuild) ?? ""
        iosVersion = try values.decodeIfPresent(String.self, forKey: .iosVersion) ?? ""
        features = try values.decodeIfPresent([String].self, forKey: .features) ?? []
        improvements = try values.decodeIfPresent([String].self, forKey: .improvements) ?? []
        fixes = try values.decodeIfPresent([String].self, forKey: .fixes) ?? []
    }
}

struct ReleaseNotesView: View {
    var body: some View {
        List {
            if let notes = ReleaseNotes.current {
                Text("Version \(notes.iosVersion) · Build \(notes.iosBuild)")
                ForEach(notes.sections, id: \.0) { section in
                    Section(section.0) {
                        ForEach(section.1, id: \.self) { Text($0) }
                    }
                }
            } else {
                Text("No release notes for this build.")
            }
        }
        .navigationTitle("What's New")
    }
}
