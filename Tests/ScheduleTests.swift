import Foundation

@main
struct ScheduleTests {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        func date(_ value: String) -> Date {
            let formatter = ISO8601DateFormatter()
            return formatter.date(from: value)!
        }
        // Monday, October 19, 2026, 9–11 PM Singapore time.
        let weekly = FocusSchedule(weekdays: [2], startMinute: 1260, endMinute: 1380)
        assert(weekly.activeInterval(at: date("2026-10-19T12:59:59Z"), calendar: calendar) == nil)
        assert(weekly.activeInterval(at: date("2026-10-19T13:00:00Z"), calendar: calendar) != nil)
        assert(weekly.activeInterval(at: date("2026-10-19T14:59:59Z"), calendar: calendar) != nil)
        assert(weekly.activeInterval(at: date("2026-10-19T15:00:00Z"), calendar: calendar) == nil)
        assert(weekly.activeInterval(at: date("2026-10-20T13:00:00Z"), calendar: calendar) == nil)
        assert(weekly.activeInterval(at: date("2026-10-26T13:00:00Z"), calendar: calendar) != nil)

        let overnight = FocusSchedule(weekdays: [7], startMinute: 1260, endMinute: 60)
        assert(overnight.activeInterval(at: date("2026-10-17T16:30:00Z"), calendar: calendar) != nil)
        assert(overnight.activeInterval(at: date("2026-10-17T17:00:00Z"), calendar: calendar) == nil)
        assert(overnight.activeInterval(at: date("2026-10-18T16:30:00Z"), calendar: calendar) == nil)

        var once = FocusSchedule(weekdays: [], startMinute: 1260, endMinute: 60,
                                 date: date("2026-10-19T04:00:00Z"))
        assert(once.activeInterval(at: date("2026-10-19T16:30:00Z"), calendar: calendar) != nil)
        assert(once.activeInterval(at: date("2026-10-26T16:30:00Z"), calendar: calendar) == nil)
        once.isEnabled = false
        assert(once.activeInterval(at: date("2026-10-19T16:30:00Z"), calendar: calendar) == nil)
        let zero = FocusSchedule(weekdays: [2], startMinute: 1260, endMinute: 1260)
        assert(zero.activeInterval(at: date("2026-10-19T13:00:00Z"), calendar: calendar) == nil)

        // Spring-forward skips 2:30 AM: Calendar advances it to 3 AM.
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let spring = FocusSchedule(weekdays: [1], startMinute: 150, endMinute: 240)
        assert(spring.activeInterval(at: date("2026-03-08T07:15:00Z"), calendar: calendar) != nil)
        assert(spring.activeInterval(at: date("2026-03-08T08:00:00Z"), calendar: calendar) == nil)
        let fall = FocusSchedule(weekdays: [1], startMinute: 60, endMinute: 120)
        assert(fall.activeInterval(at: date("2026-11-01T05:30:00Z"), calendar: calendar) != nil)
        assert(fall.activeInterval(at: date("2026-11-01T06:30:00Z"), calendar: calendar) != nil)

        let legacy = try JSONDecoder().decode(FocusShieldState.self, from: Data("{\"mode\":\"inactive\"}".utf8))
        assert(legacy.schedules.isEmpty)
        var state = FocusShieldState()
        state.schedules = [weekly, overnight, once]
        let restored = try JSONDecoder().decode(FocusShieldState.self, from: JSONEncoder().encode(state))
        assert(restored == state)

        // Shared activation uses the current local calendar, just like both helpers.
        let now = Date()
        let local = Calendar.current
        let minute = local.component(.hour, from: now) * 60 + local.component(.minute, from: now)
        state.schedules = [FocusSchedule(weekdays: [local.component(.weekday, from: now)],
                                         startMinute: minute, endMinute: (minute + 30) % 1440)]
        assert(state.isActive(at: now))
        assert(!state.isManualFocusActive(at: now))
        assert(state.activeEndDate(at: now)! > now)
        state.mode = .timed
        state.endDate = now.addingTimeInterval(7200)
        assert(state.activeEndDate(at: now) == state.endDate)
        state.reconcileExpiration(at: now.addingTimeInterval(7201))
        assert(state.mode == .inactive)
        assert(state.schedules.count == 1)
        print("Schedule tests passed: weekly, boundaries, overnight, one-time, disabled, DST, persistence, and manual overlap.")
    }
}
