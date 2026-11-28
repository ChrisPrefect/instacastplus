#!/usr/bin/env python3
"""Exercise production initial-sync scheduling and record gating with a CloudKit boundary.

Concrete failures: quota is discovered only after an arbitrarily long zone fetch;
moving sends before that fetch accidentally publishes user data; failed device
sends fall through into the fetch; cancellation/account changes continue stale work.
The UI simulator has no signed-in Apple account and cannot reliably create quota
exhaustion or paginate a production cloud. Compile the actual production methods
with deterministic transport/state boundaries, never a copied scheduler model.
This isolated result supplements the real settings E2E and supplied server logs.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def method(path, signature):
    source = (ROOT / path).read_text()
    start = source.index(signature)
    opening = source.index('{', start)
    end, depth = opening + 1, 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--evidence', type=Path, required=True)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)
    main_source = 'Classes/ICiCloudSyncManager.swift'
    engine_source = 'Classes/ICiCloudSyncManager+EngineRecords.swift'
    methods = '\n'.join([
        method(main_source, '    func fetchChangesForInitialBackfillMigration('),
        method(main_source, '    func sendChangesAndApplyCallbackOutcomes('),
        method(engine_source, '    nonisolated static func pendingChangeIsEnabled('),
    ])
    harness = r'''
import Foundation
import CloudKit

@MainActor final class Transport {
    var calls: [String] = []
    var failure: CKError?
    var afterZoneSave: (() -> Void)?
    func save(_ zone: CKRecordZone) async throws -> CKRecordZone {
        calls.append("zone"); afterZoneSave?(); return zone
    }
}
@MainActor final class CKSyncEngine {
    enum PendingRecordZoneChange {
        case saveRecord(CKRecord.ID), deleteRecord(CKRecord.ID)
        var name: String { switch self { case .saveRecord(let id), .deleteRecord(let id): return id.recordName } }
    }
    struct State { var pendingRecordZoneChanges: [PendingRecordZoneChange] = [] }
    var state = State()
    let transport: Transport
    let enabled: (PendingRecordZoneChange) -> Bool
    init(_ transport: Transport, enabled: @escaping (PendingRecordZoneChange) -> Bool) {
        self.transport = transport; self.enabled = enabled
    }
    func sendChanges() async throws {
        let batch = state.pendingRecordZoneChanges.filter(enabled)
        transport.calls.append("send:" + batch.map(\.name).sorted().joined(separator: ","))
        if let failure = transport.failure { throw failure }
        state.pendingRecordZoneChanges.removeAll { change in batch.contains { $0.name == change.name } }
    }
    func fetchChanges() async throws { transport.calls.append("fetch") }
}
@MainActor final class Production {
    struct SyncEngineCallbackSnapshot: Sendable {
        var requiresInitialBackfillFetchBeforeUpload = true
        var episodesSyncEnabled = true
        var subscriptionsSyncEnabled = true
        var settingsSyncEnabled = true
        var hasIncompletePendingSubscriptionFetch = false
        var initialSettingsBackfillPending = false
        var initialSettingsChoicePending = false
    }
    enum RecordPrefix {
        static let device = "device_", episode = "episode_", subscription = "subscription_"
        static let subscriptionTombstone = "subscriptionTombstone_", listScrollPositions = "settings_listScrollPositions"
        static let subscriptionListSettings = "settings_subscriptionList", appSettings = "settings_app"
    }
    let database = Transport()
    let zoneID = CKRecordZone.ID(zoneName: "Fixture")
    var cloudAccountGeneration = 1, isICloudAccountIdentityVerified = true
    var requiresInitialBackfillFetchBeforeUpload = true
    var hasPendingDeviceControlIntents = true
    var handledRecordZonePartialFailureInCurrentSend = false
    var hasUnresolvedSyncFailures = false
    var requiresImmediateFinalDeviceRecordResend = false
    var requiresImmediateSingletonRecordResend = false
    var hasPendingFinalDeviceRecordUpdate = true
    var hasInitialUploadBackfillWork = true
    var hasPendingSyncChanges: Bool { !engine.state.pendingRecordZoneChanges.isEmpty }
    lazy var engine = CKSyncEngine(database) { Production.pendingChangeIsEnabled($0, snapshot: .init()) }
    var callbackCount = 0
    func applySyncEngineCallbackOutcome(for engine: CKSyncEngine, generation: Int) -> Bool {
        callbackCount += 1; return false
    }
    func logSyncEvent(_ message: String, metadata: [String: Any]) {}
    @discardableResult func queueNextInitialUploadPageDuringActiveSend() async -> Bool { false }
'''+methods+r'''
}

@main struct Proof {
    @MainActor static func main() async throws {
        var checks: [[String: Any]] = []
        func check(_ name: String, _ passed: Bool, _ details: Any) {
            checks.append(["name": name, "passed": passed, "observed": details])
        }
        let names = ["device_current", "episode_one", "subscription_one", "subscriptionTombstone_one",
                     "settings_app", "settings_listScrollPositions", "settings_subscriptionList"]
        func seed(_ manager: Production) {
            manager.engine.state.pendingRecordZoneChanges = names.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: manager.zoneID)) }
        }
        let allowed = names.filter { Production.pendingChangeIsEnabled(.saveRecord(.init(recordName: $0)), snapshot: .init()) }
        check("Fetch gate permits only device control, never user records", allowed == ["device_current"], allowed)
        var open = Production.SyncEngineCallbackSnapshot(); open.requiresInitialBackfillFetchBeforeUpload = false
        check("Completed fetch unlocks enabled user categories", names.allSatisfy { Production.pendingChangeIsEnabled(.saveRecord(.init(recordName: $0)), snapshot: open) }, names)

        let success = Production(); seed(success)
        try await success.fetchChangesForInitialBackfillMigration(success.engine)
        check("Device state sends before full initial fetch", success.database.calls == ["zone", "send:device_current", "fetch"], success.database.calls)
        check("User records remain queued", success.engine.state.pendingRecordZoneChanges.map(\.name) == Array(names.dropFirst()), success.engine.state.pendingRecordZoneChanges.map(\.name))

        let quota = Production(); seed(quota); quota.database.failure = CKError(.quotaExceeded)
        var errorCode = -1
        do { try await quota.fetchChangesForInitialBackfillMigration(quota.engine) }
        catch { errorCode = (error as? CKError)?.code.rawValue ?? -2 }
        check("Quota is reported before downloading cloud history", errorCode == CKError.Code.quotaExceeded.rawValue && quota.database.calls == ["zone", "send:device_current"], ["code": errorCode, "calls": quota.database.calls])
        check("Quota leaves every intent pending", quota.engine.state.pendingRecordZoneChanges.count == names.count, quota.engine.state.pendingRecordZoneChanges.map(\.name))

        let transitioned = Production(); seed(transitioned)
        transitioned.database.afterZoneSave = { transitioned.cloudAccountGeneration += 1 }
        try await transitioned.fetchChangesForInitialBackfillMigration(transitioned.engine)
        check("Account transition stops old work", transitioned.database.calls == ["zone"], transitioned.database.calls)
        let cancelled = Production(); seed(cancelled)
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await cancelled.fetchChangesForInitialBackfillMigration(cancelled.engine)
        }
        _ = try await task.value
        check("Cancelled work never sends or fetches", !cancelled.database.calls.contains(where: { $0 == "fetch" || $0.hasPrefix("send:") }), cancelled.database.calls)
        let data = try JSONSerialization.data(withJSONObject: checks, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print(String(data: data, encoding: .utf8)!)
        if checks.contains(where: { !($0["passed"] as! Bool) }) { exit(1) }
    }
}
'''
    (out / 'environment.json').write_text(json.dumps(dict(
        command=shlex.join([sys.executable, *sys.argv]), scope=__doc__,
        sourceSHA256={p: hashlib.sha256((ROOT / p).read_bytes()).hexdigest() for p in [main_source, engine_source]},
        expected='Device-only send before fetch; quota stops fetch; user data stays pending; cancellation and account changes stop work.'), indent=2))
    with tempfile.TemporaryDirectory(prefix='ic-initial-device-') as temporary:
        source = Path(temporary) / 'Proof.swift'
        source.write_text(harness)
        binary = Path(temporary) / 'Proof'
        for command in [['xcrun', 'swiftc', '-parse-as-library', str(source), '-o', str(binary)], [str(binary), str(out / 'checks.json')]]:
            result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            with (out / 'commands.log').open('a') as log:
                log.write(shlex.join(command) + '\n' + result.stdout)
            print(result.stdout, end='')
            if result.returncode:
                sys.exit(result.returncode)


if __name__ == '__main__':
    main()
