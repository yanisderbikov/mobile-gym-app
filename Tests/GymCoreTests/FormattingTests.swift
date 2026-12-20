import XCTest
@testable import GymCore

/// Russian text for numbers, sets, durations and dates.
final class FormattingTests: XCTestCase {
    // MARK: - Weight

    func testWeightHasNoTrailingZerosAndUsesAComma() {
        XCTAssertEqual(Fmt.weight(30), "30")
        XCTAssertEqual(Fmt.weight(32.5), "32,5")
        XCTAssertEqual(Fmt.weight(1.25), "1,25")
        XCTAssertEqual(Fmt.weight(0), "0")
        XCTAssertEqual(Fmt.weight(100), "100")
        XCTAssertEqual(Fmt.weight(2.50), "2,5")
        XCTAssertEqual(Fmt.weight(0.5), "0,5")
        XCTAssertEqual(Fmt.weight(62.75), "62,75")
        XCTAssertEqual(Fmt.weight(999.5), "999,5")
        XCTAssertEqual(Fmt.weight(10.1), "10,1")
        XCTAssertEqual(Fmt.weight(120.05), "120,05")
    }

    func testWeightIsRoundedToTwoDecimals() {
        XCTAssertEqual(Fmt.weight(32.567), "32,57")
        XCTAssertEqual(Fmt.weight(32.004), "32")
        XCTAssertEqual(Fmt.weight(0.999), "1")
        XCTAssertEqual(Fmt.weight(99.999), "100")
        XCTAssertEqual(Fmt.weight(0.004), "0")
        XCTAssertEqual(Fmt.weight(7.499), "7,5")
        // Floating point noise from arithmetic must not leak into the UI.
        XCTAssertEqual(Fmt.weight(0.1 + 0.2), "0,3")
        XCTAssertEqual(Fmt.weight(2.5 * 3), "7,5")
        XCTAssertEqual(Fmt.weight(1.1 * 3), "3,3")
    }

    func testWeightOfOddValuesNeverCrashes() {
        XCTAssertEqual(Fmt.weight(.nan), "0")
        XCTAssertEqual(Fmt.weight(.infinity), "0")
        XCTAssertEqual(Fmt.weight(-.infinity), "0")
        XCTAssertEqual(Fmt.weight(-0.0), "0")
        XCTAssertEqual(Fmt.weight(-0.001), "0", "No '-0' on screen")
        XCTAssertEqual(Fmt.weight(-2.5), "-2,5")
        XCTAssertEqual(Fmt.weight(1e20), "100000000000000000000", "A huge number must not trap on the Int conversion")
        XCTAssertFalse(Fmt.weight(.greatestFiniteMagnitude).isEmpty)
    }

    func testFormattedWeightParsesBack() {
        for value in [0, 1.25, 2.5, 20, 32.5, 47.75, 100, 102.5, 999.5] {
            XCTAssertEqual(Fmt.parseDecimal(Fmt.weight(value)), value)
        }
    }

    // MARK: - Parsing

    func testParseDecimalAcceptsCommaAndDot() {
        XCTAssertEqual(Fmt.parseDecimal("32,5"), 32.5)
        XCTAssertEqual(Fmt.parseDecimal("32.5"), 32.5)
        XCTAssertEqual(Fmt.parseDecimal(" 40 "), 40)
        XCTAssertEqual(Fmt.parseDecimal("\t1,25\n"), 1.25)
        XCTAssertEqual(Fmt.parseDecimal("0"), 0)
        XCTAssertEqual(Fmt.parseDecimal("0,0"), 0)
        XCTAssertEqual(Fmt.parseDecimal("007"), 7)
        XCTAssertEqual(Fmt.parseDecimal(",5"), 0.5)
        XCTAssertEqual(Fmt.parseDecimal("5,"), 5, "A separator typed last is not an error yet")
    }

    func testParseDecimalRejectsGarbage() {
        XCTAssertNil(Fmt.parseDecimal(""))
        XCTAssertNil(Fmt.parseDecimal("   "))
        XCTAssertNil(Fmt.parseDecimal("abc"))
        XCTAssertNil(Fmt.parseDecimal("12abc"))
        XCTAssertNil(Fmt.parseDecimal("12 кг"))
        XCTAssertNil(Fmt.parseDecimal("1,2,3"))
        XCTAssertNil(Fmt.parseDecimal("1.2.3"))
        XCTAssertNil(Fmt.parseDecimal("1 000"))
        XCTAssertNil(Fmt.parseDecimal(","))
        XCTAssertNil(Fmt.parseDecimal("."))
        XCTAssertNil(Fmt.parseDecimal("nan"))
        XCTAssertNil(Fmt.parseDecimal("inf"))
        XCTAssertNil(Fmt.parseDecimal("infinity"))
    }

