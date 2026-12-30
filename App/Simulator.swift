#if targetEnvironment(simulator)
import SwiftUI
import WakeCore

extension AlarmStore {
    /// Isolated preview data. No SQLite writes or AlarmKit registrations.
    func demonstrate(_ scene: String) -> Occurrence {
        isolated = true
        var rows = ["Morning routine","Workout","Weekend"].enumerated().map { i,title -> Occurrence in
            var rule = Rule()
            rule.title = title
            rule.hour = [7,8,9][i]
            rule.minute = [0,30,15][i]
            rule.weekdays = i == 2 ? [1,7] : Set(2...6)
            rule.enabled = i != 1
            rule.missions = i == 0 ? [.math,.photo] : (i == 1 ? [.squat] : [.shake])
            return Occurrence(rule,at:rule.next(after:Date())!)
        }
        if scene == "ring" || scene == "mission" {
            var rule = rows[0].rule
            rule.missions = [.math,.memory]; rule.snoozeLimit = 2
            rows[0] = Occurrence(rule,at:Date().addingTimeInterval(-1))
            if scene == "mission" { rows[0].engaged = Date(); rows[0].progress = 1; rows[0].departures = 1 }
        }
        data.alarms = rows
        data.sleep = (0..<9).filter { $0 != 3 }.map { back in
            let midnight = Calendar.current.date(byAdding:.day,value:-back,to:Calendar.current.startOfDay(for:Date()))!
            let start = midnight.addingTimeInterval(Double(-50 + back*13 % 40)*60), minutes = 400 + back*37 % 90
            var levels = (0..<minutes).map { 18 + ($0*7 + back*3) % 9 }
            for i in 0..<(12 + back) { levels[i] = 45 + i % 20 }
            for wake in stride(from:90 + back*11,to:minutes-10,by:105) { for i in 0..<(5 + back % 4) { levels[wake+i] = 44 + (i*11) % 35 } }
            return Session(start:start,end:start.addingTimeInterval(Double(minutes*60)),levels:back == 5 ? nil : levels)
        }
        registered = Set(rows.flatMap { $0.signals.map(\.id) })
        return rows[0]
    }
    /// UI tests only: a real, persisted and registered alarm a given number of seconds away.
    func seedFromEnvironment() async {
        guard let text = ProcessInfo.processInfo.environment["DAYBREAK_SEED"], let delay = Double(text), data.alarms.isEmpty else { return }
        var rule = Rule()
        rule.title = "Seeded alarm"; rule.rounds = 2
        rule.retrySeconds = ProcessInfo.processInfo.environment["DAYBREAK_RETRY"].flatMap(Int.init) ?? 60
        await replace(nil,with:Occurrence(rule,at:Date().addingTimeInterval(delay)),event:"Seeded")
    }
}
#endif
