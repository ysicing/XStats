// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor
struct CalendarTests {
  let zone = TimeZone(identifier: "Asia/Shanghai")!

  @Test func monthGridIncludesLeapDayAndAdjacentMonths() throws {
    let days = CalendarEngine.month(year: 2024, month: 2, firstWeekday: 2, timeZone: zone)
    #expect(days.count == 42)
    #expect(days.first?.id == "2024-01-29")
    #expect(days.last?.id == "2024-03-10")
    #expect(days.filter { $0.month == 2 }.count == 29)
    let sunday = CalendarEngine.month(year: 2024, month: 2, firstWeekday: 1, timeZone: zone)
    #expect(sunday.first?.id == "2024-01-28")
  }

  @Test func lunarLeapMonthAndFestivalPriority() throws {
    let leap = try #require(CalendarEngine.day(year: 2023, month: 3, day: 22, timeZone: zone))
    #expect(leap.lunarLabel == "闰二月")
    let newYear = try #require(CalendarEngine.day(year: 2026, month: 2, day: 17, timeZone: zone))
    #expect(newYear.festivals.contains("春节"))
    #expect(newYear.subtitle(features: [.lunar, .festivals]) == "春节")
    #expect(newYear.subtitle(features: [.lunar]) == "正月")
    #expect(newYear.subtitle(features: []) == "")
  }

  @Test func restAndMakeupWorkAreDistinct() throws {
    let rest = try #require(CalendarEngine.day(year: 2026, month: 9, day: 25, timeZone: zone))
    let work = try #require(CalendarEngine.day(year: 2026, month: 9, day: 20, timeZone: zone))
    #expect(rest.holiday?.isWork == false)
    #expect(work.holiday?.isWork == true)
    #expect(CalendarEngine.hasHolidayData(year: 2026))
    #expect(CalendarEngine.hasHolidayData(year: 2099) == false)
  }

