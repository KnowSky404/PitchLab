#if !targetEnvironment(simulator) && ((DEBUG && PITCHLAB_CLOUDKIT) || (!DEBUG && PITCHLAB_CLOUDKIT_TESTFLIGHT))
import CloudKit
import CryptoKit
import Foundation

@MainActor
final class CloudKitHistory: HistoryCloud {
    private lazy var container = CKContainer.default()
    private var database: CKDatabase { container.privateCloudDatabase }
    private let zoneID = CKRecordZone.ID(zoneName: "PitchLabHistoryV1", ownerName: CKCurrentUserDefaultName)
    #if DEBUG
    private let allowsLegacyAnchor = true
    #else
    private let allowsLegacyAnchor = false
    #endif
    private var anchor: (account: String, id: CKRecord.ID)?

    func account() async throws -> String {
        try Task.checkCancellation()
        let status: CKAccountStatus
        do {
            status = try await container.accountStatus()
        } catch {
            try Task.checkCancellation()
            throw HistoryCloudError.accountFailure(diagnostic(.accountStatus, error))
        }
        try Task.checkCancellation()
        guard status == .available else {
            throw HistoryCloudError.accountFailure(.init(stage: .accountStatus, code: nil))
        }

        let name: String
        do {
            name = try await container.userRecordID().recordName
        } catch {
            try Task.checkCancellation()
            throw HistoryCloudError.accountFailure(diagnostic(.accountIdentity, error))
        }
        try Task.checkCancellation()
        guard !name.isEmpty, name != CKCurrentUserDefaultName else {
            throw HistoryCloudError.accountFailure(.init(stage: .accountIdentity, code: nil))
        }
        // Account-scoped cache and pending records must not carry over from Development.
        #if PITCHLAB_CLOUDKIT_TESTFLIGHT && !DEBUG
        let identity = "PitchLab.CloudKit.Production.v1\u{0}" + name
        #else
        let identity = name
        #endif
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func diagnostic(_ stage: HistoryCloudDiagnostic.Stage, _ error: any Error) -> HistoryCloudDiagnostic {
        .init(stage: stage, code: (error as? CKError)?.code.rawValue)
    }

    private func verify(_ expected: String) async throws {
        guard try await account() == expected else { throw HistoryCloudError.changed }
    }

    /// Check both sides of every request, including failures. Never forward CloudKit
    /// errors containing server records or account details to the presentation layer.
    private func checked<T>(
        _ expected: String, _ stage: HistoryCloudDiagnostic.Stage, _ request: @MainActor () async throws -> T
    ) async throws -> T {
        try await verify(expected)
        let value: T
        do {
            value = try await request()
        } catch {
            try await verify(expected)
            throw HistoryCloudError.operationFailure(diagnostic(stage, error))
        }
        try await verify(expected)
        return value
    }

    private func ensureZone(for account: String) async throws {
        let zone: CKRecordZone? = try await checked(account, .zoneRead) {
            do {
                return try await database.recordZone(for: zoneID)
            } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
                return nil
            }
        }
        if let zone {
            guard zone.zoneID == zoneID, zone.share == nil else { throw HistoryCloudError.invalid }
        } else {
            _ = try await checked(account, .zoneCreate) { try await database.save(CKRecordZone(zoneID: zoneID)) }
        }
    }

