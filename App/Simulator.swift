#if targetEnvironment(simulator)
import SwiftUI
import WakeCore

// Isolated preview data. No SQLite writes or AlarmKit registrations.
extension AlarmStore {
    func demonstrate() -> Occurrence {
        let examples = ["Morning routine","Workout","Weekend"]
        let rows = examples.enumerated().map { i,title -> Occurrence in
            var rule = Rule()
            rule.title = title
            rule.hour = [7,8,9][i]
            rule.minute = [0,30,15][i]
            rule.weekdays = i == 2 ? [1,7] : Set(2...6)
            rule.enabled = i != 1
            rule.missions = i == 0 ? [.math,.photo] : (i == 1 ? [.squat] : [.shake])
            return Occurrence(rule,at:rule.next(after:Date())!)
        }
        data.alarms = rows
        registered = Set(rows.flatMap { $0.signals.map(\.id) })
        return rows[0]
    }
}
#endif
