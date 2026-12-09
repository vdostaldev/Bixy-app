import Foundation
import SwiftData

/// One tracking session. Stored locally with SwiftData; nothing leaves the phone.
@Model
final class SessionRecord {
    var start: Date
    var end: Date
    var uprightSeconds: Double
    var slouchSeconds: Double
    var slouchCount: Int

    init(start: Date) {
        self.start = start
        self.end = start
        self.uprightSeconds = 0
        self.slouchSeconds = 0
        self.slouchCount = 0
    }

    var trackedSeconds: Double { uprightSeconds + slouchSeconds }

    var uprightFraction: Double? {
        trackedSeconds > 0 ? uprightSeconds / trackedSeconds : nil
    }

    /// Counts toward the streak: at least 10 minutes and at least 70 % upright.
    var qualifiesForStreak: Bool {
        trackedSeconds >= 600 && (uprightFraction ?? 0) >= 0.7
    }
}

struct DayStat: Identifiable {
    let date: Date
    var uprightSeconds: Double = 0
    var slouchSeconds: Double = 0
    var slouchCount = 0
    var qualifies = false

    var id: Date { date }
    var trackedSeconds: Double { uprightSeconds + slouchSeconds }
    var uprightPercent: Int? {
        trackedSeconds > 0 ? Int((uprightSeconds / trackedSeconds * 100).rounded()) : nil
    }
}

enum Stats {
    static func byDay(_ records: [SessionRecord], calendar: Calendar = .current) -> [Date: DayStat] {
        var days: [Date: DayStat] = [:]
        for record in records {
            let day = calendar.startOfDay(for: record.start)
            var stat = days[day] ?? DayStat(date: day)
            stat.uprightSeconds += record.uprightSeconds
            stat.slouchSeconds += record.slouchSeconds
            stat.slouchCount += record.slouchCount
            if record.qualifiesForStreak { stat.qualifies = true }
            days[day] = stat
        }
        return days
    }

    /// The last `count` days ending today, including days without sessions.
    static func lastDays(_ count: Int, from records: [SessionRecord], calendar: Calendar = .current) -> [DayStat] {
        let days = byDay(records, calendar: calendar)
        let today = calendar.startOfDay(for: Date())
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return days[day] ?? DayStat(date: day)
        }
    }

    /// Consecutive qualifying days ending today (or yesterday, if today does not qualify yet).
    static func streak(_ records: [SessionRecord], calendar: Calendar = .current) -> Int {
        let days = byDay(records, calendar: calendar)
        var day = calendar.startOfDay(for: Date())
        if days[day]?.qualifies != true {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days[day]?.qualifies == true {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    static func today(_ records: [SessionRecord], calendar: Calendar = .current) -> DayStat {
        let day = calendar.startOfDay(for: Date())
        return byDay(records.filter { calendar.isDate($0.start, inSameDayAs: day) }, calendar: calendar)[day]
            ?? DayStat(date: day)
    }
}
