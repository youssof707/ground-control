import Foundation

enum RelativeTime {
    static func past(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 45 { return "just now" }
        if seconds < 3600 { return "\(max(1, Int(seconds / 60)))m ago" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h ago" }
        let calendar = Calendar.current
        if calendar.isDateInYesterday(date) { return "yesterday" }
        if seconds < 86400 * 7 { return "\(Int(seconds / 86400))d ago" }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    static func future(_ date: Date, now: Date = .now) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds < 45 { return "now" }
        if seconds < 3600 { return "in \(max(1, Int((seconds / 60).rounded())))m" }
        if seconds < 3600 * 12 {
            let hours = Int(seconds / 3600)
            let minutes = Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)
            return minutes > 0 && hours < 3 ? "in \(hours)h \(minutes)m" : "in \(hours)h"
        }
        return clock(date, now: now)
    }

    static func clock(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "today \(time)" }
        if calendar.isDateInTomorrow(date) { return "tomorrow \(time)" }
        if calendar.isDateInYesterday(date) { return "yesterday \(time)" }
        if abs(date.timeIntervalSince(now)) < 86400 * 6 {
            return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)"
        }
        return "\(date.formatted(.dateTime.month(.abbreviated).day())) \(time)"
    }
}
