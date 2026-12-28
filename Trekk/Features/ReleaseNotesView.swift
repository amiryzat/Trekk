import SwiftUI

struct ReleaseNotes: Decodable {
    private static let acknowledgementKey = "trekk.update.acknowledged"
    private static let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    let iosBuild: String?
    let iosVersion: String?
    let features: [String]?
    let improvements: [String]?
    let fixes: [String]?

    var build: Int? { iosBuild.flatMap(Int.init) }

    struct Presentation: Identifiable {
        let id: Int
        let version: String
        let releases: [ReleaseNotes]
    }

    static func seedAcknowledgement(_ defaults: UserDefaults) {
        guard defaults.object(forKey: acknowledgementKey) == nil, let build else { return }
        let previous = defaults.string(forKey: "trekk.build").flatMap(Int.init)
        acknowledge(previous ?? build, on: defaults)
    }

    static func acknowledge(_ build: Int, on defaults: UserDefaults) {
        defaults.set(max(build, defaults.integer(forKey: acknowledgementKey)), forKey: acknowledgementKey)
    }

    static func presentation(on defaults: UserDefaults? = nil) -> Presentation? {
        guard let build, let file = Bundle.main.url(forResource: "releases", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let entries = try? JSONDecoder().decode([Self].self, from: data) else { return nil }
        return presentation(entries, version: version, build: build, after: defaults?.integer(forKey: acknowledgementKey))
    }

    static func presentation(_ entries: [Self], version: String, build: Int, after acknowledged: Int?) -> Presentation? {
        guard build > (acknowledged ?? 0),
              let current = entries.first(where: { $0.build == build && $0.iosVersion == version }) else { return nil }
        let previous = acknowledged ?? 0
        let earlier = entries.filter { entry in
            guard let number = entry.build else { return false }
            return number > previous && number < build && entry.iosVersion?.isEmpty == false
        }.sorted { ($0.build ?? 0) > ($1.build ?? 0) }
        return Presentation(id: build, version: version, releases: [current] + earlier)
    }

    var sections: [(title: String, icon: String, entries: [String])] {
        [("New features", "sparkles", features ?? []), ("Improvements", "arrow.up.right", improvements ?? []),
         ("Fixes", "checkmark", fixes ?? [])].filter { !$0.2.isEmpty }
    }
}

struct ReleaseNotesView: View {
    var presentation = ReleaseNotes.presentation()
    var done: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 8) {
                    TrekkMark().fill(Theme.text)
                        .frame(width: 33, height: 33)
                        .frame(width: 68, height: 68)
                        .background(Theme.card, in: .rect(cornerRadius: 18))
                        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline) }
                        .accessibilityHidden(true)
                    Text("What's New").font(Theme.font(.largeTitle, weight: .bold)).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    if let presentation {
                        Text("Version \(presentation.version) · Build \(presentation.id)")
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                if let presentation {
                    ForEach(presentation.releases, id: \.iosBuild) { release in
                        if release.build != presentation.id, let build = release.build {
                            Text("Build \(build)").font(Theme.font(.headline)).foregroundStyle(Theme.muted)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(release.sections, id: \.title) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                Label(section.title, systemImage: section.icon)
                                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.apricot)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(section.entries.indices, id: \.self) { index in
                                    Text(section.entries[index]).foregroundStyle(Theme.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card, in: .rect(cornerRadius: 18))
                        }
                    }
                }
            }
            .frame(maxWidth: 520)
            .padding(20)
            .padding(.top, 12)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if let done { BottomButton("Continue", action: done) }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }
}
