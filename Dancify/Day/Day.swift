import Foundation

/// Something for a special day.
enum Hat: CaseIterable, Sendable { case santa, party }

/// What the clock and the calendar on the wall mean to a dancer.
enum Day {
    /// Between eleven and five they are tired.
    static func isLate(_ now: Date, _ calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return hour >= 23 || hour < 5
    }

    static func hat(_ now: Date, _ calendar: Calendar = Calendar(identifier: .gregorian)) -> Hat? {
        switch (calendar.component(.month, from: now), calendar.component(.day, from: now)) {
        case (12, 1...26): .santa
        case (12, 31), (1, 1): .party
        default: nil
        }
    }
}