    func testParseDecimalRejectsNegativeNumbers() {
        XCTAssertNil(Fmt.parseDecimal("-5"))
        XCTAssertNil(Fmt.parseDecimal("-0,5"))
        XCTAssertNil(Fmt.parseDecimal(" -32.5 "))
        XCTAssertNil(Fmt.parseDecimal("-0"))
        XCTAssertNil(Fmt.parseDecimal("−5"), "A typographic minus is not a number either")
    }

    func testParseDecimalAcceptsOnlyPlainDecimalNotation() {
        // `Double(String)` understands much more than a weight field should (pasted text).
        XCTAssertNil(Fmt.parseDecimal("1e3"))
        XCTAssertNil(Fmt.parseDecimal("1E3"))
        XCTAssertNil(Fmt.parseDecimal("0x10"))
        XCTAssertNil(Fmt.parseDecimal("0x1p3"))
        XCTAssertNil(Fmt.parseDecimal("+5"))
        XCTAssertNil(Fmt.parseDecimal("5 5"))
        XCTAssertNil(Fmt.parseDecimal("٣٠"), "Only the digits of the number pad")
        XCTAssertNil(Fmt.parseDecimal("½"))
        XCTAssertNil(Fmt.parseDecimal("30кг"))
        XCTAssertNil(Fmt.parseDecimal("3,,5"))
        XCTAssertEqual(Fmt.parseDecimal("999,5"), 999.5)
        XCTAssertEqual(Fmt.parseDecimal("0032,50"), 32.5)
        XCTAssertEqual(Fmt.parseDecimal("123456789"), 123_456_789, "Limits are the editor's job, not the parser's")
    }

    func testParseInt() {
        XCTAssertEqual(Fmt.parseInt("10"), 10)
        XCTAssertEqual(Fmt.parseInt(" 12 "), 12)
        XCTAssertEqual(Fmt.parseInt("0"), 0)
        XCTAssertEqual(Fmt.parseInt("007"), 7)
        XCTAssertNil(Fmt.parseInt(""))
        XCTAssertNil(Fmt.parseInt("  "))
        XCTAssertNil(Fmt.parseInt("1.5"))
        XCTAssertNil(Fmt.parseInt("1,5"))
        XCTAssertNil(Fmt.parseInt("-3"))
        XCTAssertNil(Fmt.parseInt("abc"))
        XCTAssertNil(Fmt.parseInt("12 раз"))
        XCTAssertNil(Fmt.parseInt("99999999999999999999999"))
        XCTAssertNil(Fmt.parseInt("+3"))
        XCTAssertNil(Fmt.parseInt("1 0"))
        XCTAssertNil(Fmt.parseInt("١٢"), "Only the digits of the number pad")
        XCTAssertNil(Fmt.parseInt("0x10"))
    }

    // MARK: - Plurals

    func testPluralForms() {
        func form(_ n: Int) -> String {
            Fmt.plural(n, "подход", "подхода", "подходов")
        }
        XCTAssertEqual(form(1), "подход")
        XCTAssertEqual(form(2), "подхода")
        XCTAssertEqual(form(3), "подхода")
        XCTAssertEqual(form(4), "подхода")
        XCTAssertEqual(form(5), "подходов")
        XCTAssertEqual(form(0), "подходов")
        XCTAssertEqual(form(10), "подходов")
        XCTAssertEqual(form(11), "подходов")
        XCTAssertEqual(form(12), "подходов")
        XCTAssertEqual(form(14), "подходов")
        XCTAssertEqual(form(19), "подходов")
        XCTAssertEqual(form(20), "подходов")
        XCTAssertEqual(form(21), "подход")
        XCTAssertEqual(form(22), "подхода")
        XCTAssertEqual(form(25), "подходов")
        XCTAssertEqual(form(100), "подходов")
        XCTAssertEqual(form(101), "подход")
        XCTAssertEqual(form(104), "подхода")
        XCTAssertEqual(form(111), "подходов")
        XCTAssertEqual(form(112), "подходов")
        XCTAssertEqual(form(121), "подход")
        XCTAssertEqual(form(1_000), "подходов")
        XCTAssertEqual(form(-1), "подход")
        XCTAssertEqual(form(-12), "подходов")
        XCTAssertEqual(form(-22), "подхода")
        XCTAssertEqual(form(Int.max), "подходов", "…807")
        XCTAssertEqual(form(Int.min), "подходов", "…808, and no overflow trap")
    }

