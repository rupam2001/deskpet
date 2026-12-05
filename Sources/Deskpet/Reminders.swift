import Foundation

struct Reminder: Codable, Equatable {
    var id: UUID
    var text: String
    var due: Date
}

/// The list of reminders, saved between launches.
final class Reminders {
    static let shared = Reminders()
    static let didChange = Notification.Name("DeskpetRemindersDidChange")

    enum AddResult {
        case added(Reminder)
        /// Another reminder already sits at that same minute.
        case conflict(Reminder)
    }

    private(set) var items: [Reminder] = []
    private let key = "reminders"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([Reminder].self, from: data) {
            items = list.sorted { $0.due < $1.due }
        }
    }

    private static func minute(_ d: Date) -> Int { Int(d.timeIntervalSince1970 / 60) }

    func add(_ text: String, due: Date) -> AddResult {
        if let clash = items.first(where: { Self.minute($0.due) == Self.minute(due) }) { return .conflict(clash) }
        let r = Reminder(id: UUID(), text: text, due: due)
        items.append(r)
        items.sort { $0.due < $1.due }
        save()
        return .added(r)
    }

    func remove(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        save()
    }

    func contains(_ id: UUID) -> Bool { items.contains { $0.id == id } }

    /// The earliest reminder that has come due.
    func nextDue(now: Date = Date()) -> Reminder? {
        let t = now.timeIntervalSinceReferenceDate
        for r in items where r.due.timeIntervalSinceReferenceDate <= t { return r }
        return nil
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
        NotificationCenter.default.post(name: Reminders.didChange, object: self)
    }

    // MARK: Describing times

    /// "5:30 PM", "tomorrow 9:00 AM" or "Mon 7 Dec, 9:00 AM".
    static func clock(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = .current
        f.dateStyle = .none
        f.timeStyle = .short
        let time = f.string(from: date)
        if cal.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow \(time)"
        }
        f.timeStyle = .none
        f.dateFormat = "EEE d MMM"
        return "\(f.string(from: date)), \(time)"
    }

    /// Spoken style: "in 10 minutes" when it's soon, otherwise the clock time.
    static func when(_ date: Date, now: Date = Date()) -> String {
        let secs = date.timeIntervalSince(now)
        if secs < 45 { return "in \(max(1, Int(secs.rounded()))) seconds" }
        if secs < 90 { return "in a minute" }
        if secs < 90 * 60 { return "in \(Int((secs / 60).rounded())) minutes" }
        return "at " + clock(date, now: now)
    }
}

/// Understands things like "in ten minutes to drink water", "at 5:30 pm to call mom",
/// "tomorrow at 9 to send the report" or "to stretch in half an hour".
enum ReminderParser {
    struct Result {
        var text: String
        var due: Date
    }

