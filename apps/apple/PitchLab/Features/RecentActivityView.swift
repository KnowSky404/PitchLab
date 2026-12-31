import PitchLabCore
import SwiftUI

struct RecentActivityView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type

    let openHistory: () -> Void

    var body: some View {
        let activity = history.recentActivity(vocals: vocals, sceneActive: phase == .active)
        VStack(alignment: .leading, spacing: 10) {
            let header = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
            header {
                Text("Recent training", tableName: "RecentActivity")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(activity?.recent.isEmpty == false ? "recent-training" : "recent-heading")
                if !type.isAccessibilitySize { Spacer(minLength: 8) }
                Button(action: openHistory) {
                    HStack(spacing: 5) {
                        Text("All history")
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.pitch)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-history")
            }
            VStack(alignment: .leading, spacing: 10) {
                if let activity, !activity.recent.isEmpty {
                    Text("Saved sessions · \(activity.savedCount)", tableName: "RecentActivity")
                        .font(.subheadline.weight(.medium))
                        .accessibilityIdentifier("recent-count")
                    ForEach(activity.recent) { item in
                        row(item, latest: item.id == activity.latestAssessment?.id)
                        if item.id != activity.recent.last?.id { Divider().overlay(Color.pitchRule) }
                    }
                    Text("Apple scores on this device, including imports, and saved vocal results. Excludes iCloud and shared history.",
                         tableName: "RecentActivity")
                        .font(.footnote)
                        .foregroundStyle(Color.pitchMuted)
                } else if activity != nil {
                    Text("No sessions yet")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.pitchMuted)
                        .accessibilityIdentifier("recent-empty")
                    Text("Finish a Pitch Direction round to see your results here.")
                        .font(.subheadline)
                        .foregroundStyle(Color.pitchMuted)
                } else {
                    Text("Recent training is unavailable.")
                        .font(.subheadline)
                        .foregroundStyle(Color.pitchMuted)
                        .accessibilityIdentifier("recent-unavailable")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pitchPanel(corner: 16)
            .privacySensitive()
            if let activity, let assessment = activity.latestAssessment,
               !activity.recent.contains(where: { $0.id == assessment.id }) {
                // This remains separately reachable, but is never a fourth
                // visible row in the recent-session list.
                LatestAssessmentDisclosure {
                    row(assessment, latest: true)
                        .padding(.bottom, 12)
                }
                .id(assessment.id)
                .padding(.horizontal, 16)
                .pitchPanel(corner: 16)
                .privacySensitive()
            }
            if !vocals.visibleSummaries.isEmpty, activity?.recent.isEmpty == false,
               let scope = history.activityScope(vocals: vocals, sceneActive: phase == .active) {
                HomeVocalView(scope: scope, revision: vocals.revision)
                    .id([scope, vocals.revision])
                    .padding(.horizontal, 16)
                    .pitchPanel(corner: 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: RecentActivity.Item, latest: Bool) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            if !type.isAccessibilitySize {
                Image(systemName: symbol(item.kind))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.pitch)
                    .frame(width: 34, height: 34)
                    .background(Color.pitchSelection, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                if latest {
                    Text("Latest assessment", tableName: "RecentActivity")
                        .font(.caption.bold())
                        .foregroundStyle(Color.pitch)
                }
                Text(title(item.kind), tableName: "RecentActivity")
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Completed \(item.completedAt, format: .dateTime.year().month().day().hour().minute())",
                     tableName: "RecentActivity")
                    .font(.caption)
                    .foregroundStyle(Color.pitchMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if case .vocal = item.kind {
                    scoreText(item)
                        .font(.caption.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if case .direction(_, let level) = item.kind, let score = item.score {
                VStack(alignment: type.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                    Text(verbatim: "\(score.successes)/\(item.total)")
                        .font(.headline)
                        .monospacedDigit()
                    Text("\(level) cents")
                        .font(.caption)
                        .foregroundStyle(Color.pitchMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(scoreText(item))
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(latest ? "recent-assessment" : "recent-session")
    }

    private func scoreText(_ item: RecentActivity.Item) -> Text {
        guard let score = item.score else {
            return Text("No measurable trials", tableName: "RecentActivity")
        }
        switch item.kind {
        case .direction(_, let level):
            return Text("\(level) cents · \(score.successes) of \(item.total) correct", tableName: "RecentActivity")
        case .vocal:
            return Text("Successful \(score.successes) · Measurable \(score.measurable) · Total \(item.total)",
                        tableName: "RecentActivity")
        }
    }

    private func symbol(_ kind: RecentActivity.Item.Kind) -> String {
        switch kind {
        case .direction: "arrow.up.arrow.down"
        case .vocal(.control): "waveform.path"
        case .vocal: "mic"
        }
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

/// Keeps the expanded row independently discoverable in the accessibility
/// tree; a DisclosureGroup-wide identifier propagates to its descendants.
private struct LatestAssessmentDisclosure<Content: View>: View {
    @State private var expanded = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text("Latest assessment", tableName: "RecentActivity")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.pitch)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? Text("Expanded", tableName: "RecentActivity") : Text("Collapsed", tableName: "RecentActivity"))
            .accessibilityIdentifier("latest-assessment-overview")
            if expanded { content() }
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
