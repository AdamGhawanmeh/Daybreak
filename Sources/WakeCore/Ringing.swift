import Foundation

/// Where an occurrence stands at a given instant. Derived from stored state and the clock only,
/// so a relaunch, a resume and a live tick all land on the same screen.
public enum WakePhase: String, Sendable {
    case scheduled, checking, ringing, mission
    /// The user still owes a response. The app stays locked to this occurrence.
    public var isLocked: Bool { self == .ringing || self == .mission }
}

extension Occurrence {
    public func phase(at now: Date) -> WakePhase {
        guard rule.enabled else { return .scheduled }
        if now >= due { return mission != .none && engaged != nil ? .mission : .ringing }
        if checking, let checkAt, now >= checkAt { return .checking }
        return .scheduled
    }
    /// The next instant at which `phase(at:)` can change without user input.
    public func nextMoment(after now: Date) -> Date? {
        guard rule.enabled else { return nil }
        return [checkAt, due].compactMap { $0 }.filter { $0 > now }.min()
    }
}

// MARK: Backups

/// A new signal list and the registered alerts it makes obsolete.
/// Register the additions first, then cancel the withdrawn ones, so a kill in between leaves too many alerts rather than none.
public struct Backups: Sendable {
    public var occurrence: Occurrence
    public var withdrawn: [Signal]
}

extension Occurrence {
    /// Backups closer than this are pushed back while the app itself is audibly ringing.
    public var leaseMargin: TimeInterval { min(15, Double(rule.retrySeconds) / 3) }

    /// Keeps `retryCount` alerts ahead of an unfinished mission. With a margin this acts as a dead-man's switch:
    /// the nearest alert keeps moving while the app runs, and fires on its own if the app is closed.
    public func renewed(at now: Date, margin: TimeInterval = 0) -> Backups? {
        guard phase(at: now).isLocked, mission != .none, rule.retrySeconds > 0 else { return nil }
        let pending = signals.dropFirst().filter { $0.date > now }.sorted { $0.date < $1.date }
        let withdrawn = pending.filter { $0.date.timeIntervalSince(now) <= margin }
        var kept = Array(pending.dropFirst(withdrawn.count))
        guard !withdrawn.isEmpty || kept.count < rule.retryCount else { return nil }
        var date = kept.last?.date ?? now
        while kept.count < rule.retryCount {
            date = date.addingTimeInterval(Double(rule.retrySeconds))
            kept.append(Signal(date))
        }
        var next = self
        let recent = signals.dropFirst().filter { $0.date <= now && $0.date > now.addingTimeInterval(-300) }
        next.signals = [signals[0]] + recent + kept
        return Backups(occurrence: next, withdrawn: withdrawn)
    }

    /// Leaving the app mid-mission: count it and pull one alert in close.
    public func departed(at now: Date, delay: TimeInterval = 10) -> Occurrence? {
        guard phase(at: now).isLocked, mission != .none else { return nil }
        var next = self
        next.departures = (departures ?? 0) + 1
        let relay = now.addingTimeInterval(delay)
        if !signals.contains(where: { $0.date > now && $0.date <= relay }) {
            next.signals.append(Signal(relay, relay: true))
            next.signals = [signals[0]] + next.signals.dropFirst().sorted { $0.date < $1.date }
        }
        return next
    }

    /// Back in the app: the close alert is no longer needed.
    public func returned(at now: Date) -> Backups? {
        let obsolete = signals.filter { $0.relay == true && $0.date > now }
        guard !obsolete.isEmpty else { return nil }
        var next = self
        next.signals.removeAll { $0.relay == true && $0.date > now }
        return Backups(occurrence: next, withdrawn: obsolete)
    }

    /// Banner times posted when the app is left mid-mission.
    public static let noticeOffsets: [TimeInterval] = [3, 20, 40, 60, 90, 120, 180, 240, 300]
}

// MARK: Audio

public enum AudioRole: String, Sendable { case off, silent, ring, mission }

public struct Handoff: Sendable {
    public var phase = WakePhase.scheduled
    public var mission = Mission.none
    public var foreground = true
    /// AlarmKit is sounding for this occurrence, or is due to within seconds.
    public var systemAlert = false
    /// Silent playback may hold the app awake in the background.
    public var keepAlive = false
    public init() {}

    /// Exactly one source is meant to be audible. In the foreground the app takes over from AlarmKit.
    /// In the background AlarmKit leads and the app fills the gap once that alert is stopped.
    public var role: AudioRole {
        guard phase.isLocked else { return !foreground && keepAlive ? .silent : .off }
        if foreground {
            if phase == .ringing { return .ring }
            return mission == .beat ? .off : .mission // The microphone needs quiet.
        }
        if systemAlert || mission == .none { return keepAlive ? .silent : .off }
        return .ring
    }
}

/// Whether silent playback should hold the app awake, and when to look again.
public struct KeepAlivePolicy: Sendable {
    public struct Decision: Equatable, Sendable {
        public var shouldPlay: Bool
        /// Nil lets iOS suspend the app. AlarmKit still delivers.
        public var nextCheck: TimeInterval?
        public init(shouldPlay: Bool, nextCheck: TimeInterval?) { self.shouldPlay = shouldPlay; self.nextCheck = nextCheck }
    }
    public var threshold: TimeInterval = 80
    public var horizon: TimeInterval = 12 * 3600
    public var lowBattery = 0.15
    public init() {}

    public func decide(remaining: TimeInterval, playing: Bool, untilDue: TimeInterval?, battery: Double?, charging: Bool) -> Decision {
        guard let untilDue, untilDue <= horizon else { return Decision(shouldPlay: false, nextCheck: nil) }
        if let battery, battery < lowBattery, !charging, untilDue > 600 { return Decision(shouldPlay: false, nextCheck: nil) }
        let next = min(30, max(0.05, untilDue))
        if !playing, remaining > threshold { return Decision(shouldPlay: false, nextCheck: min(5, remaining - threshold, next)) }
        return Decision(shouldPlay: true, nextCheck: next)
    }
}