    func testPluralFormsOfEveryNumberUpToAThousandFollowTheRule() {
        // Independent statement of the Russian rule: 11–14 are always "many", otherwise the last digit decides.
        for n in 0...1_000 {
            let expected: String
            if (11...14).contains(n % 100) {
                expected = "many"
            } else if n % 10 == 1 {
                expected = "one"
            } else if (2...4).contains(n % 10) {
                expected = "few"
            } else {
                expected = "many"
            }
            XCTAssertEqual(Fmt.plural(n, "one", "few", "many"), expected, "\(n)")
        }
    }

    func testCountedNouns() {
        XCTAssertEqual(Fmt.sets(1), "1 подход")
        XCTAssertEqual(Fmt.sets(2), "2 подхода")
        XCTAssertEqual(Fmt.sets(5), "5 подходов")
        XCTAssertEqual(Fmt.sets(11), "11 подходов")
        XCTAssertEqual(Fmt.sets(21), "21 подход")
        XCTAssertEqual(Fmt.sets(22), "22 подхода")
        XCTAssertEqual(Fmt.sets(0), "0 подходов")

        XCTAssertEqual(Fmt.exercises(1), "1 упражнение")
        XCTAssertEqual(Fmt.exercises(3), "3 упражнения")
        XCTAssertEqual(Fmt.exercises(5), "5 упражнений")
        XCTAssertEqual(Fmt.exercises(12), "12 упражнений")
        XCTAssertEqual(Fmt.exercises(21), "21 упражнение")
        XCTAssertEqual(Fmt.exercises(0), "0 упражнений")

        XCTAssertEqual(Fmt.reps(1), "1 повторение")
        XCTAssertEqual(Fmt.reps(4), "4 повторения")
        XCTAssertEqual(Fmt.reps(10), "10 повторений")
        XCTAssertEqual(Fmt.reps(111), "111 повторений")

        XCTAssertEqual(Fmt.workouts(1), "1 тренировка")
        XCTAssertEqual(Fmt.workouts(2), "2 тренировки")
        XCTAssertEqual(Fmt.workouts(5), "5 тренировок")
        XCTAssertEqual(Fmt.workouts(25), "25 тренировок")
        XCTAssertEqual(Fmt.workouts(31), "31 тренировка")
    }

    // MARK: - Sets

    func testWeightLabel() {
        XCTAssertEqual(Fmt.weightLabel(30, bodyweight: false), "30 кг")
        XCTAssertEqual(Fmt.weightLabel(32.5, bodyweight: false), "32,5 кг")
        XCTAssertEqual(Fmt.weightLabel(0, bodyweight: false), "0 кг")
        XCTAssertEqual(Fmt.weightLabel(0, bodyweight: true), "Свой вес")
        XCTAssertEqual(Fmt.weightLabel(10, bodyweight: true), "+10 кг")
        XCTAssertEqual(Fmt.weightLabel(2.5, bodyweight: true), "+2,5 кг")
    }

    func testSetLine() {
        // The sketch: "30кг × 10".
        XCTAssertEqual(Fmt.setLine(spec(30, 10), bodyweight: false), "30 кг × 10")
        XCTAssertEqual(Fmt.setLine(spec(102.5, 3), bodyweight: false), "102,5 кг × 3")
        XCTAssertEqual(Fmt.setLine(spec(0, 12), bodyweight: true), "Свой вес × 12")
        XCTAssertEqual(Fmt.setLine(spec(10, 8), bodyweight: true), "+10 кг × 8")
        XCTAssertEqual(Fmt.setLine(spec(0, 10), bodyweight: false), "0 кг × 10")
    }

    func testPlanSummaryForUniformSets() {
        XCTAssertEqual(Fmt.planSummary(specs(3, 30, 10), bodyweight: false), "30 кг × 10 · 3 подхода")
        XCTAssertEqual(Fmt.planSummary(specs(1, 30, 10), bodyweight: false), "30 кг × 10 · 1 подход")
        XCTAssertEqual(Fmt.planSummary(specs(5, 62.5, 5), bodyweight: false), "62,5 кг × 5 · 5 подходов")
        XCTAssertEqual(Fmt.planSummary(specs(3, 0, 10), bodyweight: false), "0 кг × 10 · 3 подхода")
    }

