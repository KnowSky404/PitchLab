import Foundation
import Observation
import PitchLabCore

/// Transient permission and one-use intent per visible screen. Only this
/// presentation layer holds a review. The shared library caches no records.
@MainActor @Observable
final class ComparisonAccess {
    typealias Row = ComparisonRecord
    enum Notice { case present, saved, updated, invalid, conflict, capacity, uncertain, destination }

    let library: ComparisonLibrary
    private(set) var token = UUID()
    private(set) var snapshot: ComparisonLibrary.Snapshot?
    private(set) var plan: ComparisonLibrary.Plan?
    private(set) var exercise: ComparisonRound.Exercise?
    private(set) var mode: ComparisonRound.Mode?
    private(set) var selection = Set<String>()
    private(set) var notice: Notice?
    private(set) var document: HistoryReportDocument?
    private(set) var picking = false
    private(set) var busy = false
    private var task: Task<Void, Never>?
    private var grant: (volume: Double, revision: UUID)?
    var allowed: Bool { grant != nil }
    var rows: [Row] { snapshot?.rows ?? [] }
    var visible: [Row] {
        rows.filter { (exercise == nil || $0.exercise == exercise) && (mode == nil || $0.mode == mode) }
    }

    init(library: ComparisonLibrary = .device) { self.library = library }

    private func retire() {
        token = UUID()
        task?.cancel()
        task = nil
        plan = nil
        busy = false
        picking = false
        document = nil
        notice = nil
    }

    func revoke(_ message: Notice? = nil) {
        retire()
        grant = nil
        snapshot = nil
        selection = []
        mode = nil
        exercise = nil
        notice = message
    }

    func consent(_ enabled: Bool, volume: Double, from ticket: UUID) {
        guard ticket == token else { return }
        revoke()
        if enabled { grant = (volume, library.revision) }
    }

    func invalidateIfChanged(volume: Double) {
        if let grant, grant.revision != library.revision || grant.volume != volume { revoke() }
    }

    private func valid(_ ticket: UUID, _ volume: Double) -> Bool {
        guard token == ticket else { return false }
        invalidateIfChanged(volume: volume)
        return allowed
    }

    private func fail(_ error: Error) {
        switch error {
        case ManualError.uncertain: revoke(.uncertain)
        case ManualError.conflict, Row.Failure.conflict: revoke(.conflict)
        case ManualError.tooLarge, Row.Failure.capacity: revoke(.capacity)
        default: revoke(.invalid)
        }
    }

    func read(save: Row?, from ticket: UUID, volume: Double) {
        guard valid(ticket, volume), snapshot == nil, !busy else { return }
        retire()
        busy = true
        let pending = token
        task = Task {
            do {
                let current = try await library.read()
                guard valid(pending, volume), !Task.isCancelled else { return }
                task = nil
                busy = false
                snapshot = current
                if let save { try preview(.save(save), in: current) }
                token = UUID()
            } catch { if pending == token { fail(error) } }
        }
    }

    private func preview(_ change: ComparisonLibrary.Change, in current: ComparisonLibrary.Snapshot) throws {
        let new = try library.review(change, in: current)
        if new.count == 0 { revoke(.present) }
        else { plan = new }
    }

    enum Action {
        case filter(ComparisonRound.Exercise?, ComparisonRound.Mode?)
        case select(String, Bool)
        case pick, exportAll, exportSelection, clear, delete(String), cancel
    }

    func send(_ action: Action, from ticket: UUID, volume: Double) {
        guard valid(ticket, volume), let snapshot else { return }
        if case .cancel = action { revoke(); return }
        guard plan == nil, !busy, !picking, document == nil else { return }
        retire()
        do {
            switch action {
            case .filter(let task, let conduct):
                try library.verify(snapshot.source)
                selection = []
                exercise = task
                mode = conduct
            case .select(let id, let selected):
                try library.verify(snapshot.source)
                guard visible.contains(where: { $0.id == id }) else { throw ManualError.conflict }
                if selected { selection.insert(id) } else { selection.remove(id) }
            case .pick: picking = true
            case .exportAll: try preview(.export(Set(rows.map(\.id))), in: snapshot)
            case .exportSelection: try preview(.export(selection), in: snapshot)
            case .clear: try preview(.clear, in: snapshot)
            case .delete(let id):
                guard visible.contains(where: { $0.id == id }) else { throw ManualError.conflict }
                try preview(.delete(id), in: snapshot)
            case .cancel: break
            }
        } catch { fail(error) }
    }

    func picked(_ url: URL?, from ticket: UUID, volume: Double) {
        guard valid(ticket, volume), picking, let snapshot else { return }
        guard let url else { revoke(); return }
        retire()
        busy = true
        let pending = token
        task = Task {
            do {
                let bytes = try await DirectionFileInput.selectedBytes(url, maximum: Row.limit)
                let incoming = try await ComparisonLibrary.decode(bytes)
                guard valid(pending, volume), !Task.isCancelled else { return }
                try preview(.restore(incoming), in: snapshot)
                busy = false
                task = nil
                token = UUID()
            } catch { if token == pending { fail(error) } }
        }
    }

    func confirm(_ id: UUID, from ticket: UUID, volume: Double) {
        guard valid(ticket, volume), let plan, plan.id == id else { return }
        retire()
        do {
            let bytes = try library.confirm(plan)
            if let bytes {
                document = HistoryReportDocument(content: bytes, format: .json)
            } else if case .save = plan.change {
                revoke(.saved)
            } else {
                revoke(.updated)
            }
        } catch { fail(error) }
    }

    func finishExport(from ticket: UUID, failed: Bool) {
        guard token == ticket, document != nil else { return }
        revoke(failed ? .destination : nil)
    }
}
