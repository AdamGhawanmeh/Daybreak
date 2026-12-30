import Foundation

/// A sound-only estimate. It separates quiet from noisy minutes and does not identify sleep stages or snoring.
public struct SleepSummary: Equatable, Sendable {
    public enum Kind: String, Sendable { case settling, quiet, restless, unmeasured }
    public struct Segment: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var start: Int
        public var minutes: Int
        public var id: Int { start }
    }
    public var inBed: TimeInterval
    /// Minutes before the first sustained quiet stretch. Nil without enough audio.
    public var settling: Int?
    public var quiet: Int?
    public var restless: Int?
    public var segments: [Segment] = []
    /// Share of measured minutes after settling that were quiet.
    public var calm: Double? {
        guard let quiet, let restless, quiet + restless > 0 else { return nil }
        return Double(quiet) / Double(quiet + restless)
    }
}

public enum SleepAnalysis {
    public static let missing = -1
    static let minimum = 30, rise = 12, sustained = 10

    /// Maps average power in dBFS to 0...100.
    public static func level(decibels: Float) -> Int {
        guard decibels.isFinite else { return 0 }
        return Int((min(0, max(-60, decibels)) + 60) / 60 * 100)
    }

    /// `levels` holds the loudest reading of each minute since `start`, or `missing`.
    public static func summarize(start: Date, end: Date, levels: [Int]) -> SleepSummary {
        var result = SleepSummary(inBed: max(0, end.timeIntervalSince(start)))
        let measured = levels.filter { $0 >= 0 }.sorted()
        guard measured.count >= minimum else { return result }
        let floor = measured[measured.count / 5]
        let noisy = levels.map { $0 >= 0 && $0 > floor + rise }
        // One isolated sound is not a restless spell: need two noisy minutes within a five minute window.
        let active = levels.indices.map { i in
            noisy[max(0, i - 2)...min(levels.count - 1, i + 2)].filter { $0 }.count >= 2
        }
        var run = 0, onset: Int?
        for i in levels.indices {
            run = levels[i] >= 0 && !active[i] ? run + 1 : 0
            if run == sustained { onset = i - sustained + 1; break }
        }
        let kinds: [SleepSummary.Kind] = levels.indices.map { i in
            if levels[i] < 0 { return .unmeasured }
            guard let onset, i >= onset else { return .settling }
            return active[i] ? .restless : .quiet
        }
        for (i, kind) in kinds.enumerated() {
            if result.segments.last?.kind == kind { result.segments[result.segments.count - 1].minutes += 1 }
            else { result.segments.append(.init(kind: kind, start: i, minutes: 1)) }
        }
        result.settling = onset ?? levels.count
        result.quiet = kinds.filter { $0 == .quiet }.count
        result.restless = kinds.filter { $0 == .restless }.count
        return result
    }

    /// Average clock time across midnight, in minutes after midnight, and the mean distance from it.
    public static func rhythm(_ dates: [Date], calendar: Calendar = .current) -> (minute: Int, spread: Int)? {
        guard !dates.isEmpty else { return nil }
        let minutes = dates.map { Double(calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)) }
        let angles = minutes.map { $0 / 1440 * 2 * Double.pi }
        let mean = atan2(angles.map(sin).reduce(0, +), angles.map(cos).reduce(0, +))
        let center = (mean / (2 * Double.pi) * 1440 + 1440).truncatingRemainder(dividingBy: 1440)
        let spread = minutes.map { value -> Double in
            let gap = abs(value - center)
            return min(gap, 1440 - gap)
        }.reduce(0, +) / Double(minutes.count)
        return (Int(center.rounded()) % 1440, Int(spread.rounded()))
    }
}
