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

/// Stop on the system alert. An alarm without a mission ends here. A mission stays locked and opens in the app.
struct StopSignal: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop alarm"
    static var openAppWhenRun = true
    @Parameter(title:"Signal") var signal: String
    init() {}
    init(_ id: UUID) { signal = id.uuidString }
    func perform() async throws -> some IntentResult {
        await AlarmStore.shared.stopped(signal)
        return .result()
    }
}

struct Session: Identifiable, Codable {
    var id = UUID()
    var start = Date()
    var end: Date?
    var loudSeconds = 0
    var file: String?
    /// Loudest reading of each minute, 0...100. See SleepAnalysis.
    var levels: [Int]?
}
struct Ledger: Codable {
    var alarms: [Occurrence] = []
    var retired: [Occurrence] = []
    var history: [String] = []
    var sleep: [Session] = []
    var escapeMonth = "", escapes = 0
    /// Registered alerts still to be cancelled. Kept until the system accepts the cancellation.
    var withdrawn: [UUID]?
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
    /// Simulator previews: no SQLite writes, no system alarms.
    var isolated = false
    private(set) var alerting = Set<UUID>()
    private(set) var noticesUntil = Date.distantPast
    /// Set after a failed registration so a denied permission is not retried every second.
    private(set) var renewAfter = Date.distantPast
    private var db: Database?
    private var tail: Task<Void,Never>?
    private let manager = AlarmManager.shared
    var current: Occurrence? { data.alarms.first { $0.id == active } }
    /// The occurrence the app is locked to, if any.
    var locked: Occurrence? { current.flatMap { $0.phase(at:Date()).isLocked ? $0 : nil } }
    private init() {
        do {
            let store = try Database()
            data = try store.read()
            db = store
        } catch { message = error.localizedDescription }
    }
    func update(_ change: (inout Ledger)->Void) throws {
        var next = data
        change(&next)
        if isolated { data = next; return }
        guard let db else { throw Problem.database }
        try db.save(next)
        data = next
        #if WIDGET_BUILD
        publishWidget(next)
        #endif
    }
    /// Runs one alarm operation at a time, in call order. A background exit and the resume after it cannot interleave.
    private func serial(_ work: @escaping @MainActor () async -> Void) async {
        let previous = tail
        let task = Task { await previous?.value; await work() }
        tail = task
        await task.value
    }
    func select(_ id: String) {
        guard active == nil else { return }
        if let a = data.alarms.first(where: { $0.signals.contains { $0.id.uuidString == id } }) { active = a.id }
    }
    func stopped(_ signal: String) async {
        Conductor.shared.start()
        select(signal)
        tick()
        if let a = current, a.rule.missions.isEmpty, a.phase(at:Date()) == .ringing,
           a.signals.contains(where: { $0.id.uuidString == signal }) { await finish(a) }
        Conductor.shared.beat()
    }
    func tick(_ now: Date = Date()) {
        if let a = current, a.phase(at:now) != .scheduled { return }
        let next = data.alarms.filter { $0.phase(at:now) != .scheduled }.min { $0.due < $1.due }?.id
        if active != next { active = next }
    }
    func refresh() {
        guard !isolated else { return }
        do {
            let alarms = try manager.alarms
            let ids = Set(alarms.map(\.id))
            if registered != ids { registered = ids }
            alerting = Set(alarms.filter { $0.state == .alerting }.map(\.id))
        } catch {
            if !registered.isEmpty { message = error.localizedDescription }
            registered = []; alerting = []
        }
        tick()
    }
    private func schedule(_ a: Occurrence) async throws {
        guard a.rule.enabled, !isolated else { return }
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
            let config = AlarmManager.AlarmConfiguration.alarm(schedule:.fixed(s.date),attributes:attributes,stopIntent:StopSignal(s.id),secondaryIntent:OpenMission(s.id),sound:tone.map { .named($0 + ".wav") } ?? .default)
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
    /// Cancels every alert that no longer belongs to an alarm. One refusal does not protect the others.
    private func drain() {
        guard !isolated, !data.retired.isEmpty || data.withdrawn?.isEmpty == false else { return }
        let names = data.retired.flatMap { [$0.id.uuidString] + Self.notices($0.id) }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:names)
        center.removeDeliveredNotifications(withIdentifiers:names)
        do {
            let live = Dictionary(uniqueKeysWithValues:try manager.alarms.map { ($0.id,$0.state) })
            var refused: [UUID] = []
            for id in Set(data.retired.flatMap { $0.signals.map(\.id) } + (data.withdrawn ?? [])) {
                guard let state = live[id] else { continue }
                do {
                    if state == .alerting { try manager.stop(id:id) } else { try manager.cancel(id:id) }
                } catch { refused.append(id) }
            }
            try update { $0.retired.removeAll(); $0.withdrawn = refused.isEmpty ? nil : refused }
        } catch { message = error.localizedDescription }
    }
    func repair() async {
        await serial { [self] in
            busy = true
            defer { busy = false; refresh() }
            drain()
            if db != nil, !isolated, let live = try? manager.alarms {
                let owned = Set(data.alarms.filter(\.rule.enabled).flatMap { $0.signals.map(\.id) })
                for alarm in live where !owned.contains(alarm.id) { try? manager.cancel(id:alarm.id) }
            }
            for a in data.alarms where a.rule.enabled {
                do { try await schedule(a) } catch { message = error.localizedDescription }
            }
        }
    }
    /// `resolving` marks the exits a ringing alarm allows: completion, escape and snooze.
    func replace(_ old: Occurrence?, with new: Occurrence?, event: String, resolving: Bool = false) async {
        await serial { [self] in
            // The caller may hold an older copy. Retire the stored one so backups added since are cancelled too.
            let stored = old.flatMap { o in data.alarms.first { $0.id == o.id } }
            if old != nil && stored == nil { return }
            if !resolving, let stored, stored.phase(at:Date()).isLocked {
                message = "This alarm is ringing. Finish it before making changes."
                return
            }
            busy = true
            defer { busy = false; refresh() }
            do {
                try update { ledger in
                    if let stored {
                        ledger.retired.append(stored)
                        ledger.alarms.removeAll { $0.id == stored.id }
                    }
                    if let new { ledger.alarms.append(new) }
                    ledger.history.insert("\(Date().formatted()) · \(event) · \(stored?.rule.title ?? new?.rule.title ?? "")",at:0)
                }
                if stored?.id == active { active = nil }
                drain()
                if let new {
                    try await schedule(new)
                    if new.mission != .none { offerReminders() }
                }
            } catch { message = "\(error.localizedDescription) Check scheduled alerts and retry." }
        }
    }
    /// Asks for the reminders used after leaving a mission. Never awaited by alarm work and never shown over a ringing alarm.
    private func offerReminders() {
        guard !isolated else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            // The AlarmKit prompt can still be closing.
            for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for:.milliseconds(250)) }
            guard UIApplication.shared.applicationState == .active, active == nil else { return }
            _ = try? await center.requestAuthorization(options:[.alert,.sound])
        }
    }
    func finish(_ a: Occurrence, escaped: Bool = false) async {
        guard active == a.id else { return }
        var next = escaped ? nil : a.followup(now:Date())
        if next == nil && !a.rule.weekdays.isEmpty, let date = a.rule.next(after:Date()) {
            next = Occurrence(a.rule,at:date)
        }
        await replace(a,with:next,event:escaped ? "Emergency Escape" : "Completed",resolving:true)
        if active == nil && !data.alarms.contains(where:{$0.id == a.id}) { completed = true }
    }
    func snooze(_ a: Occurrence) async {
        guard let next = a.snoozed(now:Date()) else { return }
        await replace(a,with:next,event:"Snoozed",resolving:true)
    }
    /// Opens the mission from the ringing screen. Persisted, so a relaunch returns to the mission.
    func engage(_ a: Occurrence) {
        guard let i = data.alarms.firstIndex(where:{$0.id == a.id}), data.alarms[i].engaged == nil else { return }
        do { try update { $0.alarms[i].engaged = Date() } }
        catch { message = error.localizedDescription }
        Conductor.shared.beat()
    }
    func passed(_ a: Occurrence) async {
        guard let i = data.alarms.firstIndex(where:{$0.id == a.id && $0.progress == a.progress && $0.stage == a.stage}) else { return }
        var changed = data.alarms[i]
        if changed.advance() { await finish(a) }
        else {
            do { try update { $0.alarms[i] = changed } }
            catch { message = error.localizedDescription }
        }
    }
}