    func fetch(for account: String) async throws -> [HistoryEntry] {
        anchor = nil
        try await ensureZone(for: account)
        var records: [CKRecord.ID: CKRecord] = [:]
        var token: CKServerChangeToken?
        repeat {
            let page = try await checked(account, .historyRead) {
                try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            }
            for (id, result) in page.modificationResultsByID {
                try Task.checkCancellation()
                if case .failure(let error) = result {
                    throw HistoryCloudError.operationFailure(diagnostic(.historyRead, error))
                }
                guard case .success(let change) = result else { throw HistoryCloudError.temporary }
                let record = change.record
                guard id == record.recordID, id.zoneID == zoneID, record.share == nil,
                      record.encryptedValues.allKeys().isEmpty, UUID(uuidString: id.recordName)?.uuidString == id.recordName
                else { throw HistoryCloudError.invalid }
                records[id] = record
            }
            for deletion in page.deletions { records.removeValue(forKey: deletion.recordID) }
            token = page.moreComing ? page.changeToken : nil
        } while token != nil

        // A parent can arrive on a later page. Concurrent first syncs may create
        // multiple valid anchors; never rename or recreate an existing anchor.
        var entries: [HistoryEntry] = []
        let decoder = JSONDecoder()
        var parent: CKRecord.ID?
        for (id, record) in records {
            try Task.checkCancellation()
            if record.recordType == "HistoryAnchor" {
                guard isValidAnchor(record) else { throw HistoryCloudError.invalid }
                parent = id
                continue
            }
            guard record.recordType == "HistoryEntry", record.allKeys() == ["payload"],
                  let reference = record.parent, reference.action == .none,
                  records[reference.recordID]?.recordType == "HistoryAnchor",
                  let payload = record["payload"] as? Data,
                  let entry = try? decoder.decode(HistoryEntry.self, from: payload),
                  entry.id.uuidString == id.recordName
            else { throw HistoryCloudError.invalid }
            entries.append(entry)
        }

        if let parent {
            anchor = (account, parent)
        } else {
            let id = CKRecord.ID(recordName: UUID().uuidString, zoneID: zoneID)
            let record = CKRecord(recordType: "HistoryAnchor", recordID: id)
            record[HistoryCloudAnchorSchema.versionKey] = NSNumber(value: HistoryCloudAnchorSchema.version)
            try await insert([record], for: account)
            anchor = (account, id)
        }
        return entries
    }

    private func isValidAnchor(_ record: CKRecord) -> Bool {
        record.recordType == "HistoryAnchor" && record.share == nil && record.parent == nil
            && record.encryptedValues.allKeys().isEmpty
            && HistoryCloudAnchorSchema.accepts(
                keys: record.allKeys(),
                version: record[HistoryCloudAnchorSchema.versionKey] as? Int64,
                allowsLegacy: allowsLegacyAnchor
            )
    }

    func upload(_ entries: [HistoryEntry], for account: String) async throws {
        guard !entries.isEmpty else { return try await verify(account) }
        if anchor?.account != account { _ = try await fetch(for: account) }
        guard let anchor, anchor.account == account else { throw HistoryCloudError.changed }

        // Read back even a freshly created parent. CloudKit requires the parent to
        // exist in the destination database. Never include it in a child write.
        let parent = try await checked(account, .anchorRead) { try await database.record(for: anchor.id) }
        guard parent.recordID == anchor.id, isValidAnchor(parent)
        else { throw HistoryCloudError.invalid }

        let encoder = JSONEncoder()
        let batchSize = 100
        for start in stride(from: 0, to: entries.count, by: batchSize) {
            try Task.checkCancellation()
            let records = try entries[start...].prefix(batchSize).map { entry in
                let id = CKRecord.ID(recordName: entry.id.uuidString, zoneID: zoneID)
                let record = CKRecord(recordType: "HistoryEntry", recordID: id)
                record.parent = CKRecord.Reference(recordID: parent.recordID, action: .none)
                guard let payload = try? encoder.encode(entry) else { throw HistoryCloudError.invalid }
                record["payload"] = payload
                return record
            }
            try await insert(records, for: account)
        }
    }

    private func insert(_ records: [CKRecord], for account: String) async throws {
        let result = try await checked(account, .recordSave) {
            try await database.modifyRecords(
                saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true
            )
        }
        for record in records {
            if case .failure(let error) = result.saveResults[record.recordID] {
                throw HistoryCloudError.operationFailure(diagnostic(.recordSave, error))
            }
            guard case .success(let saved) = result.saveResults[record.recordID],
                  saved.recordID == record.recordID else { throw HistoryCloudError.temporary }
        }
    }
}
#endif
