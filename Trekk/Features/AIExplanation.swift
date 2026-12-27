import FoundationModels
import SwiftUI

/// Optional plain-language explanation. On-device only (never Private Cloud Compute), and it only rewords
/// figures Trekk already calculated: it gets no transactions, balances or account names of its own.
enum AIExplainer {
    static let enabledKey = "trekk.aiExplanations"

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    static func explain(_ facts: [String]) async throws -> String {
        let session = LanguageModelSession(instructions: """
            You explain personal finance figures in plain, friendly English for someone in Malaysia.
            Use only the facts given. Do not add, change, round or estimate any number, date, rate, fee or transaction.
            Do not give investment or credit advice. If the facts say there is not enough data, say so.
            Answer in at most five short sentences.
            """)
        return try await session.respond(to: facts.joined(separator: "\n")).content
    }
}

struct AIExplanationCard: View {
    let facts: [String]
    @AppStorage(AIExplainer.enabledKey) private var enabled = false
    @State private var text: String?
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Explain with on-device AI").font(Theme.font(.subheadline, weight: .semibold))
                    Text("Optional. Runs on this iPhone. It only rewords the figures above; Trekk does every calculation.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.controlAccent)
            if enabled {
                if !AIExplainer.isAvailable {
                    Text("Apple Intelligence isn't available on this iPhone right now, so there's no AI explanation.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                } else if let text {
                    Text(text).font(Theme.font(.subheadline))
                    Text("AI wording. Check it against the figures above.").font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Button("Explain") { explain() }.font(Theme.font(.subheadline, weight: .semibold))
                    if failed {
                        Text("Couldn't create an explanation. The figures above are unaffected.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
        .onChange(of: facts) { text = nil }
    }

    private func explain() {
        loading = true
        failed = false
        Task {
            do { text = try await AIExplainer.explain(facts) } catch { failed = true }
            loading = false
        }
    }
}