// MARK: Enforcement while a mission is unfinished
extension AlarmStore {
    static func notices(_ id: UUID) -> [String] { Occurrence.noticeOffsets.indices.map { "\(id)-fallback-\($0)" } }

    /// Moves or refills backups. New alerts are registered before old ones are cancelled.
    func renew(_ id: UUID, margin: @escaping (Occurrence)->TimeInterval) async {
        await serial { [self] in
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.renewed(at:Date(),margin:margin(a)) else { return }
            await apply(next)
        }
    }
    private func apply(_ next: Backups) async {
        do {
            try put(next.occurrence,keeping:next.withdrawn)
            try await schedule(next.occurrence)
            guard data.alarms.contains(where:{$0.id == next.occurrence.id}) else { return }
            try put(next.occurrence,withdrawing:next.withdrawn)
            drain()
        } catch {
            renewAfter = Date().addingTimeInterval(Double(next.occurrence.rule.retrySeconds))
            message = "Backup registration failed. " + error.localizedDescription
        }
        refresh()
    }
    /// Only signals are written. Mission progress can change while registration is awaited.
    private func put(_ next: Occurrence, keeping: [Signal] = [], withdrawing: [Signal] = []) throws {
        try update { ledger in
            guard let i = ledger.alarms.firstIndex(where:{$0.id == next.id}) else { return }
            ledger.alarms[i].signals = next.signals + keeping
            if !withdrawing.isEmpty { ledger.withdrawn = (ledger.withdrawn ?? []) + withdrawing.map(\.id) }
        }
    }
    /// The app went to the background with a mission unfinished.
    func depart(_ id: UUID) async {
        await serial { [self] in
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.departed(at:Date()) else { return }
            postNotices(next)
            do {
                try update { ledger in
                    guard let i = ledger.alarms.firstIndex(where:{$0.id == id}) else { return }
                    ledger.alarms[i].signals = next.signals
                    ledger.alarms[i].departures = next.departures
                }
                try await schedule(next)
            } catch { message = "Backup registration failed. " + error.localizedDescription }
            refresh()
        }
    }
    func comeBack(_ id: UUID) async {
        await serial { [self] in
            let names = Self.notices(id)
            noticesUntil = .distantPast
            if !isolated {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:names)
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:names)
            }
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.returned(at:Date()) else { return }
            await apply(next)
        }
    }
    /// Safe to call while the process is ending: requests are handed to the system without waiting.
    func postNotices(_ a: Occurrence) {
        guard !isolated, a.mission != .none else { return }
        let now = Date()
        noticesUntil = now.addingTimeInterval(Occurrence.noticeOffsets.last ?? 0)
        for (name,offset) in zip(Self.notices(a.id),Occurrence.noticeOffsets) {
            let content = UNMutableNotificationContent()
            content.title = "\(a.rule.title) is not finished"
            content.body = "Open Daybreak and complete \(a.mission.name) to stop the alarm."
            content.sound = UNNotificationSound(named:UNNotificationSoundName((a.rule.tone ?? "Pulse") + ".wav"))
            content.threadIdentifier = a.id.uuidString
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:name,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:offset,repeats:false)))
        }
    }
    /// The in-app ringer is audible, so the system alert for the same alarm can end.
    func silenceSystemAlert(_ a: Occurrence) {
        for s in a.signals where alerting.contains(s.id) { try? manager.stop(id:s.id) }
        refresh()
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
