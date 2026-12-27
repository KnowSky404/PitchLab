import Foundation

/// Categories of the completed protocols accepted by the Web readers.
/// The legacy file can only contain the first two groups.
enum WebClearGroup: String, CaseIterable {
    case practice, assessment, control, guided, delayed, unassisted

    init(_ row: WebSession) throws {
        switch row {
        case .direction(let direction):
            guard direction.isWeb else { throw ManualError.invalid }
            self = direction.mode == .practice ? .practice : .assessment
        case .vocal(let info, _):
            switch (info.control, info.feedback, info.assessment) {
            case (true, "guided", false): self = .control
            case (false, "guided", false): self = .guided
            case (false, "delayed", false): self = .delayed
            case (false, "unassisted", true): self = .unassisted
            default: throw ManualError.invalid
            }
        }
    }
}

extension WebRestoreArchive {
    var clearGroups: [WebClearGroup] {
        self == .direction ? [.practice, .assessment] : WebClearGroup.allCases
    }

    var sibling: Self { self == .direction ? .sessions : .direction }

    /// Only original validated rows from HistoryStore, in their existing order.
    /// Preserve source strings as opaque payloads without decoding trace points.
    func clearBytes(_ rows: [WebSession]) throws -> Data {
        switch self {
        case .direction: try DirectionExchange.encode(directions(rows), archive: .restored)
        case .sessions: try WebSessionFile.encoded(rows)
        }
    }

    func snapshot(in folder: URL, expecting rows: [WebSession]) throws -> ClearFile? {
        let name = self == .direction ? DirectionExchange.Archive.restored.filename : WebSessionFile.name
        let names = try ClearFile.names(in: folder).filter { $0.lowercased() == name }
        let file: ClearFile
        do {
            file = try ClearFile(folder.appending(path: name), maximum: DirectionExchange.limit)
        } catch ManualError.missing {
            guard names.isEmpty, rows.isEmpty else { throw ClearIssue.changed }
            return nil
        }
        guard names == [name] else { throw ClearIssue.changed }
        var bytes = try file.verified()
        if self == .direction {
            // The legacy reader also accepts trailing line terminators.
            while bytes.last == 10 || bytes.last == 13 { bytes.removeLast() }
        }
        guard try bytes == clearBytes(rows) else { throw ClearIssue.changed }
        return file
    }
}

extension ClearScope {
    mutating func includeWeb(_ rows: [WebSession], matching group: WebClearGroup) throws {
        for row in rows where try WebClearGroup(row) == group {
            guard webKeys.insert(row.id).inserted else { throw ClearIssue.protected }
            removedScores += 1
            switch row {
            case .direction(let direction):
                answerSets += 1
                trials += direction.total
            case .vocal(let info, _):
                trials += info.trials
                traces += info.tracedTrials
                if info.hasConditions { conditions += 1 }
            }
        }
        guard !webKeys.isEmpty else { throw ClearIssue.empty }
    }
}
