import Foundation

/// Auswertung der Zeitplanzeilen der Tauchpumpe (API.md, `schedules.circulation`, inkl. optionalem `cycle`).
/// Reine Funktionen ohne Zustand: der Mock benutzt sie als Nachbildung der Firmware, die App für „nächster Lauf“.
///
/// Regeln (API v1.1):
/// - Das Fenster beginnt zu `start_local` und endet zu `end_local` (`end` < `start`: über Mitternacht, der Abendteil gehört
///   zum Starttag, der Morgenteil zum Vortag).
/// - Ohne `cycle` läuft die Pumpe im ganzen Fenster. Mit `cycle` schaltet sie zu Fensterbeginn an, läuft `on_s`,
///   pausiert `off_s` und wiederholt das; am Fensterende ist immer Schluss (auch mitten in `on_s`).
/// - Mehrere Zeilen: Die Pumpe läuft, sobald **eine** Zeile „an“ verlangt (ODER).
nonisolated enum CirculationPlan {
    enum Phase: Equatable {
        case outside
        case running(secondsLeft: Int)
        case paused
    }

    static func secondsOfDay(_ text: String) -> Int {
        let p = text.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 3600 + p[1] * 60 : 0
    }

    static func calendar(_ timeZone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    /// Phase einer einzelnen Zeile zum Zeitpunkt `date`.
    static func phase(of schedule: CirculationSchedule, at date: Date, timeZone: TimeZone) -> Phase {
        guard schedule.enabled else { return .outside }
        let cal = calendar(timeZone)
        let parts = cal.dateComponents([.weekday, .hour, .minute, .second], from: date)
        let today = Weekday(calendarWeekday: parts.weekday ?? 1)
        let now = (parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60 + (parts.second ?? 0)
        let start = secondsOfDay(schedule.startLocal), end = secondsOfDay(schedule.endLocal)

        let elapsed: Int, length: Int
        if start <= end {
            guard schedule.days.contains(today), now >= start, now < end else { return .outside }
            (elapsed, length) = (now - start, end - start)
        } else if schedule.days.contains(today), now >= start {
            (elapsed, length) = (now - start, end + 86_400 - start)
        } else if schedule.days.contains(today.previous), now < end {
            (elapsed, length) = (now + 86_400 - start, end + 86_400 - start)
        } else {
            return .outside
        }
        let untilWindowEnd = length - elapsed
        guard let cycle = schedule.cycle, cycle.onS > 0, cycle.offS > 0 else { return .running(secondsLeft: untilWindowEnd) }
        let position = elapsed % (cycle.onS + cycle.offS)
        return position < cycle.onS ? .running(secondsLeft: min(cycle.onS - position, untilWindowEnd)) : .paused
    }

    /// Verlangt der Zeitplan jetzt Wasser? (ODER über alle Zeilen)
    static func wantsPump(_ schedules: [CirculationSchedule], at date: Date, timeZone: TimeZone) -> Bool {
        schedules.contains { if case .running = phase(of: $0, at: date, timeZone: timeZone) { true } else { false } }
    }

    /// Geplante Läufe am Kalendertag von `date` als Anteile des Tages (0 = 0 Uhr, 1 = 24 Uhr), sortiert und ohne Überlappung.
    /// Das ist der Plan nach Uhrzeit, keine Messung, ob die Pumpe wirklich lief.
    static func dayRuns(_ schedules: [CirculationSchedule], on date: Date, timeZone: TimeZone) -> [ClosedRange<Double>] {
        let today = Weekday(calendarWeekday: calendar(timeZone).component(.weekday, from: date))
        var runs: [(Int, Int)] = []
        for row in schedules where row.enabled {
            let start = secondsOfDay(row.startLocal), end = secondsOfDay(row.endLocal)
            guard start != end else { continue }
            let length = start < end ? end - start : end + 86_400 - start
            // Fenster von heute und das von gestern, das über Mitternacht reicht.
            for (day, begin) in [(today, start), (today.previous, start - 86_400)] where row.days.contains(day) {
                let cycle = row.cycle.flatMap { $0.onS > 0 && $0.offS > 0 ? $0 : nil }
                let period = cycle.map { $0.onS + $0.offS } ?? length
                for at in stride(from: 0, to: length, by: period) {
                    let lo = max(begin + at, 0), hi = min(begin + min(at + (cycle?.onS ?? length), length), 86_400)
                    if hi > lo { runs.append((lo, hi)) }
                }
            }
        }
        var merged: [(Int, Int)] = []
        for run in runs.sorted(by: { $0.0 < $1.0 }) {
            if let last = merged.last, run.0 <= last.1 { merged[merged.count - 1].1 = max(last.1, run.1) } else { merged.append(run) }
        }
        let day: Double = 86_400
        return merged.map { run in
            let lo: Double = Double(run.0) / day
            let hi: Double = Double(run.1) / day
            return ClosedRange(uncheckedBounds: (lower: lo, upper: hi))
        }
    }

    /// Uhrzeit von `date` als Anteil des Tages (passend zu `dayRuns`).
    static func dayFraction(_ date: Date, timeZone: TimeZone) -> Double {
        let p = calendar(timeZone).dateComponents([.hour, .minute, .second], from: date)
        let hours: Int = p.hour ?? 0, minutes: Int = p.minute ?? 0, seconds: Int = p.second ?? 0
        return Double(hours * 3600 + minutes * 60 + seconds) / 86_400
    }

    /// Nächster Einschaltzeitpunkt **nach** `date` (höchstens 8 Tage voraus), `nil` ohne aktive Zeile.
    static func nextRun(_ schedules: [CirculationSchedule], after date: Date, timeZone: TimeZone) -> Date? {
        let cal = calendar(timeZone)
        let dayStart = cal.startOfDay(for: date)
        var best: Date?
        for schedule in schedules where schedule.enabled {
            let start = secondsOfDay(schedule.startLocal), end = secondsOfDay(schedule.endLocal)
            let length = start < end ? end - start : (start > end ? end + 86_400 - start : 0)
            guard length > 0 else { continue }
            let period = schedule.cycle.map { $0.onS + $0.offS } ?? 0
            // Ein Fenster ist kürzer als ein Tag, also folgen die Kandidaten einer Zeile zeitlich aufeinander, und nach dem ersten
            // Treffer kommt kein früherer mehr. Ausnahme: Eine Uhrzeit, die es wegen der Zeitumstellung nicht gibt, verschiebt der
            // Kalender nach hinten, teils um einen ganzen Tag. Nach so einem Kandidaten geht die Suche weiter.
            row: for offset in -1...8 {
                guard let day = cal.date(byAdding: .day, value: offset, to: dayStart),
                      schedule.days.contains(Weekday(calendarWeekday: cal.component(.weekday, from: day))) else { continue }
                var k = 0
                while true {
                    let at = k * period
                    if k > 0 && (period <= 0 || at >= length) { break }
                    // `phase` rechnet mit Uhrzeiten, also muss auch der Kandidat eine Uhrzeit sein (Zeitumstellung).
                    // Die Gegenprüfung verwirft Zeiten, die es in dieser Nacht nicht gibt.
                    if let candidate = wallClock(start + at, after: day, cal), candidate > date {
                        let isEarlier = best.map { candidate < $0 } ?? true
                        let isHit = if isEarlier, case .running = phase(of: schedule, at: candidate, timeZone: timeZone) { true } else { false }
                        if isHit { best = candidate }
                        if isHit || !isEarlier, shows(start + at, after: day, candidate, cal) { break row }
                    }
                    if period <= 0 { break }
                    k += 1
                }
            }
        }
        return best
    }

    /// Nächste geplante Düngergabe **nach** `date`, `nil` ohne aktiven Eintrag.
    static func nextDose(_ schedules: [DosingSchedule], after date: Date, timeZone: TimeZone) -> Date? {
        let cal = calendar(timeZone), dayStart = cal.startOfDay(for: date)
        return schedules.filter(\.enabled).flatMap { row in
            (0...7).compactMap { offset -> Date? in
                guard let day = cal.date(byAdding: .day, value: offset, to: dayStart),
                      row.days.contains(Weekday(calendarWeekday: cal.component(.weekday, from: day))),
                      let at = wallClock(secondsOfDay(row.timeLocal), after: day, cal), at > date else { return nil }
                return at
            }
        }.min()
    }

    /// Zeigt die Uhr bei `date` wirklich `seconds` nach Mitternacht von `day`? `false`, wenn `wallClock` ausweichen musste.
    private static func shows(_ seconds: Int, after day: Date, _ date: Date, _ cal: Calendar) -> Bool {
        guard let target = cal.date(byAdding: .day, value: seconds / 86_400, to: day), cal.isDate(date, inSameDayAs: target) else { return false }
        let p = cal.dateComponents([.hour, .minute, .second], from: date)
        return (p.hour ?? 0) * 3600 + (p.minute ?? 0) * 60 + (p.second ?? 0) == seconds % 86_400
    }

    /// Zeitpunkt, an dem die Uhr `seconds` nach Mitternacht von `day` zeigt (ab 86400 am Folgetag).
    private static func wallClock(_ seconds: Int, after day: Date, _ cal: Calendar) -> Date? {
        guard let target = cal.date(byAdding: .day, value: seconds / 86_400, to: day) else { return nil }
        let s = seconds % 86_400
        return cal.date(bySettingHour: s / 3600, minute: s / 60 % 60, second: s % 60, of: target)
    }
}
