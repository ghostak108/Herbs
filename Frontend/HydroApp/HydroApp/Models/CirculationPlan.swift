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
            for offset in -1...8 {
                guard let day = cal.date(byAdding: .day, value: offset, to: dayStart),
                      schedule.days.contains(Weekday(calendarWeekday: cal.component(.weekday, from: day))) else { continue }
                var k = 0
                while true {
                    let at = k * period
                    if k > 0 && (period <= 0 || at >= length) { break }
                    if let candidate = cal.date(byAdding: .second, value: start + at, to: day), candidate > date,
                       best == nil || candidate < best! { best = candidate }
                    if period <= 0 { break }
                    k += 1
                }
            }
        }
        return best
    }
}
