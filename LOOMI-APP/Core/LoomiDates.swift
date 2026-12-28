import Foundation

/// Dates in history and the report. Always the Gregorian calendar, also when the device uses the Islamic one.
struct LoomiDates {
    let locale: Locale
    var timeZone: TimeZone = .autoupdatingCurrent

    static var onScreen: LoomiDates { LoomiDates(locale: .current) }
    static func report(isArabic: Bool, timeZone: TimeZone = .autoupdatingCurrent) -> LoomiDates {
        LoomiDates(locale: Locale(identifier: isArabic ? "ar_SA" : "en_US"), timeZone: timeZone)
    }

    private var isArabic: Bool { locale.language.languageCode == .arabic }
    private func formatter() -> DateFormatter {
        let result = DateFormatter()
        result.locale = locale
        result.calendar = calendar
        result.timeZone = timeZone
        return result
    }
    var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.locale = locale
        result.timeZone = timeZone
        return result
    }
    private func text(_ date: Date, _ format: String) -> String {
        let formatter = formatter()
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// 7:40 AM, or 07:40 if the device uses 24 hours.
    func time(_ date: Date) -> String {
        let formatter = formatter()
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        return formatter.string(from: date)
    }
    /// Tue 22 Dec
    func day(_ date: Date) -> String { text(date, isArabic ? "EEEE d MMMM" : "EEE d MMM") }
    /// 22 Dec
    func shortDay(_ date: Date) -> String { text(date, isArabic ? "d MMMM" : "d MMM") }
    /// 22 December 2026
    func fullDay(_ date: Date) -> String { text(date, "d MMMM y") }
    /// Tue 22 Dec, 7:40 AM
    func dayAndTime(_ date: Date) -> String { day(date) + (isArabic ? "، " : ", ") + time(date) }
    /// 16 to 22 December 2026. The month and year are repeated only if they differ.
    func period(_ from: Date, _ to: Date) -> String {
        if calendar.isDate(from, inSameDayAs: to) { return fullDay(to) }
        let sameYear = calendar.isDate(from, equalTo: to, toGranularity: .year), sameMonth = calendar.isDate(from, equalTo: to, toGranularity: .month)
        return L10n.string("report.period_value", locale: locale, values: [text(from, sameMonth ? "d" : sameYear ? "d MMMM" : "d MMMM y"), fullDay(to)])
    }
    /// 2026-12-22, for the file name.
    func fileDay(_ date: Date) -> String {
        let formatter = formatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
