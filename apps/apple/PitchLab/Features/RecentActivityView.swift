import PitchLabCore
import SwiftUI

struct RecentActivityView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if let activity = history.recentActivity(vocals: vocals, sceneActive: phase == .active),
           !activity.recent.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent training", tableName: "RecentActivity")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("recent-training")
                Text("Saved sessions · \(activity.savedCount)", tableName: "RecentActivity")
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("recent-count")
                Text("Apple scores on this device, including imports, and saved vocal results. Excludes iCloud and shared history.",
                     tableName: "RecentActivity")
                    .font(.footnote)
                    .foregroundStyle(Color.pitchMuted)
                ForEach(activity.recent) { item in
                    row(item, latest: item.id == activity.latestAssessment?.id)
                }
                if let assessment = activity.latestAssessment,
                   !activity.recent.contains(where: { $0.id == assessment.id }) {
                    Divider()
                    row(assessment, latest: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .privacySensitive()
        }
    }

    private func row(_ item: RecentActivity.Item, latest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if latest {
                Text("Latest assessment", tableName: "RecentActivity")
                    .font(.caption.bold())
                    .foregroundStyle(Color.pitch)
            }
            Text(title(item.kind), tableName: "RecentActivity")
                .fontWeight(.semibold)
            Text("Completed \(item.completedAt, format: .dateTime.year().month().day().hour().minute())",
                 tableName: "RecentActivity")
                .foregroundStyle(Color.pitchMuted)
            if let score = item.score {
                switch item.kind {
                case .direction(_, let level):
                    Text("\(level) cents · \(score.successes) of \(item.total) correct", tableName: "RecentActivity")
                case .vocal:
                    Text("Successful \(score.successes) · Measurable \(score.measurable) · Total \(item.total)",
                         tableName: "RecentActivity")
                }
            } else {
                Text("No measurable trials", tableName: "RecentActivity")
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(latest ? "recent-assessment" : "recent-session")
    }

    private func title(_ kind: RecentActivity.Item.Kind) -> LocalizedStringKey {
        switch kind {
        case .direction(.practice, _): "Pitch Direction · Practice"
        case .direction(.assessment, _): "Pitch Direction · Assessment"
        case .vocal(.control): "Pitch Control · Practice"
        case .vocal(.guided): "Vocal Pitch Matching · Guided practice"
        case .vocal(.delayed): "Vocal Pitch Matching · Delayed practice"
        case .vocal(.unassisted): "Vocal Pitch Matching · Unassisted assessment"
        }
    }
}
