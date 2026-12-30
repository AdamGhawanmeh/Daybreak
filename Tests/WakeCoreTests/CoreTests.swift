import XCTest
@testable import WakeCore
final class CoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1704067200)
    func testNext() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var r = Rule()
        XCTAssertEqual(r.next(after:now,calendar:c),now.addingTimeInterval(7*3600))
        r.weekdays = [3]
        XCTAssertEqual(r.next(after:now,calendar:c),now.addingTimeInterval(31*3600))
    }
    func testDST() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(identifier:"America/New_York")!
        let date = c.date(from: DateComponents(year:2025,month:3,day:9))!
        var r = Rule(); r.hour = 2; r.minute = 30
        XCTAssertEqual(c.component(.hour,from:r.next(after:date,calendar:c)!),3)
    }
    func testSignalsAndPersistence() throws {
        var r = Rule(); r.missions = [.math,.typing]; r.rounds = 2
        var a = Occurrence(r,at:now)
        XCTAssertEqual(a.signals.map{$0.date.timeIntervalSince(now)},[0,60,120,180])
        XCTAssertEqual(Set(a.signals.map(\.id)).count,4)
        XCTAssertFalse(a.advance()); XCTAssertFalse(a.advance())
        a = try JSONDecoder().decode(Occurrence.self,from:JSONEncoder().encode(a))
        XCTAssertEqual(a.mission,.typing)
        XCTAssertFalse(a.advance()); XCTAssertTrue(a.advance())
    }
    func testFollowupAndSnooze() {
        var r = Rule(); r.checkMinutes = 2; r.snoozeLimit = 1
        let a = Occurrence(r,at:now)
        let b = a.followup(now:now)!
        XCTAssertEqual(b.due,now.addingTimeInterval(180))
        XCTAssertNil(b.followup(now:now)); XCTAssertNil(b.snoozed(now:now))
        XCTAssertNil(a.snoozed(now:now)!.snoozed(now:now))
        XCTAssertTrue(Set(a.signals.map(\.id)).isDisjoint(with:b.signals.map(\.id)))
    }
}

extension CoreTests {
    func testNoMissionAndRetryBudget() {
        var rule = Rule(); rule.missions = []
        XCTAssertEqual(Occurrence(rule,at:now).signals.count,1)
        rule.missions = [.beat,.hunt]
        rule.retryCount = 8
        let occurrence = Occurrence(rule,at:now)
        XCTAssertEqual(occurrence.signals.count,9)
        XCTAssertTrue(occurrence.mission.canEscape)
    }
    func testWeekdayRollover() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var r = Rule(); r.weekdays = [2]
        let monday = now.addingTimeInterval(7*3600)
        XCTAssertEqual(r.next(after:monday,calendar:c),monday.addingTimeInterval(7*86400))
    }
}

extension CoreTests {
    func testSkip() throws {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var rule = Rule()
        let today = now.addingTimeInterval(7*3600)
        XCTAssertNil(Occurrence(rule,at:today).togglingSkip(now:now,calendar:c))
        rule.weekdays = [2,4]
        let a = Occurrence(rule,at:today)
        let b = try XCTUnwrap(a.togglingSkip(now:now,calendar:c))
        XCTAssertEqual(b.due,today.addingTimeInterval(172800))
        XCTAssertEqual(b.togglingSkip(now:now,calendar:c)?.due,today)
        XCTAssertNil(b.togglingSkip(now:b.due,calendar:c))
    }
}

extension CoreTests {
    func testRetryBudget() throws {
        let a = Occurrence(Rule(),at:now)
        XCTAssertNil(a.replenished(at:now))
        let next = try XCTUnwrap(a.replenished(at:now.addingTimeInterval(61)))
        XCTAssertEqual(next.id,a.id)
        XCTAssertEqual(next.signals.last?.date,now.addingTimeInterval(240))
        XCTAssertNil(next.replenished(at:now.addingTimeInterval(62)))
        let resumed = try XCTUnwrap(next.replenished(at:now.addingTimeInterval(1000)))
        XCTAssertEqual(resumed.due,now)
        XCTAssertEqual(resumed.signals.count,4)
        XCTAssertEqual(resumed.signals[1].date,now.addingTimeInterval(1060))
    }
}

extension CoreTests {
    func testMixedStages() throws {
        var rule = Rule()
        rule.missions = [.math,.memory]
        rule.stageRounds = [1,2]
        rule.stageLevels = [7,3]
        rule.normalizeStages()
        var a = Occurrence(rule,at:now)
        XCTAssertFalse(a.advance())
        XCTAssertEqual(a.stage,1)
        XCTAssertEqual(a.rule.level(at:a.stage),3)
        XCTAssertFalse(a.advance())
        XCTAssertTrue(a.advance())
        var legacy = Rule()
        legacy.normalizeStages()
        XCTAssertEqual(legacy.rounds(at:0),3)
    }
}
