import Foundation

public enum Mission: String, Codable, CaseIterable, Sendable {
    case none, math, typing, memory, shake, steps, squat, barcode, photo, hunt, beat
    public var canEscape: Bool { [.squat,.barcode,.photo,.hunt,.beat].contains(self) }
}

public struct Rule: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var title = "Wake up"
    public var hour = 7, minute = 0
    public var weekdays: Set<Int> = []
    public var missions: [Mission] = [.math]
    public var rounds = 3, difficulty = 2
    public var stageRounds: [Int]?
    public var stageLevels: [Int]?
    public func rounds(at i:Int) -> Int {
        if let values = stageRounds, values.indices.contains(i) {return values[i]}
        return rounds
    }
    public func level(at i:Int) -> Int {
        if let values = stageLevels, values.indices.contains(i) {return values[i]}
        return difficulty
    }
    public mutating func normalizeStages() {
        stageRounds = missions.indices.map {rounds(at:$0)}
        stageLevels = missions.indices.map {level(at:$0)}
    }
    public var retrySeconds = 60, retryCount = 3
    public var checkMinutes = 0
    public var snoozeMinutes = 5, snoozeLimit = 0
    public var code = ""
    public var crescendo: Bool?
    public var spoken: Bool?
    public var backupTone: Bool?
    public var objectLabel: String?
    public var tone: String? = nil
    public var phrase = "Today is a new day"
    public var enabled = true
    public init() {}
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        let days: [Int?] = weekdays.isEmpty ? [nil] : weekdays.map { Optional($0) }
        return days.compactMap { day in
            calendar.nextDate(after: date, matching: DateComponents(hour:hour, minute:minute, second:0, weekday:day), matchingPolicy:.nextTime, repeatedTimePolicy:.first)
        }.min()
    }
}

public struct Signal: Identifiable, Codable, Sendable {
    public var id = UUID()
    public let date: Date
    public init(_ date: Date) { self.date = date }
}

public struct Occurrence: Identifiable, Codable, Sendable {
    public var id = UUID()
    public var rule: Rule
    public var signals: [Signal]
    public var stage = 0, progress = 0, snoozes = 0
    public var checking = false
    public var checkAt: Date?
    public var skipped: Date?
    public var due: Date { signals[0].date }
    public var mission: Mission { rule.missions.indices.contains(stage) ? rule.missions[stage] : .none }
    public init(_ rule: Rule, at date: Date) {
        self.rule = rule
        let count = rule.missions.isEmpty ? 0 : rule.retryCount
        signals = (0...count).map { Signal(date.addingTimeInterval(Double($0 * rule.retrySeconds))) }
    }
    public mutating func advance() -> Bool {
        progress += 1
        if progress >= rule.rounds(at:stage) { stage += 1; progress = 0 }
        return stage >= rule.missions.count
    }
    public func followup(now: Date) -> Occurrence? {
        guard rule.checkMinutes > 0 && !checking else { return nil }
        let prompt = now.addingTimeInterval(Double(rule.checkMinutes * 60))
        var result = Occurrence(rule, at: prompt.addingTimeInterval(60))
        result.checkAt = prompt
        result.checking = true
        return result
    }
    public func snoozed(now: Date) -> Occurrence? {
        guard !checking, snoozes < rule.snoozeLimit else { return nil }
        var result = Occurrence(rule, at: now.addingTimeInterval(Double(rule.snoozeMinutes * 60)))
        result.snoozes = snoozes + 1
        return result
    }
}

extension Occurrence {
    public func togglingSkip(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.enabled, !rule.weekdays.isEmpty, !checking, snoozes == 0, due > now else {return nil}
        if let skipped, skipped > now {return Occurrence(rule,at:skipped)}
        guard let date = rule.next(after:due,calendar:calendar) else {return nil}
        var later = Occurrence(rule,at:date)
        later.skipped = due
        return later
    }
}

extension Occurrence {
    // Only top up a pending challenge when the app can execute.
    public func replenished(at now: Date) -> Occurrence? {
        guard rule.enabled, mission != .none, now >= due, rule.retrySeconds > 0 else {return nil}
        var copy = self
        let pending = signals.filter { $0.date > now }
        guard pending.count < rule.retryCount else {return nil}
        copy.signals = [signals[0]] + signals.dropFirst().filter { $0.date > now.addingTimeInterval(-300) }
        var date = pending.last?.date ?? now
        for _ in pending.count..<rule.retryCount {
            date = date.addingTimeInterval(Double(rule.retrySeconds))
            copy.signals.append(Signal(date))
        }
        return copy
    }
}