  @Test(arguments: [
    (2026, 2, 14, "情人节"),
    (2026, 4, 5, "复活节"),
    (2027, 3, 28, "复活节"),
    (2038, 4, 25, "复活节"),
    (2026, 10, 31, "万圣节"),
    (2026, 11, 26, "感恩节"),
    (2027, 11, 25, "感恩节"),
    (2026, 12, 24, "平安夜"),
    (2026, 12, 25, "圣诞节"),
  ])
  func overseasFestivalsFollowGregorianDates(_ sample: (Int, Int, Int, String)) throws {
    let (year, month, day, name) = sample
    let date = try #require(CalendarEngine.day(year: year, month: month, day: day, timeZone: zone))
    let previous = try #require(
      CalendarEngine.gregorian(timeZone: zone).date(byAdding: .day, value: -1, to: date.date))
    #expect(date.overseasFestival == name)
    #expect(CalendarEngine.today(at: previous, timeZone: zone)?.overseasFestival != name)
  }

  @Test(arguments: [
    (1950, 4, 7, "世界卫生日"),
    (1970, 4, 22, "世界地球日"),
    (1996, 4, 23, "世界读书日"),
    (1973, 6, 5, "世界环境日"),
    (2002, 9, 21, "国际和平日"),
  ])
  func internationalObservancesHaveFixedDatesAndStartYears(_ sample: (Int, Int, Int, String))
    throws
  {
    let (firstYear, month, day, name) = sample
    let before = try #require(
      CalendarEngine.day(year: firstYear - 1, month: month, day: day, timeZone: zone))
    let first = try #require(
      CalendarEngine.day(year: firstYear, month: month, day: day, timeZone: zone))
    let recurring = try #require(
      CalendarEngine.day(year: 2026, month: month, day: day, timeZone: zone))
    #expect(before.internationalObservance == nil)
    #expect(first.internationalObservance == name)
    #expect(recurring.internationalObservance == name)
  }

  @Test func internationalObservanceUsesOverseasToggleAndKeepsPriority() throws {
    let features: Set<CalendarFeature> = [.overseasFestivals]
    let environmentDay = try #require(
      CalendarEngine.day(year: 2026, month: 6, day: 5, timeZone: zone))
    #expect(environmentDay.subtitle(features: features) == "世界环境日")
    #expect(environmentDay.subtitle(features: [.seasonalInfo, .overseasFestivals]) == "芒种")
    #expect(environmentDay.subtitle(features: [.festivals]).isEmpty)
    let highlight = CalendarEngine.almanacHighlight(
      onOrAfter: environmentDay, features: features, timeZone: zone)
    #expect(highlight?.kind == .internationalObservance && highlight?.name == "世界环境日")
    let term = CalendarEngine.almanacHighlight(
      onOrAfter: environmentDay, features: [.seasonalInfo, .overseasFestivals], timeZone: zone)
    #expect(term?.kind == .solarTerm && term?.name == "芒种")
    let summary = CalendarEngine.widgetSummary(
      for: environmentDay, features: [.holidays, .overseasFestivals])
    #expect(summary.festivals == ["世界环境日"] && summary.schedule == .work)
    #expect(
      CalendarEngine.widgetSummary(for: environmentDay, features: [.holidays]).festivals.isEmpty)

    let midAutumn = try #require(CalendarEngine.day(year: 2002, month: 9, day: 21, timeZone: zone))
    let festivals: Set<CalendarFeature> = [.festivals, .overseasFestivals]
    #expect(midAutumn.subtitle(features: festivals) == "中秋节")
    #expect(
      CalendarEngine.widgetSummary(for: midAutumn, features: festivals).festivals
        == ["中秋节", "国际和平日"])

    let easter = try #require(CalendarEngine.day(year: 2000, month: 4, day: 23, timeZone: zone))
    #expect(easter.internationalEvents == ["复活节", "世界读书日"])
    #expect(easter.subtitle(features: features) == "复活节")
    #expect(
      CalendarEngine.widgetSummary(for: easter, features: features).festivals
        == easter.internationalEvents)
  }

  @Test func overseasFestivalsRespectDisplayOptionsAndKeepWorkdayStatus() throws {
    let christmas = try #require(CalendarEngine.day(year: 2026, month: 12, day: 25, timeZone: zone))
    #expect(christmas.subtitle(features: [.overseasFestivals]) == "圣诞节")
    #expect(christmas.subtitle(features: [.festivals, .holidays]).isEmpty)
    let highlight = CalendarEngine.almanacHighlight(
      onOrAfter: christmas, features: [.overseasFestivals], timeZone: zone)
    #expect(highlight?.kind == .festival && highlight?.name == "圣诞节")
    let summary = CalendarEngine.widgetSummary(
      for: christmas, features: [.overseasFestivals, .holidays])
    #expect(summary.festivals == ["圣诞节"])
    #expect(summary.schedule == .work && summary.holidayName == nil)
    #expect(
      CalendarEngine.widgetSummary(for: christmas, features: [.festivals, .holidays]).festivals
        .isEmpty
    )
    let month = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 12, firstWeekday: 2, features: [.overseasFestivals], timeZone: zone)
    #expect(month.days.first { $0.dateKey == christmas.id }?.subtitle == "圣诞节")
  }

  @Test func sameDayLabelsPreferDayOffThenSolarTermThenDomesticAndOverseasFestivals() throws {
    let qingming = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let festivals: Set<CalendarFeature> = [.festivals, .overseasFestivals]
    #expect(qingming.festivals == ["清明节"])
    #expect(qingming.overseasFestival == "复活节")
    #expect(qingming.subtitle(features: festivals) == "清明节")
    #expect(qingming.subtitle(features: [.overseasFestivals]) == "复活节")
    #expect(qingming.subtitle(features: [.holidays, .overseasFestivals]) == "清明节")
    #expect(qingming.subtitle(features: [.seasonalInfo, .overseasFestivals]) == "清明")
    #expect(
      CalendarEngine.widgetSummary(for: qingming, features: festivals).festivals == ["清明节", "复活节"])
    let cases: [(Set<CalendarFeature>, CalendarAlmanacHighlight.Kind, String)] = [
      (festivals.union([.holidays, .seasonalInfo]), .holiday, "清明节"),
      (festivals.union([.seasonalInfo]), .solarTerm, "清明"),
      (festivals, .festival, "清明节"),
      ([.overseasFestivals], .festival, "复活节"),
    ]
    for (features, kind, name) in cases {
      let highlight = CalendarEngine.almanacHighlight(
        onOrAfter: qingming, features: features, timeZone: zone)
      #expect(highlight?.kind == kind && highlight?.name == name)
      #expect(qingming.subtitle(features: features) == name)
      let month = CalendarEngine.widgetMonthSummary(
        year: 2026, month: 4, firstWeekday: 2, features: features, timeZone: zone)
      #expect(month.days.first { $0.dateKey == qingming.id }?.subtitle == name)
    }
  }

  @Test func monthLabelsPreferDayOffThenSolarTerm() throws {
    let qingming = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let solstice = try #require(CalendarEngine.day(year: 2026, month: 12, day: 22, timeZone: zone))
    let equinox = try #require(CalendarEngine.day(year: 2026, month: 3, day: 20, timeZone: zone))
    let minorHeat = try #require(CalendarEngine.day(year: 2024, month: 7, day: 6, timeZone: zone))
    let eve = try #require(CalendarEngine.day(year: 2026, month: 2, day: 16, timeZone: zone))
    let features: Set<CalendarFeature> = [.holidays, .festivals, .seasonalInfo, .lunar]
    #expect(qingming.holiday?.isWork == false && qingming.solarTerm == "清明")
    #expect(qingming.subtitle(features: features) == "清明节")
    #expect(qingming.subtitle(features: [.seasonalInfo]) == "清明")
    #expect(solstice.seasonalBoundary == "一九")
    #expect(solstice.subtitle(features: features) == "冬至")
    #expect(minorHeat.seasonalBoundary == "出梅")
    #expect(minorHeat.subtitle(features: features) == "小暑")
    #expect(equinox.festivals.contains("龙头节"))
    #expect(equinox.subtitle(features: features) == "春分")
    #expect(eve.subtitle(features: features) == "除夕")

    let widget = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 12, firstWeekday: 2, features: features, timeZone: zone)
    #expect(widget.days.first { $0.dateKey == solstice.id }?.subtitle == "冬至")
  }

  @Test func widgetSummaryKeepsTomorrowScheduleAndAlmanacSeparate() throws {
    let work = try #require(CalendarEngine.day(year: 2026, month: 9, day: 20, timeZone: zone))
    let holiday = try #require(CalendarEngine.day(year: 2026, month: 9, day: 25, timeZone: zone))
    let holidayExtension = try #require(
      CalendarEngine.day(year: 2026, month: 10, day: 2, timeZone: zone))
    let weekend = try #require(CalendarEngine.day(year: 2026, month: 9, day: 26, timeZone: zone))
    let adjustedDayOff = try #require(
      CalendarEngine.day(year: 2026, month: 10, day: 5, timeZone: zone))
    let ordinary = try #require(CalendarEngine.day(year: 2026, month: 9, day: 24, timeZone: zone))
    let unknown = try #require(CalendarEngine.day(year: 2099, month: 1, day: 4, timeZone: zone))

    #expect(CalendarEngine.widgetSummary(for: work).schedule == .makeupWork)
    #expect(CalendarEngine.widgetSummary(for: holiday).schedule.rawValue == "holiday")
    #expect(CalendarEngine.widgetSummary(for: holidayExtension).schedule.rawValue == "holiday")
    #expect(CalendarEngine.widgetSummary(for: weekend).schedule.rawValue == "weekend")
    #expect(CalendarEngine.widgetSummary(for: weekend).holidayName == "中秋节")
    #expect(CalendarEngine.widgetSummary(for: adjustedDayOff).schedule.rawValue == "makeupDayOff")
    #expect(CalendarEngine.widgetSummary(for: ordinary).schedule == .work)
    #expect(CalendarEngine.widgetSummary(for: unknown).schedule == .unknown)
    #expect(CalendarEngine.widgetSummary(for: holiday).festivals.contains("中秋节"))
    #expect(CalendarEngine.widgetSummary(for: holiday).recommends.isEmpty == false)
  }

  @Test(arguments: [
    (1, 1, false, "元旦", "dayOff"),
    (1, 4, true, "", "work"),
    (1, 9, false, "", "weekend"),
    (1, 31, true, "春节", "makeupWork"),
    (2, 5, false, "春节", "dayOff"),
    (2, 13, false, "春节", "dayOff"),
    (2, 14, true, "春节", "makeupWork"),
    (2, 15, true, "", "work"),
    (10, 1, false, "国庆节", "dayOff"),
    (10, 9, true, "国庆节", "makeupWork"),
  ])
  func holidayData2027ReachesWorkdayAndWidgetSummaries(
    _ sample: (Int, Int, Bool, String, String)
  ) throws {
    let (month, number, isWork, name, schedule) = sample
    let day = try #require(
      CalendarEngine.day(year: 2027, month: month, day: number, timeZone: zone))
    #expect(CalendarEngine.hasHolidayData(year: 2027))
    #expect(CalendarEngine.isMainlandWorkday(at: day.date, timeZone: zone) == isWork)
    #expect((day.holiday?.name ?? "") == name)
    let summary = CalendarEngine.widgetSummary(for: day, features: [.holidays])
    #expect(summary.schedule.rawValue == schedule)
    #expect(summary.holidayName == day.holiday?.name)
    let disabled = CalendarEngine.widgetSummary(for: day, features: [])
    #expect(disabled.schedule == .holidaysDisabled)
    #expect(disabled.holidayName == nil)
  }

  @Test func widgetMonth2027PreservesHolidayAndMakeupWorkBoundaries() throws {
    let month = CalendarEngine.widgetMonthSummary(
      year: 2027, month: 2, firstWeekday: 2, features: [.holidays, .overseasFestivals],
      timeZone: zone)
    #expect(month.days.count == 42)
    let first = try #require(month.days.first { $0.dateKey == "2027-02-05" })
    let last = try #require(month.days.first { $0.dateKey == "2027-02-13" })
    let makeup = try #require(month.days.first { $0.dateKey == "2027-02-14" })
    #expect(first.holidayName == "春节" && first.isWork == false)
    #expect(last.holidayName == "春节" && last.isWork == false)
    #expect(makeup.holidayName == "春节" && makeup.isWork == true)
    #expect(makeup.subtitle == "情人节")
    let plain = CalendarEngine.widgetMonthSummary(
      year: 2027, month: 2, firstWeekday: 2, features: [], timeZone: zone)
    #expect(plain.days.allSatisfy { $0.holidayName == nil && $0.isWork == nil })
  }

  @Test func widgetMonthContainsSixWeeksAndOfficialHolidayNames() throws {
    let month = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 9, firstWeekday: 2,
      features: CalendarFeature.defaults(for: Locale(identifier: "zh_CN")), timeZone: zone)
    #expect(month.days.count == 42)
    #expect(month.days.first?.dateKey == "2026-08-31")
    #expect(month.days.last?.dateKey == "2026-10-11")
    let midAutumn = try #require(month.days.first { $0.dateKey == "2026-09-26" })
    #expect(midAutumn.subtitle == "中秋节")
    #expect(midAutumn.holidayName == "中秋节")
    #expect(midAutumn.isWork == false)

    let sundayFirst = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 9, firstWeekday: 1,
      features: CalendarFeature.defaults(for: Locale(identifier: "zh_CN")), timeZone: zone)
    #expect(sundayFirst.days.first?.dateKey == "2026-08-30")

    let plain = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 9, firstWeekday: 2,
      features: [], timeZone: zone)
    let plainHoliday = try #require(plain.days.first { $0.dateKey == "2026-09-26" })
    #expect(plainHoliday.subtitle.isEmpty)
    #expect(plainHoliday.holidayName == nil)
    #expect(plainHoliday.isWork == nil)
  }

  @Test func official2026ScheduleSeparatesStatutoryWeekendAndAdjustedRest() throws {
    let cases: [(Int, Int, String)] = [
      (1, 2, "makeupDayOff"),
      (2, 18, "holiday"),
      (2, 20, "makeupDayOff"),
      (4, 5, "holiday"),
      (4, 6, "makeupDayOff"),
      (5, 2, "holiday"),
      (10, 3, "holiday"),
      (10, 4, "weekend"),
    ]
    for (month, day, expected) in cases {
      let date = try #require(
        CalendarEngine.day(year: 2026, month: month, day: day, timeZone: zone))
      #expect(CalendarEngine.widgetSummary(for: date).schedule.rawValue == expected)
    }
  }

  @Test func termsAndSeasonalBoundaries() throws {
    #expect(CalendarEngine.day(year: 2026, month: 9, day: 23, timeZone: zone)?.solarTerm == "秋分")
    #expect(CalendarEngine.day(year: 2026, month: 9, day: 24, timeZone: zone)?.solarTerm == nil)
    #expect(CalendarEngine.day(year: 2024, month: 6, day: 10, timeZone: zone)?.plumRain == nil)
    #expect(CalendarEngine.day(year: 2024, month: 6, day: 11, timeZone: zone)?.plumRain == "入梅第1天")
    #expect(CalendarEngine.day(year: 2024, month: 7, day: 6, timeZone: zone)?.plumRain == "出梅")
    #expect(CalendarEngine.day(year: 2024, month: 7, day: 7, timeZone: zone)?.plumRain == nil)
    #expect(CalendarEngine.day(year: 2012, month: 8, day: 8, timeZone: zone)?.dogDays == "末伏第2天")
    #expect(CalendarEngine.day(year: 2020, month: 12, day: 22, timeZone: zone)?.nineDays == "一九第2天")
    let nine = try #require(CalendarEngine.day(year: 2020, month: 12, day: 22, timeZone: zone))
    #expect(CalendarEngine.widgetSummary(for: nine).seasonalDescriptions == ["一九第2天"])
  }

  @Test func seasonalMonthLabelsOnlyShowPhaseBoundaries() throws {
    let examples: [(Int, Int, Int, String)] = [
      (2011, 7, 14, "初伏"), (2011, 7, 24, "中伏"), (2011, 8, 13, "末伏"),
      (2024, 6, 11, "入梅"), (2026, 7, 8, "出梅"),
      (2020, 12, 30, "二九"), (2021, 1, 8, "三九"),
    ]
    for (year, month, day, label) in examples {
      let date = try #require(
        CalendarEngine.day(year: year, month: month, day: day, timeZone: zone))
      #expect(date.subtitle(features: [.seasonalInfo]) == label)
      #expect(date.subtitle(features: [.seasonalInfo, .festivals, .lunar]) == label)
    }
    for (year, month, day) in [(2012, 8, 8), (2024, 6, 12), (2020, 12, 22)] {
      let date = try #require(
        CalendarEngine.day(year: year, month: month, day: day, timeZone: zone))
      #expect(date.subtitle(features: [.seasonalInfo]).isEmpty)
    }
    let june = CalendarEngine.widgetMonthSummary(
      year: 2024, month: 6, firstWeekday: 2,
      features: [.seasonalInfo], timeZone: zone)
    #expect(june.days.first { $0.dateKey == "2024-06-11" }?.subtitle == "入梅")
    #expect(june.days.first { $0.dateKey == "2024-06-12" }?.subtitle == "")
  }

  @Test func optionalCalendarsHandleUnsupportedDates() throws {
    let date = try #require(CalendarEngine.day(year: 2026, month: 5, day: 13, timeZone: zone))
    let details = CalendarEngine.additionalCalendars(for: date, features: [.hijri, .tibetan])
    #expect(details.first { $0.feature == .hijri }?.value == "1447年都尔喀尔德月26日")
    #expect(details.first { $0.feature == .tibetan }?.value != nil)
    let early = try #require(CalendarEngine.day(year: 1900, month: 1, day: 1, timeZone: zone))
    #expect(
      CalendarEngine.additionalCalendars(for: early, features: [.tibetan]).first?.isUnavailable
        == true)
    let late = try #require(CalendarEngine.day(year: 2100, month: 1, day: 1, timeZone: zone))
    #expect(
      CalendarEngine.additionalCalendars(for: late, features: [.tibetan]).first?.isUnavailable
        == true)
    #expect(CalendarEngine.additionalCalendars(for: date, features: []).isEmpty)
  }

  @Test(arguments: [
    (1951, 1, 7, true), (1951, 1, 8, false), (2051, 2, 11, false), (2051, 2, 12, true),
  ])
  func tibetanCoverageBoundaries(_ sample: (Int, Int, Int, Bool)) throws {
    let day = try #require(
      CalendarEngine.day(year: sample.0, month: sample.1, day: sample.2, timeZone: zone))
    let detail = try #require(
      CalendarEngine.additionalCalendars(for: day, features: [.tibetan]).first)
    #expect(detail.isUnavailable == sample.3)
  }

  @Test func invalidDatesAndNavigationLimits() {
    #expect(CalendarEngine.day(year: 2026, month: 2, day: 30, timeZone: zone) == nil)
    #expect(CalendarEngine.month(year: 2026, month: 13, firstWeekday: 2, timeZone: zone).isEmpty)
    #expect(
      CalendarMonth(year: 2026, month: 12).shifted(by: 1) == CalendarMonth(year: 2027, month: 1))
    #expect(CalendarMonth(year: 1900, month: 1).shifted(by: -1) == nil)
    #expect(CalendarMonth(year: 2100, month: 12).shifted(by: 1) == nil)
  }

  @Test func localDayChangesAcrossMidnightAndTimeZones() throws {
    let instant = try #require(ISO8601DateFormatter().date(from: "2026-09-23T16:00:00Z"))
    #expect(CalendarEngine.today(at: instant, timeZone: zone)?.id == "2026-09-24")
    #expect(
      CalendarEngine.today(at: instant, timeZone: TimeZone(secondsFromGMT: 0)!)?.id == "2026-09-23")
    let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    let days = CalendarEngine.month(year: 2026, month: 3, firstWeekday: 2, timeZone: losAngeles)
    #expect(Set(days.map(\.id)).count == 42)
  }

  @Test func historicalSelectionKeepsCivilDateAfterTimeZoneChange() throws {
    let old = try #require(CalendarEngine.day(year: 2024, month: 3, day: 22, timeZone: zone))
    let newZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let month = CalendarMonth(year: 2024, month: 3)
    let selected = try #require(CalendarEngine.selection(old, in: month, timeZone: newZone))
    #expect(selected.id == old.id)
    #expect(selected.lunarSummary == old.lunarSummary)
    #expect(selected.date != old.date)
    let parts = CalendarEngine.gregorian(timeZone: newZone).dateComponents(
      [.day, .hour], from: selected.date)
    #expect(parts.day == 22)
    #expect(parts.hour == 12)
    #expect(
      CalendarEngine.selection(old, in: CalendarMonth(year: 2024, month: 4), timeZone: newZone)?.id
        == "2024-04-01")
  }

  @Test func retiredWeekdayTogglePreservesOtherCalendarChoices() throws {
    let name = "CalendarRetiredWeekdayTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(["weekdays", "lunar"], forKey: "calendarFeatures")
    let settings = AppSettings(defaults: defaults)
    #expect(!CalendarFeature.allCases.map(\.rawValue).contains("weekdays"))
    #expect(settings.calendarFeatures == [.lunar])
    var backup = SettingsDocument()
    backup.calendarFeatures = ["weekdays", "hijri"]
    settings.apply(backup)
    #expect(settings.calendarFeatures == [.hijri])
    #expect(settings.exportDocument().calendarFeatures == ["hijri"])
  }

  @Test func retiredGanzhiSettingPreservesOtherCalendarChoices() throws {
    let name = "CalendarRetiredGanzhiTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(["ganzhi", "lunar", "holidays"], forKey: "calendarFeatures")
    let settings = AppSettings(defaults: defaults)
    #expect(!CalendarFeature.allCases.map(\.rawValue).contains("ganzhi"))
    #expect(settings.calendarFeatures == [.lunar, .holidays])
    var backup = SettingsDocument()
    backup.calendarFeatures = ["ganzhi", "hijri"]
    settings.apply(backup)
    #expect(settings.calendarFeatures == [.hijri])
    #expect(settings.exportDocument().calendarFeatures == ["hijri"])
  }

  @Test func preferencesPersistAndRoundTripWhileOldBackupsPreserveThem() throws {
    let name = "CalendarTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.calendarEnabled == false)
    #expect(settings.calendarFeatures == CalendarFeature.defaults(for: .current))
    settings.calendarEnabled = true
    settings.calendarFeatures = [.hijri, .lunar]
    settings.calendarFirstWeekday = 1
    let restored = AppSettings(defaults: defaults)
    #expect(restored.calendarEnabled)
    #expect(restored.calendarFeatures == [.hijri, .lunar])
    #expect(restored.calendarFirstWeekday == 1)
    let doc = try JSONDecoder().decode(
      SettingsDocument.self, from: JSONEncoder().encode(settings.exportDocument()))
    restored.calendarFeatures = []
    restored.apply(doc)
    #expect(restored.calendarFeatures == [.hijri, .lunar])
    restored.apply(SettingsDocument())
    #expect(restored.calendarEnabled)
    #expect(restored.calendarFeatures == [.hijri, .lunar])
    var invalid = SettingsDocument()
    invalid.calendarFeatures = ["hijri", "future-feature"]
    invalid.calendarFirstWeekday = 99
    restored.apply(invalid)
    #expect(restored.calendarFeatures == [.hijri])
    #expect(restored.calendarFirstWeekday == 1)
  }

  @Test(arguments: [
    [], ["solarTerms"], ["seasonal"], ["solarTerms", "seasonal"], ["dogDays"], ["plumRain"],
    ["seasonalInfo"],
  ])
  func mergedSeasonalSettingPreservesEitherLegacyChoice(legacy: [String]) throws {
    let name = "CalendarMergedSeasonalTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(legacy + ["lunar"], forKey: "calendarFeatures")
    let settings = AppSettings(defaults: defaults)
    let expected = Set(legacy.isEmpty ? ["lunar"] : ["lunar", "seasonalInfo"])
    #expect(Set(settings.calendarFeatures.map(\.rawValue)) == expected)
    #expect(!CalendarFeature.allCases.map(\.rawValue).contains("solarTerms"))
    #expect(!CalendarFeature.allCases.map(\.rawValue).contains("seasonal"))
    settings.calendarFeatures = []
    var backup = SettingsDocument()
    backup.calendarFeatures = legacy + ["lunar"]
    settings.apply(backup)
    #expect(Set(settings.exportDocument().calendarFeatures ?? []) == expected)
  }

  @Test(arguments: ["solarTerms", "seasonal"])
  func mergedSeasonalChoiceControlsTermsAndSeasonalSummaries(legacy: String) throws {
    let enabled = CalendarFeature.restored(from: [legacy])
    let term = try #require(CalendarEngine.day(year: 2026, month: 9, day: 23, timeZone: zone))
    let season = try #require(CalendarEngine.day(year: 2024, month: 6, day: 11, timeZone: zone))
    #expect(CalendarEngine.widgetSummary(for: term, features: enabled).solarTerm == term.solarTerm)
    let seasonalDescription = try #require(season.plumRain)
    #expect(
      CalendarEngine.widgetSummary(for: season, features: enabled).seasonalDescriptions == [
        seasonalDescription
      ])
    #expect(CalendarEngine.widgetSummary(for: term, features: []).solarTerm == nil)
    #expect(CalendarEngine.widgetSummary(for: season, features: []).seasonalDescriptions == nil)
    #expect(term.subtitle(features: enabled) == term.solarTerm)
    #expect(season.subtitle(features: enabled) == season.seasonalBoundary)
    let summary = CalendarEngine.widgetMonthSummary(
      year: 2026, month: 9, firstWeekday: 2, features: enabled, timeZone: zone)
    #expect(summary.featureKeys == ["seasonalInfo"])
  }

  @Test func oldSeasonalTogglesRestoreAsOneSetting() throws {
    let name = "CalendarSeasonalTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(["dogDays", "plumRain", "lunar"], forKey: "calendarFeatures")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.calendarFeatures == [.seasonalInfo, .lunar])

    var oldBackup = SettingsDocument()
    oldBackup.calendarFeatures = ["plumRain", "weekdays"]
    settings.apply(oldBackup)
    #expect(settings.calendarFeatures == [.seasonalInfo])
    #expect(settings.exportDocument().calendarFeatures == ["seasonalInfo"])
  }
}
