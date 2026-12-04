// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor
struct CalendarAlmanacTests {
  @Test func monthArtworkUsesOnlyTheSelectedDayAndItsEnabledArtwork() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let ordinary = try #require(CalendarEngine.day(year: 2026, month: 12, day: 4, timeZone: zone))
    let snow = try #require(CalendarEngine.day(year: 2026, month: 12, day: 7, timeZone: zone))
    let solstice = try #require(CalendarEngine.day(year: 2026, month: 12, day: 22, timeZone: zone))
    let equinox = try #require(CalendarEngine.day(year: 2026, month: 3, day: 20, timeZone: zone))
    let holiday = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let makeup = try #require(CalendarEngine.day(year: 2026, month: 5, day: 9, timeZone: zone))
    let features: Set<CalendarFeature> = [.holidays, .festivals, .seasonalInfo]
    var preferences = CalendarPreferences()
    preferences.almanacArtworkStyle = .sweet

    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: ordinary, features: features, preferences: preferences) == nil)
    #expect(
      CalendarEngine.almanacHighlight(onOrAfter: ordinary, features: features, timeZone: zone)?
        .name == "大雪")
    let snowArtwork = CalendarSeasonalContent.monthArtworkURL(
      for: snow, features: features, preferences: preferences)
    #expect(snowArtwork?.lastPathComponent == "term-daxue.webp")
    #expect(snowArtwork?.deletingLastPathComponent().lastPathComponent == "sweet")
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: snow, features: [.holidays], preferences: preferences) == nil)
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: solstice, features: features, preferences: preferences)?
        .lastPathComponent == "term-dongzhi.webp")
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: equinox, features: features, preferences: preferences)?
        .lastPathComponent == "term-chunfen.webp")
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: equinox, features: [.festivals], preferences: preferences)?
        .lastPathComponent == "dragon-head.webp")
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: holiday, features: [.holidays], preferences: preferences)?
        .lastPathComponent == "term-qingming.webp")
    #expect(makeup.holiday?.isWork == true)
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: makeup, features: [.holidays], preferences: preferences) == nil)

    preferences.almanacContent = .poetry
    #expect(
      CalendarSeasonalContent.monthArtworkURL(
        for: snow, features: features, preferences: preferences) == nil)
  }

  @Test(arguments: [
    (2, 10, "北方小年", "little-new-year"),
    (2, 11, "南方小年", "little-new-year"),
    (3, 20, "龙抬头", "dragon-head"),
    (4, 19, "上巳节", "shangsi"),
    (8, 27, "中元节", "zhongyuan"),
  ])
  func traditionalFestivalsResolveAllIllustrations(_ entry: (Int, Int, String, String)) throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(
      CalendarEngine.day(year: 2026, month: entry.0, day: entry.1, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: day, features: [.holidays, .festivals], timeZone: zone))
    #expect(highlight.kind == .festival && highlight.date == day.date && highlight.name == entry.2)
    for style in CalendarPreferences.AlmanacArtworkStyle.illustrationStyles {
      #expect(
        CalendarSeasonalContent.artworkURL(for: highlight, style: style)?.lastPathComponent
          == entry.3 + ".webp")
    }
  }

  @Test func midAutumnKeepsItsOwnLabelWithinTheCombinedHoliday() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2025, month: 10, day: 6, timeZone: zone))
    let features: Set<CalendarFeature> = [.holidays, .festivals]
    let highlight = try #require(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: features, timeZone: zone))
    #expect(day.holiday?.name == "国庆中秋" && day.holiday?.isWork == false)
    #expect(day.subtitle(features: features) == "中秋节")
    #expect(highlight.date == day.date && highlight.kind == .holiday && highlight.name == "中秋节")
    #expect(
      CalendarSeasonalContent.artworkURL(for: highlight, style: .watercolor)?.lastPathComponent
        == "mid-autumn.webp")
    #expect(CalendarSeasonalContent.poem(for: highlight) != nil)
  }

  @Test func lunarNewYearsEveKeepsHolidayStatusAndUsesItsOwnArtwork() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 2, day: 16, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: day, features: [.holidays, .festivals], timeZone: zone))
    #expect(highlight.kind == .holiday && highlight.name == "除夕")
    #expect(day.holiday?.name == "春节" && day.holiday?.isWork == false)
    #expect(
      CalendarSeasonalContent.artworkURL(for: highlight, style: .watercolor)?.lastPathComponent
        == "new-years-eve.webp")
    #expect(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.holidays], timeZone: zone)?.name
        == "春节")
  }

  @Test(arguments: [
    (2026, 2, 14, "valentines-day"),
    (2027, 3, 28, "easter"),
    (2026, 10, 31, "halloween"),
    (2026, 11, 26, "thanksgiving"),
    (2026, 12, 24, "christmas"),
    (2026, 12, 25, "christmas"),
    (2026, 4, 7, "world-health-day"),
    (2026, 4, 22, "earth-day"),
    (2026, 4, 23, "world-book-day"),
    (2026, 6, 5, "world-environment-day"),
    (2026, 9, 21, "international-day-of-peace"),
    (2026, 3, 12, "arbor-day"),
    (2026, 7, 1, "party-founding-day"),
    (2026, 8, 1, "army-day"),
  ])
  func festivalAndObservanceArtworkLoadsInEveryStyle(_ entry: (Int, Int, Int, String)) throws {
    let (year, month, date, slug) = entry
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(
      CalendarEngine.day(year: year, month: month, day: date, timeZone: zone))
    let features: Set<CalendarFeature> = [.festivals, .overseasFestivals]
    let highlight = try #require(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: features, timeZone: zone))
    #expect(highlight.date == day.date)

    var preferences = CalendarPreferences()
    for style in CalendarPreferences.AlmanacArtworkStyle.illustrationStyles {
      preferences.almanacArtworkStyle = style
      let artwork = try #require(CalendarSeasonalContent.artworkURL(for: highlight, style: style))
      #expect(artwork.lastPathComponent == slug + ".webp")
      #expect(artwork.deletingLastPathComponent().lastPathComponent == style.rawValue)
      #expect(CalendarSeasonalContent.artwork(at: artwork) != nil)
      #expect(
        CalendarSeasonalContent.monthArtworkURL(
          for: day, features: features, preferences: preferences)
          == artwork)
    }
  }

  @Test func nineColdDaysReuseWinterArtworkInTheMonthGrid() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let calendar = CalendarEngine.gregorian(timeZone: zone)
    let winterSolstice = try #require(
      CalendarEngine.day(year: 2026, month: 12, day: 22, timeZone: zone))
    for (index, name) in ["一九", "二九", "三九", "四九", "五九", "六九", "七九", "八九", "九九"].enumerated() {
      let date = try #require(
        calendar.date(byAdding: .day, value: 9 * index, to: winterSolstice.date))
      let day = try #require(CalendarEngine.today(at: date, timeZone: zone))
      #expect(day.seasonalBoundary == name)
      #expect(
        CalendarSeasonalContent.monthArtworkURL(
          for: day, features: [.seasonalInfo], preferences: CalendarPreferences())?
          .lastPathComponent
          == (index == 0 ? "term-dongzhi.webp" : "nine-cold.webp"))
    }
  }

  @Test(arguments: [
    (1, 8, "三九", "nine-cold"),
    (6, 11, "入梅", "plum-rain"),
    (7, 8, "出梅", "plum-rain"),
    (7, 15, "初伏", "dog-days"),
    (7, 25, "中伏", "dog-days"),
    (8, 14, "末伏", "dog-days"),
  ])
  func seasonalMilestonesUseArtworkOnTheirFirstDay(_ entry: (Int, Int, String, String)) throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(
      CalendarEngine.day(year: 2026, month: entry.0, day: entry.1, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.seasonalInfo], timeZone: zone))
    #expect(
      highlight.kind == .seasonalMilestone && highlight.date == day.date
        && highlight.name == entry.2)
    for style in CalendarPreferences.AlmanacArtworkStyle.illustrationStyles {
      #expect(
        CalendarSeasonalContent.artworkURL(for: highlight, style: style)?.lastPathComponent
          == entry.3 + ".webp")
    }
    #expect(
      CalendarEngine.almanacHighlight(
        onOrAfter: day, features: [.seasonalInfo], timeZone: zone, includesMilestones: false)?.kind
        == .solarTerm)
  }

  @Test func winterSolsticeAndOtherDaysOfNineKeepTheSolarTermCard() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let solstice = try #require(CalendarEngine.day(year: 2026, month: 12, day: 22, timeZone: zone))
    let threeNineDayTwo = try #require(
      CalendarEngine.day(year: 2026, month: 1, day: 9, timeZone: zone))
    #expect(solstice.seasonalBoundary == "一九")
    let highlight = CalendarEngine.almanacHighlight(
      onOrAfter: solstice, features: [.seasonalInfo], timeZone: zone)
    #expect(highlight?.name == "冬至" && highlight?.kind == .solarTerm)
    #expect(
      CalendarEngine.almanacHighlight(
        onOrAfter: threeNineDayTwo, features: [.seasonalInfo], timeZone: zone)?.kind == .solarTerm)
  }

  @Test func holidayWinsWhenItSharesAFutureDateWithASolarTerm() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let selected = try #require(CalendarEngine.day(year: 2024, month: 4, day: 2, timeZone: zone))
    let qingming = try #require(CalendarEngine.day(year: 2024, month: 4, day: 4, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: selected, features: [.holidays, .seasonalInfo], timeZone: zone))
    #expect(highlight.kind == .holiday)
    #expect(highlight.name == qingming.holiday?.name)
    #expect(highlight.date == qingming.date)
    #expect(highlight.solarTerm?.name == "清明")

    let solarOnly = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: qingming, features: [.seasonalInfo], timeZone: zone))
    #expect(solarOnly.kind == .solarTerm)
    #expect(solarOnly.date == qingming.date)
  }

  @Test func dateDuringAHolidayKeepsTheSameDaySolarTermInDetails() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: day, features: [.holidays, .seasonalInfo], timeZone: zone))
    #expect(highlight.kind == .holiday && highlight.date == day.date)
    #expect(highlight.name == day.holiday?.name && highlight.solarTerm?.name == day.solarTerm)
  }

  @Test func qingmingHolidayUsesSolarTermArtworkAcrossTheBreak() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let term = try #require(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.seasonalInfo], timeZone: zone))
    for dayOfMonth in 4...6 {
      let dayOff = try #require(
        CalendarEngine.day(year: 2026, month: 4, day: dayOfMonth, timeZone: zone))
      let holiday = try #require(
        CalendarEngine.almanacHighlight(onOrAfter: dayOff, features: [.holidays], timeZone: zone))
      #expect(holiday.kind == .holiday && holiday.date == dayOff.date)
      for style in CalendarPreferences.AlmanacArtworkStyle.illustrationStyles {
        let artwork = try #require(CalendarSeasonalContent.artworkURL(for: term, style: style))
        #expect(artwork.lastPathComponent == "term-qingming.webp")
        #expect(CalendarSeasonalContent.artworkURL(for: holiday, style: style) == artwork)
      }
    }
  }

  @Test func randomArtworkIsStableForTheQingmingHolidayAndSolarTerm() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let qingming = try #require(CalendarEngine.day(year: 2026, month: 4, day: 5, timeZone: zone))
    let term = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: qingming, features: [.seasonalInfo], timeZone: zone))
    let style = CalendarSeasonalContent.artworkStyle(.random, for: term)
    #expect(CalendarPreferences.AlmanacArtworkStyle.illustrationStyles.contains(style))
    let artwork = try #require(CalendarSeasonalContent.artworkURL(for: term, style: style))
    for day in 4...6 {
      let date = try #require(CalendarEngine.day(year: 2026, month: 4, day: day, timeZone: zone))
      let holiday = try #require(
        CalendarEngine.almanacHighlight(onOrAfter: date, features: [.holidays], timeZone: zone))
      #expect(CalendarSeasonalContent.artworkStyle(.random, for: holiday) == style)
      #expect(CalendarSeasonalContent.artworkURL(for: holiday, style: .random) == artwork)
    }
  }

  @Test func seasonalContentDefaultsAndRoundTripsWithOlderPreferences() throws {
    var preferences = try JSONDecoder().decode(
      CalendarPreferences.self, from: Data(#"{"almanacLayout":"seasonal"}"#.utf8))
    #expect(preferences.almanacContent == .artwork)
    #expect(preferences.almanacArtworkStyle == .watercolor)
    preferences.almanacContent = .poetry
    preferences.almanacArtworkStyle = .minimal
    #expect(
      try JSONDecoder().decode(CalendarPreferences.self, from: JSONEncoder().encode(preferences))
        == preferences)
    preferences.almanacContent = .artworkAndPoetry
    preferences.almanacArtworkStyle = .random
    #expect(preferences.almanacContent.showsArtwork && preferences.almanacContent.showsPoetry)
    #expect(
      try JSONDecoder().decode(CalendarPreferences.self, from: JSONEncoder().encode(preferences))
        == preferences)
  }

  @Test func anEarlierSolarTermStaysAheadOfALaterHoliday() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 12, day: 4, timeZone: zone))
    let highlight = try #require(
      CalendarEngine.almanacHighlight(
        onOrAfter: day, features: [.holidays, .festivals, .seasonalInfo], timeZone: zone))
    #expect(highlight.kind == .solarTerm && highlight.name == "大雪")
    #expect(highlight.solarTerm?.previous == "小雪")
    #expect(highlight.solarTerm?.next == "冬至")
    #expect(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [], timeZone: zone) == nil)
  }

  @Test func futureFestivalMatchesWithAndWithoutTheMonthGridAcrossNewYear() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 12, day: 28, timeZone: zone))
    _ = CalendarEngine.month(year: 2026, month: 11, firstWeekday: 1, timeZone: zone)
    let standalone = try #require(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.festivals], timeZone: zone))
    #expect(standalone.name == "元旦")
    #expect(
      standalone.date == CalendarEngine.day(year: 2027, month: 1, day: 1, timeZone: zone)?.date)

    // 用另一种展示模式替换单日缓存，再从已生成的月历复用跨年节日。
    _ = CalendarEngine.almanacHighlight(onOrAfter: day, features: [.seasonalInfo], timeZone: zone)
    _ = CalendarEngine.month(year: 2026, month: 12, firstWeekday: 1, timeZone: zone)
    #expect(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.festivals], timeZone: zone)
        == standalone)
  }

  @Test func holidayOnlyDoesNotInferDaysOffInUnpublishedYears() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2099, month: 1, day: 1, timeZone: zone))
    #expect(
      CalendarEngine.almanacHighlight(onOrAfter: day, features: [.holidays], timeZone: zone) == nil)
  }

  @Test func almanacLayoutDefaultsAndRoundTripsWithOlderPreferences() throws {
    #expect(CalendarPreferences().almanacLayout == .seasonal)
    #expect(CalendarPreferences().almanacContent == .artwork)
    let old = try JSONDecoder().decode(
      CalendarPreferences.self, from: Data(#"{"showAlmanacHours":false}"#.utf8))
    #expect(old.almanacLayout == .seasonal)
    #expect(old.almanacContent == .artwork)
    #expect(!old.showAlmanacHours)
    var preferences = old
    preferences.almanacLayout = .compact
    let roundTrip = try JSONDecoder().decode(
      CalendarPreferences.self, from: JSONEncoder().encode(preferences))
    #expect(roundTrip == preferences)
    let unknown = try JSONDecoder().decode(
      CalendarPreferences.self, from: Data(#"{"almanacLayout":"unsupported"}"#.utf8))
    #expect(unknown.almanacLayout == .seasonal)
  }

  @Test(arguments: [(2026, 9, 25), (2026, 9, 23), (2026, 12, 23), (2026, 10, 10)])
  func widgetsDoNotExposeDisabledRegionalFeatures(_ date: (Int, Int, Int)) throws {
    let day = try #require(CalendarEngine.day(year: date.0, month: date.1, day: date.2))
    let summary = CalendarEngine.widgetSummary(for: day, features: [])
    #expect(summary.festivals.isEmpty && summary.solarTerm == nil)
    #expect(summary.holidayName == nil && summary.schedule == .holidaysDisabled)
    #expect(summary.seasonalDescriptions == nil)
    #expect(summary.twelveStar != nil)
  }

  @Test func manuallyEnabledFeaturesWorkOutsideDefaultRegions() throws {
    let day = try #require(CalendarEngine.day(year: 2026, month: 9, day: 25))
    let summary = CalendarEngine.widgetSummary(for: day, features: [.festivals, .holidays])
    #expect(!summary.festivals.isEmpty && summary.holidayName != nil)
    #expect(summary.schedule.needsWork == false)
    #expect(summary.twelveStar != nil)
    let almanacOnly = CalendarEngine.widgetSummary(for: day, features: [])
    #expect(almanacOnly.twelveStar != nil && !almanacOnly.recommends.isEmpty)
    #expect(almanacOnly.schedule.needsWork == nil && almanacOnly.festivals.isEmpty)
  }

  @Test func referenceDateMatchesAlmanacFields() throws {
    let day = try #require(CalendarEngine.day(year: 2026, month: 9, day: 23))
    let detail = try #require(CalendarEngine.almanac(for: day))
    #expect(detail.sound == "壁上土")
    #expect(detail.opposingZodiac == "马")
    #expect(detail.ominousDirection == "南")
    #expect(detail.twelveStar == "司命")
    #expect(detail.twelveStarIsLucky)
    #expect(detail.duty == "平")
    #expect(detail.fetus == "占碓磨 房内南")
    #expect(detail.pengZu == ["庚不经络织机虚张", "子不问卜自惹祸殃"])
    #expect(detail.star == "箕水豹")
    #expect(detail.starIsLucky)
    #expect(detail.ganzhiSummary == "丙午(马)年 丁酉月 庚子日")
  }

  @Test func decemberFourthMatchesGanzhiAndLunarDate() throws {
    let timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 12, day: 4, timeZone: timeZone))
    let almanac = try #require(CalendarEngine.almanac(for: day))
    #expect(almanac.ganzhiSummary == "丙午(马)年 己亥月 壬子日")
    #expect(
      CalendarEngine.lunarDateTitle(
        at: day.date, locale: Locale(identifier: "zh_Hans_CN"), timeZone: timeZone)
        == "十月廿六")
  }

  @Test func recommendationsAndAvoidancesComeFromTyme() throws {
    let day = try #require(CalendarEngine.day(year: 2024, month: 6, day: 26))
    let detail = try #require(CalendarEngine.almanac(for: day))
    #expect(detail.recommends == ["嫁娶", "祭祀", "理发", "作灶", "修饰垣墙", "平治道涂", "整手足甲", "沐浴", "冠笄"])
    #expect(detail.avoids == ["破土", "出行", "栽种"])
    #expect(Set(detail.luckyGods).isDisjoint(with: Set(detail.unluckyGods)))
  }

  @Test func twelveHoursDoNotIncludeNextDaysLateZi() throws {
    let day = try #require(CalendarEngine.day(year: 2026, month: 9, day: 23))
    let detail = try #require(CalendarEngine.almanac(for: day))
    #expect(detail.hours.count == 12)
    #expect(
      detail.hours.map(\.branch) == ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"])
    #expect(
      detail.hours.map(\.stem) == ["丙", "丁", "戊", "己", "庚", "辛", "壬", "癸", "甲", "乙", "丙", "丁"])
    #expect(
      detail.hours.map(\.isLucky) == [
        true, true, false, true, false, false, true, false, true, true, false, false,
      ])
    #expect(Set(detail.hours.map(\.id)).count == 12)
  }

  @Test(
    arguments: [
      ("2026-12-03T15:59:00Z", nil),
      ("2026-12-03T16:00:00Z", "子"),
      ("2026-12-03T16:59:00Z", "子"),
      ("2026-12-03T17:00:00Z", "丑"),
      ("2026-12-04T06:24:00Z", "未"),
      ("2026-12-04T14:59:00Z", "亥"),
      ("2026-12-04T15:00:00Z", nil),
      ("2026-12-04T16:00:00Z", nil),
    ] as [(String, String?)])
  func currentHourMatchesTheSelectedDayAndExcludesLateZi(_ entry: (String, String?)) throws {
    let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let day = try #require(CalendarEngine.day(year: 2026, month: 12, day: 4, timeZone: zone))
    let almanac = try #require(CalendarEngine.almanac(for: day))
    let now = try #require(ISO8601DateFormatter().date(from: entry.0))
    let current = almanac.currentHour(
      at: now, on: day, calendar: CalendarEngine.gregorian(timeZone: zone))
    #expect(current?.branch == entry.1)
  }

  @Test(arguments: [(1900, 1, 1), (2023, 3, 22), (2100, 12, 31)])
  func supportedBoundariesAndLunarLeapMonth(_ date: (Int, Int, Int)) throws {
    let day = try #require(CalendarEngine.day(year: date.0, month: date.1, day: date.2))
    let detail = try #require(CalendarEngine.almanac(for: day))
    #expect(detail.hours.count == 12)
    #expect(detail.sound.isEmpty == false)
    #expect(detail.pengZu.count == 2)
  }
}