    func testPlanSummaryForVaryingWeights() {
        XCTAssertEqual(Fmt.planSummary([spec(30, 10), spec(35, 8), spec(40, 6)], bodyweight: false), "30–40 кг · 3 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(40, 6), spec(30, 10), spec(35, 8)], bodyweight: false), "30–40 кг · 3 подхода", "The range is ordered even when the sets are not")
        XCTAssertEqual(Fmt.planSummary([spec(32.5, 10), spec(35, 10)], bodyweight: false), "32,5–35 кг · 2 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(0, 10), spec(20, 10), spec(20, 10), spec(20, 10), spec(20, 10)], bodyweight: false), "0–20 кг · 5 подходов")
    }

    func testPlanSummaryForVaryingReps() {
        XCTAssertEqual(Fmt.planSummary([spec(30, 10), spec(30, 8), spec(30, 12)], bodyweight: false), "30 кг × 8–12 · 3 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(100, 5), spec(100, 3)], bodyweight: false), "100 кг × 3–5 · 2 подхода")
    }

    func testPlanSummaryForBodyweightExercises() {
        XCTAssertEqual(Fmt.planSummary(specs(3, 0, 12), bodyweight: true), "Свой вес × 12 · 3 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(0, 12), spec(0, 10), spec(0, 8)], bodyweight: true), "Свой вес × 8–12 · 3 подхода")
        XCTAssertEqual(Fmt.planSummary(specs(2, 10, 8), bodyweight: true), "+10 кг × 8 · 2 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(10, 8), spec(10, 6)], bodyweight: true), "+10 кг × 6–8 · 2 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(0, 10), spec(5, 8), spec(10, 6)], bodyweight: true), "до +10 кг · 3 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(5, 8), spec(7.5, 6)], bodyweight: true), "до +7,5 кг · 2 подхода")
    }

    func testPlanSummaryWithoutSets() {
        XCTAssertEqual(Fmt.planSummary([], bodyweight: false), "Нет подходов")
        XCTAssertEqual(Fmt.planSummary([], bodyweight: true), "Нет подходов")
    }

    // MARK: - Durations

    func testTimerDuration() {
        XCTAssertEqual(Fmt.duration(0), "0:00")
        XCTAssertEqual(Fmt.duration(5), "0:05")
        XCTAssertEqual(Fmt.duration(59), "0:59")
        XCTAssertEqual(Fmt.duration(59.99), "0:59", "The timer never shows a second that has not passed")
        XCTAssertEqual(Fmt.duration(60), "1:00")
        XCTAssertEqual(Fmt.duration(627), "10:27")
        XCTAssertEqual(Fmt.duration(3_599), "59:59")
        XCTAssertEqual(Fmt.duration(3_600), "1:00:00")
        XCTAssertEqual(Fmt.duration(3_912), "1:05:12")
        XCTAssertEqual(Fmt.duration(36_000), "10:00:00")
        XCTAssertEqual(Fmt.duration(100 * 3_600 + 61), "100:01:01")
    }

    func testTimerDurationOfOddValues() {
        XCTAssertEqual(Fmt.duration(-1), "0:00")
        XCTAssertEqual(Fmt.duration(-3_600), "0:00")
        XCTAssertEqual(Fmt.duration(.nan), "0:00")
        XCTAssertEqual(Fmt.duration(.infinity), "0:00")
        XCTAssertEqual(Fmt.duration(-.infinity), "0:00")
        XCTAssertEqual(Fmt.duration(-0.5), "0:00")
        XCTAssertTrue(Fmt.duration(.greatestFiniteMagnitude).hasSuffix(":40"), "A huge number must not trap on the Int conversion")
        XCTAssertFalse(Fmt.duration(1e30).isEmpty)
    }

    func testDurationInWords() {
        XCTAssertEqual(Fmt.durationWords(0), "меньше минуты")
        XCTAssertEqual(Fmt.durationWords(29), "меньше минуты")
        XCTAssertEqual(Fmt.durationWords(30), "1 мин")
        XCTAssertEqual(Fmt.durationWords(60), "1 мин")
        XCTAssertEqual(Fmt.durationWords(45 * 60), "45 мин")
        XCTAssertEqual(Fmt.durationWords(59 * 60 + 29), "59 мин")
        XCTAssertEqual(Fmt.durationWords(59 * 60 + 30), "1 ч", "Rounding up to a full hour must not print '60 мин'")
        XCTAssertEqual(Fmt.durationWords(3_600), "1 ч")
        XCTAssertEqual(Fmt.durationWords(3_900), "1 ч 5 мин")
        XCTAssertEqual(Fmt.durationWords(7_200), "2 ч")
        XCTAssertEqual(Fmt.durationWords(2 * 3_600 + 30 * 60), "2 ч 30 мин")
        XCTAssertEqual(Fmt.durationWords(2 * 3_600 - 20), "2 ч")
    }

    func testDurationInWordsOfOddValues() {
        XCTAssertEqual(Fmt.durationWords(-500), "меньше минуты")
        XCTAssertEqual(Fmt.durationWords(.nan), "меньше минуты")
        XCTAssertEqual(Fmt.durationWords(.infinity), "меньше минуты")
        XCTAssertEqual(Fmt.durationWords(-.infinity), "меньше минуты")
        XCTAssertTrue(Fmt.durationWords(.greatestFiniteMagnitude).hasSuffix(" мин"), "A huge number must not trap on the Int conversion")
    }

    // MARK: - Dates

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = TimeZone(identifier: zone) ?? TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date(timeIntervalSince1970: 0)
    }

    func testRelativeDay() {
        let moscow = calendar("Europe/Moscow")
        let now = date(moscow, 2026, 12, 19, 12, 0)

        XCTAssertEqual(Fmt.relativeDay(now, now: now, calendar: moscow), "Сегодня")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 19, 0, 5), now: now, calendar: moscow), "Сегодня")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 19, 23, 59), now: now, calendar: moscow), "Сегодня")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 18, 23, 59), now: now, calendar: moscow), "Вчера", "Calendar days count, not 24-hour periods")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 18, 0, 0), now: now, calendar: moscow), "Вчера")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 17), now: now, calendar: moscow), "2 дня назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 16), now: now, calendar: moscow), "3 дня назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 15), now: now, calendar: moscow), "4 дня назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 14), now: now, calendar: moscow), "5 дней назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 13), now: now, calendar: moscow), "6 дней назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 12), now: now, calendar: moscow), "12 дек", "A week and more: the date itself")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 5, 9), now: now, calendar: moscow), "9 мая")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2025, 12, 12), now: now, calendar: moscow), "12 дек 2025", "Another year is spelled out")
    }

    func testRelativeDayAcrossNewYear() {
        let moscow = calendar("Europe/Moscow")
        let now = date(moscow, 2027, 1, 2, 10, 0)
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2027, 1, 1, 0, 30), now: now, calendar: moscow), "Вчера")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 31, 22, 0), now: now, calendar: moscow), "2 дня назад")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 20), now: now, calendar: moscow), "20 дек 2026")
    }

    func testRelativeDayOfAFutureDateIsADate() {
        let moscow = calendar("Europe/Moscow")
        let now = date(moscow, 2026, 12, 19, 12, 0)
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2026, 12, 20, 9, 0), now: now, calendar: moscow), "20 дек")
    }

    func testRelativeDayDependsOnTheCalendarTimeZone() {
        let moscow = calendar("Europe/Moscow")
        let utc = calendar("UTC")
        // 01:00 in Moscow on the 19th is still the 18th in UTC.
        let workout = date(moscow, 2026, 12, 19, 1, 0)
        let now = date(moscow, 2026, 12, 19, 12, 0)

        XCTAssertEqual(Fmt.relativeDay(workout, now: now, calendar: moscow), "Сегодня")
        XCTAssertEqual(Fmt.relativeDay(workout, now: now, calendar: utc), "Вчера")
    }

    func testRelativeDayCountsCalendarDaysAcrossADaylightSavingChange() {
        // Berlin switched to summer time on 29 March 2026: that Sunday had only 23 hours.
        let berlin = calendar("Europe/Berlin")
        let now = date(berlin, 2026, 3, 30, 0, 30)

        XCTAssertEqual(Fmt.relativeDay(date(berlin, 2026, 3, 29, 23, 30), now: now, calendar: berlin), "Вчера")
        XCTAssertEqual(Fmt.relativeDay(date(berlin, 2026, 3, 28, 23, 59), now: now, calendar: berlin), "2 дня назад")
        XCTAssertEqual(Fmt.relativeDay(date(berlin, 2026, 3, 24, 1, 0), now: now, calendar: berlin), "6 дней назад")
        // A week ago: the date itself ("23 мар" or "23 марта", depending on the system's month names).
        let weekAgo = Fmt.relativeDay(date(berlin, 2026, 3, 23, 23, 0), now: now, calendar: berlin)
        XCTAssertTrue(weekAgo.hasPrefix("23 мар"), weekAgo)
        XCTAssertFalse(weekAgo.contains("2026"), weekAgo)
    }

    func testRelativeDayOfAFarFutureAndFarPastDate() {
        let moscow = calendar("Europe/Moscow")
        let now = date(moscow, 2026, 12, 19, 12, 0)
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2027, 1, 5), now: now, calendar: moscow), "5 янв 2027")
        XCTAssertEqual(Fmt.relativeDay(date(moscow, 2019, 2, 28), now: now, calendar: moscow), "28 февр 2019")
    }

    func testShortDate() {
        let moscow = calendar("Europe/Moscow")
        let now = date(moscow, 2026, 12, 19)
        XCTAssertEqual(Fmt.shortDate(date(moscow, 2026, 12, 5), now: now, calendar: moscow), "5 дек")
        XCTAssertEqual(Fmt.shortDate(date(moscow, 2026, 5, 31), now: now, calendar: moscow), "31 мая")
        XCTAssertEqual(Fmt.shortDate(date(moscow, 2024, 12, 5), now: now, calendar: moscow), "5 дек 2024")
        XCTAssertEqual(Fmt.shortDate(date(moscow, 2027, 5, 1), now: now, calendar: moscow), "1 мая 2027")

        for month in 1...12 {
            let text = Fmt.shortDate(date(moscow, 2026, month, 7), now: now, calendar: moscow)
            XCTAssertTrue(text.hasPrefix("7 "), text)
            XCTAssertFalse(text.contains("."), "No abbreviation dots: \(text)")
            XCTAssertFalse(text.contains("2026"), "The current year is not repeated: \(text)")
            XCTAssertEqual(text.split(separator: " ").count, 2, text)
        }
    }

    func testShortDateUsesTheCalendarTimeZoneForTheDay() {
        let moscow = calendar("Europe/Moscow")
        let utc = calendar("UTC")
        let lateEvening = date(utc, 2026, 12, 5, 23, 30)   // already the 6th in Moscow
        let now = date(utc, 2026, 12, 19)

        XCTAssertEqual(Fmt.shortDate(lateEvening, now: now, calendar: utc), "5 дек")
        XCTAssertEqual(Fmt.shortDate(lateEvening, now: now, calendar: moscow), "6 дек")
    }

    // MARK: - Volume

    func testVolume() {
        XCTAssertEqual(Fmt.volume(0), "0 кг")
        XCTAssertEqual(Fmt.volume(850), "850 кг")
        XCTAssertEqual(Fmt.volume(849.6), "850 кг")
        XCTAssertEqual(Fmt.volume(0.4), "0 кг")
        XCTAssertEqual(Fmt.volume(999), "999 кг")
        XCTAssertEqual(Fmt.volume(1_000), "1 т")
        XCTAssertEqual(Fmt.volume(1_049), "1 т")
        XCTAssertEqual(Fmt.volume(1_050), "1,1 т")
        XCTAssertEqual(Fmt.volume(12_400), "12,4 т")
        XCTAssertEqual(Fmt.volume(12_449), "12,4 т")
        XCTAssertEqual(Fmt.volume(12_000), "12 т")
        XCTAssertEqual(Fmt.volume(1_250_000), "1250 т")
    }

    func testVolumeSwitchesToTonsWithoutShowingAThousandKilograms() {
        XCTAssertEqual(Fmt.volume(999.4), "999 кг")
        XCTAssertEqual(Fmt.volume(999.5), "1 т")
        XCTAssertEqual(Fmt.volume(999.9), "1 т")
    }

    func testVolumeOfOddValues() {
        XCTAssertEqual(Fmt.volume(-5), "0 кг")
        XCTAssertEqual(Fmt.volume(.nan), "0 кг")
        XCTAssertEqual(Fmt.volume(.infinity), "0 кг")
        XCTAssertEqual(Fmt.volume(-.infinity), "0 кг")
        XCTAssertEqual(Fmt.volume(-0.0), "0 кг")
        // Huge numbers must not trap on the Int conversion.
        XCTAssertTrue(Fmt.volume(1e30).hasPrefix("1000000000000000"), Fmt.volume(1e30))
        XCTAssertTrue(Fmt.volume(1e30).hasSuffix(" т"))
        XCTAssertTrue(Fmt.volume(.greatestFiniteMagnitude).hasSuffix(" т"))
    }
}
