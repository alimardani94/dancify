import Foundation
import Testing
@testable import Dancify

@Suite struct DayTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Focus

    @Test func workThenABreakThenNothing() throws {
        let work = FocusClock(phase: .focus, endsAt: start + 1500)
        #expect(work.minutesLeft(at: start) == 25 && work.minutesLeft(at: start + 1) == 25 && work.minutesLeft(at: start + 60) == 24 && work.minutesLeft(at: start + 1499) == 1)
        #expect(work.next(at: start + 1499, rest: 300) == (work, nil))
        let (rest, ended) = work.next(at: start + 1500, rest: 300), pause = try #require(rest)
        #expect(ended == .focus && pause == FocusClock(phase: .rest, endsAt: start + 1800))
        #expect(pause.next(at: start + 1800, rest: 300) == (nil, .rest))
    }

    @Test func sleepingThroughTheEndIsNoNews() {
        let work = FocusClock(phase: .focus, endsAt: start)
        #expect(work.next(at: start + 120, rest: 300) == (FocusClock(phase: .rest, endsAt: start + 420), .focus), "the whole break, though a little late")
        #expect(work.next(at: start + 7200, rest: 300) == (nil, nil))
    }

    @MainActor @Test func theTimerRunsItsCourse() async throws {
        let timer = FocusTimer()
        var ends: [FocusClock.Phase?] = []
        timer.onChange = { ends.append($0) }
        (timer.minute, timer.length, timer.rest) = (0.02, 15, 5)
        timer.start()
        #expect(timer.phase == .focus && timer.minutesLeft == 15)
        for _ in 0..<200 where timer.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        #expect(ends == [nil, .focus, .rest] && !timer.isRunning && timer.message == nil)
        timer.start()
        timer.stop()
        #expect(ends.count == 5 && ends.last! == nil && timer.minutesLeft == 0)
    }

    @Test func messagesWaitWhileSomebodyFocuses() {
        var s = SessionLog()
        s.hear(4, from: "Mail", app: "mail", at: 0)
        s.hear(SessionEvent("Notification", session: "a", kind: "permission_prompt"), at: 0)
        #expect(s.notices(at: 1, isFocusing: true).map(\.id) == ["a"], "an assistant can't go on without them")
        for now in stride(from: 90.0, through: 1500, by: 20) { s.tidy(at: now, isAway: false, isFocusing: true) }
        #expect(s.notices(at: 1500).map(\.id) == ["a", "mail"], "it is still there in the break")
        s.tidy(at: 1700, isAway: false)
        #expect(s.notices(at: 1700).map(\.id) == ["a"])
    }

    @Test func quietDancersKeepToThemselves() {
        func seen(_ temper: IdleDirector.Temper) -> (pastimes: [Pastime], walks: Int) {
            var director = IdleDirector(seed: 7), pastimes: [Pastime] = [], walks = 0
            director.temper = temper
            let two = [0.0, 200].enumerated().map { i, x in
                IdleDirector.Dancer(id: "\(i)", position: SIMD2(x, 0), pointsPerMetre: 170, isFree: true, isStanding: true, isWithPartner: false, isBusy: false)
            }
            for _ in 0..<2000 {
                for (_, order) in director.update(0.1, two) {
                    switch order { case let .start(p): pastimes.append(p); case .walk: walks += 1; default: break }
                }
            }
            return (pastimes, walks)
        }
        let quiet = seen(.quiet), sleepy = seen(.sleepy)
        #expect(quiet.walks == 0 && quiet.pastimes.count > 20 && quiet.pastimes.allSatisfy(Pastime.quiet.contains))
        #expect(sleepy.walks == 0 && sleepy.pastimes.allSatisfy(Pastime.sleepy.contains))
        #expect(seen(.usual).walks > 0, "otherwise they do meet")
    }

    // MARK: Meetings

    @Test func remindsBeforeAndAtTheStart() {
        let m = Meeting(id: "m", title: "Review", start: start)
        #expect(m.call(at: start - 301) == nil && m.call(at: start - 300) == .soon && m.call(at: start - 1) == .soon)
        #expect(m.call(at: start) == .now && m.call(at: start + 299) == .now && m.call(at: start + 301) == nil)
        #expect(m.nextCall(after: start - 1000) == start - 300 && m.nextCall(after: start - 300) == start && m.nextCall(after: start) == nil)
    }

    @Test func meetingsComeFirstAndDontWait() {
        var s = SessionLog()
        s.hear(SessionEvent("Notification", session: "a", kind: "permission_prompt"), at: 0)
        s.hear(Notice(id: "m", reason: .meeting(start, .soon), name: "Review"), at: 5)
        #expect(s.notices(at: 5, isFocusing: true).map(\.id) == ["m", "a"])
        #expect(s.notices(at: 5).first?.title == "Review" && s.notices(at: 5).first?.isUrgent == true)
        s.tidy(at: 500, isAway: false)
        #expect(s.notices(at: 500).count == 2, "there until it has started")
        s.tidy(at: 700, isAway: true)
        #expect(s.notices(at: 700).map(\.id) == ["a"], "nobody wants to come back to one that is over")
    }

    @Test func findsTheCall() {
        func link(_ texts: String?...) -> String? { Meeting.callLink(in: texts)?.absoluteString }
        #expect(link(nil, "Room 4", "Agenda: https://docs.google.com/x\nJoin: https://meet.google.com/abc-defg-hij") == "https://meet.google.com/abc-defg-hij")
        #expect(link("https://acme.zoom.us/j/123?pwd=x") == "https://acme.zoom.us/j/123?pwd=x")
        #expect(link("<https://teams.microsoft.com/l/meetup-join/19%3ameeting>") != nil)
        #expect(link("https://zoom.us/download", "Room 4", nil) == nil, "not a call")
        #expect(link("http://zoom.us/j/1") == nil && link("https://zoom.us.example.com/j/1") == nil && link("https://notzoom.us/j/1") == nil && link("https://example.com/?u=https://zoom.us/j/1") == nil)
    }

    // MARK: Updates

    @Test func comparesVersions() {
        #expect(UpdateCheck.isNewer("1.5", than: "1.4") && UpdateCheck.isNewer("1.10", than: "1.9") && UpdateCheck.isNewer("1.4.1", than: "1.4") && UpdateCheck.isNewer("2", than: "1.9.9"))
        #expect(!UpdateCheck.isNewer("1.4", than: "1.4") && !UpdateCheck.isNewer("1.4.0", than: "1.4") && !UpdateCheck.isNewer("1.4", than: "1.5") && !UpdateCheck.isNewer("nonsense", than: "1.4"))
    }

    @Test func onlyOpensItsOwnPage() throws {
        func release(_ page: String) throws -> UpdateCheck.Release {
            try JSONDecoder().decode(UpdateCheck.Release.self, from: Data(#"{"tag_name":"v1.6","html_url":"\#(page)","name":"x"}"#.utf8))
        }
        let good = try release("https://github.com/alimardani94/dancify/releases/tag/v1.6")
        #expect(good.version == "1.6" && good.isGenuine)
        #expect(try !release("https://github.com.example.com/alimardani94/dancify/").isGenuine)
        #expect(try !release("https://github.com/somebody/else").isGenuine)
        #expect(try !release("file:///alimardani94/dancify/").isGenuine)
    }

    // MARK: The day

    @Test func nightsAndSpecialDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func at(_ month: Int, _ day: Int, _ hour: Int = 12) throws -> Date { try #require(calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))) }
        #expect(try Day.isLate(at(6, 1, 23), calendar) && Day.isLate(at(6, 1, 4), calendar))
        #expect(try !Day.isLate(at(6, 1, 5), calendar) && !Day.isLate(at(6, 1, 22), calendar))
        #expect(try Day.hat(at(12, 24), calendar) == .santa && Day.hat(at(12, 31, 23), calendar) == .party && Day.hat(at(1, 1, 0), calendar) == .party)
        #expect(try Day.hat(at(12, 28), calendar) == nil && Day.hat(at(7, 14), calendar) == nil)
    }
}

@Suite struct HatTests {
    /// A ball for a head, with something on top.
    private func brow(with extra: [V3]) -> Brow {
        let ball = stride(from: Float(0), to: 1, by: 0.02).flatMap { v in
            stride(from: Float(0), to: 2 * .pi, by: 0.1).map { a in V3(0.15 * sin(v * .pi) * cos(a), 0.15 - 0.15 * cos(v * .pi), 0.15 * sin(v * .pi) * sin(a)) }
        }
        return Brow(height: 0.2, points: ball + extra, headSize: 1)
    }

    @Test func aHatSitsOnTheHeadAndNotOnWhatSticksOut() {
        let up = stride(from: Float(0.28), to: 0.5, by: 0.005)
        #expect(abs(brow(with: []).top - 0.3) < 0.02)
        #expect(brow(with: up.flatMap { y in [-0.09, -0.04, 0.04, 0.09].map { V3($0, y, 0.02) } }).top < 0.32, "ears")
        #expect(brow(with: up.flatMap { y in [-0.12, 0, 0.12].map { V3(0.015, y, $0) } }).top < 0.32, "a crest")
        #expect(brow(with: up.flatMap { y in [V3(0.04, y, 0), V3(0, y, 0.04)] }).top < 0.32, "a pompom")
    }
}
