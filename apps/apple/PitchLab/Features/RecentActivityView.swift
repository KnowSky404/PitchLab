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
            if !vocals.visibleSummaries.isEmpty,
               let scope = history.activityScope(vocals: vocals, sceneActive: phase == .active) {
                HomeVocalView(scope: scope, revision: vocals.revision)
                    .id([scope, vocals.revision])
            }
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

private struct HomeVocalView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    let scope: UUID
    let revision: UUID
    @State private var overview: VocalOverview?
    @State private var failed = false
    @State private var visible = false

    private var current: Bool {
        visible && vocals.revision == revision &&
            history.activityScope(vocals: vocals, sceneActive: phase == .active) == scope
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                guard current else { return }
                if overview == nil {
                    do {
                        overview = try VocalOverview(history: vocals, revision: revision)
                        failed = false
                    } catch { failed = true }
                } else { overview = nil }
            } label: {
                HStack {
                    Text("Vocal performance", tableName: "VocalConditions")
                        .font(.headline)
                    Spacer()
                    Image(systemName: overview == nil ? "chevron.down" : "chevron.up")
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .foregroundStyle(Color.pitch)
            .accessibilityValue(overview == nil ? Text("Collapsed", tableName: "RecentActivity")
                                : Text("Expanded", tableName: "RecentActivity"))
            .accessibilityIdentifier("home-vocal")
            if current, let overview {
                content(overview)
            } else if current && failed {
                Text("Couldn’t verify all saved fields. No comparison is available.", tableName: "VocalConditions")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .privacySensitive()
        .onAppear { visible = true }
        .onDisappear { visible = false; overview = nil; failed = false }
    }

    @ViewBuilder private func content(_ data: VocalOverview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if data.groups.isEmpty {
                Text("No sessions have enough matching evidence. Check the exclusions below.", tableName: "VocalConditions")
                    .accessibilityIdentifier("home-vocal-ineligible")
            } else {
                Text("Up to three recent groups on this device. See History for all groups and feedback comparisons.", tableName: "RecentActivity")
                Text("Up to five recent sessions per group, oldest first. Settings, feedback, replay and conditions must match.", tableName: "VocalConditions")
                Text("Voiced time includes every response. Success and means use scored responses with available values. A dash means no data.", tableName: "VocalConditions")
            }
            if data.missingSetup > 0 {
                Text("No saved setup: \(data.missingSetup)", tableName: "VocalConditions")
            }
            if data.missingConditions > 0 {
                Text("Incomplete environment: \(data.missingConditions)", tableName: "VocalConditions")
            }
            if data.mixedRates > 0 {
                Text("Input rate changed: \(data.mixedRates)", tableName: "VocalConditions")
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.pitchMuted)
        ForEach(data.groups.indices, id: \.self) { index in
            let group = data.groups[index]
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Group \(index + 1) · n=\(group.sessions)", tableName: "VocalConditions")
                    .font(.headline)
                VocalTrendHeading(trend: group)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-vocal-group-\(index)")
            ForEach(group.points.indices, id: \.self) { position in
                VStack(alignment: .leading, spacing: 8) {
                    VocalPointView(point: group.points[position], control: group.mode == .control)
                }
                .font(.subheadline)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-vocal-point-\(index)-\(position)")
            }
        }
    }
}
