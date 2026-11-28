import Foundation

struct BlockedApplication: Codable, Equatable, Hashable, Identifiable {
    let bundleIdentifier: String
    let name: String
    let path: String

    var id: String { bundleIdentifier }
}

struct FocusSchedule: Codable, Equatable, Identifiable {
    var id = UUID()
    var weekdays: Set<Int> // Calendar weekdays: Sunday = 1, Saturday = 7.
    var startMinute: Int
    var endMinute: Int
    var date: Date? = nil // nil repeats weekly; otherwise runs on this local date.
    var isEnabled = true

    func activeInterval(at now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard isEnabled, (0..<1440).contains(startMinute),
              (0..<1440).contains(endMinute), startMinute != endMinute else { return nil }
        // An overnight window belongs to its starting day.
        for offset in [-1, 0] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            if let date {
                guard calendar.isDate(day, inSameDayAs: date) else { continue }
            } else {
                guard weekdays.contains(calendar.component(.weekday, from: day)) else { continue }
            }
            guard let endDay = calendar.date(byAdding: .day, value: endMinute < startMinute ? 1 : 0, to: day),
                  let start = calendar.date(bySettingHour: startMinute / 60, minute: startMinute % 60, second: 0, of: day),
                  let end = calendar.date(bySettingHour: endMinute / 60, minute: endMinute % 60, second: 0, of: endDay),
                  end > start else { continue }
            if start <= now && now < end { return DateInterval(start: start, end: end) }
        }
        return nil
    }
}

struct FocusShieldState: Codable, Equatable {
    enum Mode: String, Codable {
        case inactive
        case timed
        case untilStopped
    }

    var blockedApplications: [BlockedApplication] = []
    var blockedDomains: [String] = []
    var mode: Mode = .inactive
    var endDate: Date?
    var schedules: [FocusSchedule] = []

    func isScheduledFocusActive(at date: Date = Date()) -> Bool {
        schedules.contains { $0.activeInterval(at: date) != nil }
    }

    func isManualFocusActive(at date: Date = Date()) -> Bool {
        switch mode {
        case .inactive, .untilStopped:
            return false
        case .timed:
            return endDate.map { $0 > date } ?? false
        }
    }

    func isActive(at date: Date = Date()) -> Bool {
        isManualFocusActive(at: date) || isScheduledFocusActive(at: date)
    }

    func activeEndDate(at date: Date = Date()) -> Date? {
        let scheduledEnds = schedules.compactMap { $0.activeInterval(at: date)?.end }
        return (scheduledEnds + (isManualFocusActive(at: date) ? [endDate].compactMap { $0 } : [])).max()
    }

    mutating func reconcileExpiration(at date: Date = Date()) {
        // Migrate sessions created by older releases, which allowed an indefinite mode.
        if mode == .untilStopped {
            mode = .inactive
            endDate = nil
        }
        if mode == .timed, !isManualFocusActive(at: date) {
            mode = .inactive
            endDate = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case blockedApplications
        case blockedDomains
        case mode
        case endDate
        case schedules
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        blockedApplications = try container.decodeIfPresent([BlockedApplication].self, forKey: .blockedApplications) ?? []
        blockedDomains = try container.decodeIfPresent([String].self, forKey: .blockedDomains) ?? []
        mode = try container.decodeIfPresent(Mode.self, forKey: .mode) ?? .inactive
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        schedules = try container.decodeIfPresent([FocusSchedule].self, forKey: .schedules) ?? []
    }
}

enum FocusStateStore {
    static let directoryName = "FocusShield"
    static let fileName = "state.json"

    static var applicationSupportDirectory: URL {
        if let overridePath = ProcessInfo.processInfo.environment["FOCUS_SHIELD_STATE_DIRECTORY"],
           !overridePath.isEmpty {
            return URL(fileURLWithPath: overridePath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    static var stateURL: URL {
        applicationSupportDirectory.appendingPathComponent(fileName)
    }

    static func load(now: Date = Date()) -> FocusShieldState {
        guard
            let data = try? Data(contentsOf: stateURL),
            var state = try? JSONDecoder().decode(FocusShieldState.self, from: data)
        else {
            return FocusShieldState()
        }

        state.reconcileExpiration(at: now)
        return state
    }

    static func save(_ state: FocusShieldState) throws {
        try FileManager.default.createDirectory(
            at: applicationSupportDirectory,
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

}