    private static let small: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
        "forty": 40, "fifty": 50, "sixty": 60, "ninety": 90,
    ]
    private static let tens: Set<String> = ["twenty", "thirty", "forty", "fifty"]
    private static let units: [String: Double] = [
        "second": 1, "seconds": 1, "sec": 1, "secs": 1,
        "minute": 60, "minutes": 60, "min": 60, "mins": 60,
        "hour": 3600, "hours": 3600, "hr": 3600, "hrs": 3600,
        "day": 86400, "days": 86400,
    ]

    /// A whole number starting at tokens[i]: its value and how many tokens it used.
    private static func number(_ t: [String], _ i: Int) -> (Double, Int)? {
        guard i < t.count else { return nil }
        if let v = Double(t[i]) { return (v, 1) }
        guard let v = small[t[i]] else { return nil }
        if tens.contains(t[i]), i + 1 < t.count, let u = small[t[i + 1]], u >= 1, u <= 9, t[i + 1] != "a", t[i + 1] != "an" {
            return (Double(v + u), 2)
        }
        return (Double(v), 1)
    }

    /// "10 minutes", "an hour", "half an hour", "an hour and a half", "two hours".
    private static func duration(_ t: [String], _ i: Int) -> (seconds: Double, used: Int)? {
        guard i < t.count else { return nil }
        if t[i] == "half", i + 2 < t.count, t[i + 1] == "an", t[i + 2] == "hour" { return (1800, 3) }
        guard let (n, used) = number(t, i), i + used < t.count, let unit = units[t[i + used]] else { return nil }
        var secs = n * unit
        var total = used + 1
        // "an hour and a half"
        if i + total + 2 < t.count + 0, t[i + total] == "and", t[i + total + 1] == "a", t[i + total + 2] == "half" {
            secs += unit / 2
            total += 3
        }
        return (secs, total)
    }

    /// "5", "5:30", "five thirty", with optional am/pm after. Returns hour (as said), minute, meridiem, tokens used.
    private static func clockTime(_ t: [String], _ i: Int) -> (h: Int, m: Int, mer: String?, used: Int)? {
        guard i < t.count else { return nil }
        if t[i] == "noon" { return (12, 0, "pm", 1) }
        if t[i] == "midnight" { return (12, 0, "am", 1) }
        var h = 0, m = 0, used = 0
        let tok = t[i]
        if tok.contains(":") {
            let p = tok.split(separator: ":")
            guard p.count == 2, let hh = Int(p[0]), let mm = Int(p[1]) else { return nil }
            h = hh; m = mm; used = 1
        } else if let hh = Int(tok), tok.count <= 2 {
            h = hh; used = 1
        } else if let hh = Int(tok), tok.count >= 3, tok.count <= 4 {   // "530"
            h = hh / 100; m = hh % 100; used = 1
        } else if let (v, u) = number(t, i), u == 1, v >= 1, v <= 12 {
            h = Int(v); used = 1
            // "five thirty", "five fifteen", "five forty five"
            if let (mv, mu) = number(t, i + 1), mv >= 10, mv < 60, small[t[i + 1]] != nil {
                m = Int(mv); used += mu
            }
        } else { return nil }
        guard h >= 0, h <= 24, m >= 0, m < 60 else { return nil }
        var mer: String?
        if i + used < t.count, t[i + used] == "am" || t[i + used] == "pm" { mer = t[i + used]; used += 1 }
        if i + used < t.count, t[i + used] == "oclock" { used += 1 }
        return (h, m, mer, used)
    }

    static func parse(_ words: [String], now: Date = Date()) -> Result? {
        var t = words
        // Drop the lead-in: "remind me", "set a reminder", "reminder".
        if let k = t.firstIndex(where: { $0 == "remind" || $0 == "reminder" }) { t = Array(t[(k + 1)...]) }
        if t.first == "me" { t.removeFirst() }

        var remove = IndexSet()
        var due: Date?
        var dayOffset: Int?
        let cal = Calendar.current

        var i = 0
        while i < t.count {
            let w = t[i]
            if w == "tomorrow" { dayOffset = 1; remove.insert(i); i += 1; continue }
            if w == "today" || w == "tonight" { dayOffset = 0; remove.insert(i); i += 1; continue }
            if ["in", "after", "within"].contains(w) || (w == "for" && i == 0), let d = duration(t, i + 1), due == nil {
                due = now.addingTimeInterval(d.seconds)
                remove.formUnion(IndexSet(i..<(i + 1 + d.used)))
                i += 1 + d.used
                continue
            }
            if ["at", "by", "for"].contains(w), w != "for" || i == 0, let c = clockTime(t, i + 1), due == nil {
                due = resolve(c.h, c.m, c.mer, dayOffset: dayOffset, now: now, cal: cal)
                remove.formUnion(IndexSet(i..<(i + 1 + c.used)))
                i += 1 + c.used
                continue
            }
            i += 1
        }
        if due == nil, let day = dayOffset, day > 0 {
            due = cal.date(bySettingHour: 9, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: now) ?? now)
        } else if let d = due, let day = dayOffset, day > 0, cal.isDate(d, inSameDayAs: now) {
            due = cal.date(byAdding: .day, value: day, to: d)
        }
        guard let when = due else { return nil }
        // "tomorrow at 9" resolved before "tomorrow" was seen? Both orders are handled above.

        var rest = t.enumerated().filter { !remove.contains($0.offset) }.map { $0.element }
        while let f = rest.first, ["to", "that", "about", "me", "of", "please", "and"].contains(f) { rest.removeFirst() }
        while let l = rest.last, ["to", "that", "about", "please", "and", "at", "in", "for", "by"].contains(l) { rest.removeLast() }
        var text = rest.joined(separator: " ")
        if text.isEmpty { text = "Reminder" }
        text = text.prefix(1).uppercased() + text.dropFirst()
        return Result(text: text, due: when)
    }

    private static func resolve(_ hour: Int, _ minute: Int, _ mer: String?, dayOffset: Int?, now: Date, cal: Calendar) -> Date? {
        func make(_ h: Int, plusDays d: Int) -> Date? {
            let day = cal.date(byAdding: .day, value: d, to: now) ?? now
            return cal.date(bySettingHour: h, minute: minute, second: 0, of: day)
        }
        let day = dayOffset ?? 0
        var candidates: [Int]
        if let mer {
            var h = hour % 12
            if mer == "pm" { h += 12 }
            candidates = [h]
        } else if hour > 12 || hour == 0 {
            candidates = [hour % 24]
        } else if day > 0 {
            // Tomorrow with no am/pm: mornings from 7 to 11, otherwise the afternoon.
            candidates = [(7...11).contains(hour) ? hour : (hour % 12) + 12]
        } else {
            candidates = [hour % 12, hour % 12 + 12]
        }
        let dates = candidates.compactMap { make($0, plusDays: day) }
        if let future = dates.filter({ $0 > now.addingTimeInterval(5) }).min() { return future }
        // Already past today: the next one is tomorrow.
        return dates.compactMap { cal.date(byAdding: .day, value: 1, to: $0) }.min()
    }
}
