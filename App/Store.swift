import Foundation
import SwiftUI
import SQLite3
import AlarmKit
import AppIntents
import UserNotifications
import WakeCore

struct WakeMetadata: AlarmMetadata { var occurrence: UUID }

struct OpenMission: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open challenge"
    static var openAppWhenRun = true
    @Parameter(title:"Signal") var signal: String
    init() {}
    init(_ id: UUID) { signal = id.uuidString }
    func perform() async throws -> some IntentResult {
        await MainActor.run { AlarmStore.shared.select(signal) }
        return .result()
    }
}

struct Session: Identifiable, Codable {
    var id = UUID()
    var start = Date()
    var end: Date?
    var loudSeconds = 0
    var file: String?
}
struct Ledger: Codable {
    var alarms: [Occurrence] = []
    var retired: [Occurrence] = []
    var history: [String] = []
    var sleep: [Session] = []
    var escapeMonth = "", escapes = 0
}
enum Problem: String, LocalizedError {
    case database = "Cannot access alarm storage. Check free space."
    case denied = "Enable Alarm access in Settings before scheduling."
    case partial = "One or more signals are missing. Retry or use another alarm."
    var errorDescription: String? { rawValue }
}

final class Database {
    private var handle: OpaquePointer?
    init() throws {
        let path = URL.documentsDirectory.appending(path:"Daybreak.sqlite").path
        guard sqlite3_open(path,&handle) == SQLITE_OK,
              sqlite3_exec(handle,"CREATE TABLE IF NOT EXISTS state_v1(id INTEGER PRIMARY KEY, payload TEXT NOT NULL)",nil,nil,nil) == SQLITE_OK else { throw Problem.database }
    }
    deinit { sqlite3_close(handle) }
    func read() throws -> Ledger {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(handle,"SELECT payload FROM state_v1 WHERE id=1",-1,&stmt,nil) == SQLITE_OK else { throw Problem.database }
        let status = sqlite3_step(stmt)
        if status == SQLITE_DONE { return Ledger() }
        guard status == SQLITE_ROW, let text = sqlite3_column_text(stmt,0) else { throw Problem.database }
        return try JSONDecoder().decode(Ledger.self,from:Data(String(cString:text).utf8))
    }
    func save(_ state: Ledger) throws {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let data = try JSONEncoder().encode(state)
        guard sqlite3_prepare_v2(handle,"INSERT OR REPLACE INTO state_v1 VALUES(1,?)",-1,&stmt,nil) == SQLITE_OK else { throw Problem.database }
        try data.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            guard sqlite3_bind_text(stmt,1,ptr.baseAddress?.assumingMemoryBound(to:CChar.self),Int32(data.count),unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else { throw Problem.database }
        }
    }
}

@MainActor final class AlarmStore: ObservableObject {
    static let shared = AlarmStore()
    @Published var data = Ledger()
    @Published var active: UUID?
    @Published var completed = false
    @Published var message: String?
    @Published var busy = false
    @Published var registered = Set<UUID>()
    private var db: Database?
    private let manager = AlarmManager.shared
    private init() {
        do {
            let store = try Database()
            data = try store.read()
            db = store
        } catch { message = error.localizedDescription }
    }
    func update(_ change: (inout Ledger)->Void) throws {
        guard let db else { throw Problem.database }
        var next = data
        change(&next)
        try db.save(next)
        data = next
        #if WIDGET_BUILD
        publishWidget(next)
        #endif
    }
    func select(_ id: String) {
        guard active == nil else { return }
        if let a = data.alarms.first(where: { $0.signals.contains { $0.id.uuidString == id } }) { active = a.id }
    }
    func tick() {
        guard active == nil, !busy else { return }
        active = data.alarms.filter { $0.rule.enabled && ($0.checkAt ?? $0.due) <= Date() }.min { $0.due < $1.due }?.id
    }
    func refresh() {
        do { registered = Set(try manager.alarms.map(\.id)) }
        catch { registered = []; message = error.localizedDescription }
        tick()
    }
    private func schedule(_ a: Occurrence) async throws {
        guard a.rule.enabled else { return }
        if manager.authorizationState != .authorized {
            guard try await manager.requestAuthorization() == .authorized else { throw Problem.denied }
        }
        let known = Set(try manager.alarms.map(\.id))
        for s in a.signals where s.date > Date() && !known.contains(s.id) {
            let alert = AlarmPresentation.Alert(title:"\(a.rule.title)",
                stopButton: AlarmButton(text:"Stop",textColor:.white,systemImageName:"stop.fill"),
                secondaryButton: AlarmButton(text:"Open Daybreak",textColor:.white,systemImageName:"sun.max.fill"),
                secondaryButtonBehavior:.custom)
            let attributes = AlarmAttributes(presentation:AlarmPresentation(alert:alert), metadata:WakeMetadata(occurrence:a.id),tintColor:.dawn)
            let tone = a.rule.backupTone == true && s.date != a.due ? "Beacon" : a.rule.tone
            let config = AlarmManager.AlarmConfiguration.alarm(schedule:.fixed(s.date),attributes:attributes,stopIntent:OpenMission(s.id),secondaryIntent:OpenMission(s.id),sound:tone.map { .named($0 + ".wav") } ?? .default)
            _ = try await manager.schedule(id:s.id,configuration:config)
            registered.insert(s.id)
        }
        if let when = a.checkAt, when > Date() {
            let center = UNUserNotificationCenter.current()
            if try await center.requestAuthorization(options:[.alert]) {
                let content = UNMutableNotificationContent()
                content.title = "Are you awake?"
                content.body = "Open Daybreak within one minute to prevent another alarm."
                try await center.add(UNNotificationRequest(identifier:a.id.uuidString,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:max(1,when.timeIntervalSinceNow),repeats:false)))
            } else { message = "Wake Check prompt denied. A follow-up alarm is still set." }
        }
    }
    private func cleanup() throws {
        guard !data.retired.isEmpty else { return }
        let ids = data.retired.map{$0.id.uuidString}
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:ids)
        center.removeDeliveredNotifications(withIdentifiers:ids)
        let existing = Set(try manager.alarms.map(\.id))
        for old in data.retired {
            for s in old.signals where existing.contains(s.id) { try manager.cancel(id:s.id) }
        }
        try update { $0.retired.removeAll() }
    }
    func repair() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; refresh() }
        do { try cleanup() } catch { message = error.localizedDescription }
        for a in data.alarms where a.rule.enabled {
            do { try await schedule(a) } catch { message = error.localizedDescription }
        }
    }
    func replace(_ old: Occurrence?, with new: Occurrence?, event: String) async {
        guard !busy else { return }
        if let old, !data.alarms.contains(where:{$0.id == old.id}) { return }
        busy = true
        defer { busy = false; refresh() }
        do {
            try update { ledger in
                if let old {
                    ledger.retired.append(old)
                    ledger.alarms.removeAll{$0.id == old.id}
                }
                if let new { ledger.alarms.append(new) }
                ledger.history.insert("\(Date().formatted()) · \(event) · \(old?.rule.title ?? new?.rule.title ?? "")",at:0)
            }
            if old?.id == active { active = nil }
            try cleanup()
            if let new { try await schedule(new) }
        } catch { message = "\(error.localizedDescription) Check scheduled alerts and retry." }
    }
    func finish(_ a: Occurrence, escaped: Bool = false) async {
        guard active == a.id else { return }
        var next = escaped ? nil : a.followup(now:Date())
        if next == nil && !a.rule.weekdays.isEmpty, let date = a.rule.next(after:Date()) {
            next = Occurrence(a.rule,at:date)
        }
        await replace(a,with:next,event:escaped ? "Emergency Escape" : "Completed")
        if active == nil && !data.alarms.contains(where:{$0.id == a.id}) { completed = true }
    }
    func passed(_ a: Occurrence) async {
        guard !busy, let i = data.alarms.firstIndex(where:{$0.id == a.id && $0.progress == a.progress && $0.stage == a.stage}) else { return }
        var changed = data.alarms[i]
        if changed.advance() { await finish(a) }
        else {
            do { try update { $0.alarms[i] = changed } }
            catch { message = error.localizedDescription }
        }
    }
}

extension AlarmStore {
    func duplicate(_ a: Occurrence) {
        var rule = a.rule
        rule.id = UUID()
        rule.enabled = false
        for path in [reference,backgroundURL] {
            let source = path(a.rule.id)
            if FileManager.default.fileExists(atPath:source.path) {
                do { try FileManager.default.copyItem(at:source,to:path(rule.id)) }
                catch { message = error.localizedDescription; return }
            }
        }
        let copy = Occurrence(rule,at:a.due)
        Task {await replace(nil,with:copy,event:"Duplicated")}
    }
}

extension AlarmStore {
    func topUp(_ id: UUID) async {
        guard !busy, active == id, let i = data.alarms.firstIndex(where:{$0.id == id}),
              let next = data.alarms[i].replenished(at:Date()) else {return}
        busy = true
        defer { busy = false; refresh() }
        do {
            try update { $0.alarms[i] = next }
            try await schedule(next)
        } catch { message = "Backup registration failed. " + error.localizedDescription }
    }
}
