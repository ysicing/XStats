// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import WidgetData
@preconcurrency import Tyme4Swift

/// 选中日期才计算的黄历值模型，不在生成 42 格月历时重复查询宜忌表。
struct CalendarAlmanac: Identifiable {
  let id: String
  struct Hour: Identifiable {
    let id: Int
    let stem: String
    let branch: String
    let isLucky: Bool
    let timeRange: String
  }
  let ganzhiSummary: String
  let recommends: [String]
  let avoids: [String]
  let sound: String
  let opposingZodiac: String
  let ominousDirection: String
  let twelveStar: String
  let twelveStarIsLucky: Bool
  let hours: [Hour]
  let duty: String
  let luckyGods: [String]
  let unluckyGods: [String]
  let fetus: String
  let pengZu: [String]
  let star: String
  let starIsLucky: Bool

  func currentHour(at date: Date, on day: CalendarDay, calendar: Calendar) -> Hour? {
    guard id == day.id, calendar.isDate(date, inSameDayAs: day.date) else { return nil }
    let hour = calendar.component(.hour, from: date)
    // 当天的表格到 22:59 为止，23 点起的晚子时沿用次日日柱。
    return hours.first { $0.id == (hour + 1) / 2 }
  }
}

extension CalendarEngine {
  // 逐日类型依据国办发明电〔2025〕7号及 2024 年修订的《全国年节及纪念日放假办法》。
  // Tyme 只记录假期区间与补班，不区分法定日和调休放假；其他年份不套用此表。
  private static let statutoryHolidays2026: Set<String> = [
    "2026-01-01", "2026-02-16", "2026-02-17", "2026-02-18", "2026-02-19",
    "2026-04-05", "2026-05-01", "2026-05-02", "2026-06-19", "2026-09-25",
    "2026-10-01", "2026-10-02", "2026-10-03",
  ]
  private static let adjustedDaysOff2026: Set<String> = [
    "2026-01-02", "2026-02-20", "2026-02-23", "2026-04-06",
    "2026-05-04", "2026-05-05", "2026-10-05", "2026-10-06", "2026-10-07",
  ]

  static func widgetSummary(
    for day: CalendarDay, features: Set<CalendarFeature> = Set(CalendarFeature.allCases)
  ) -> WidgetSnapshot.CalendarSummary {
    let schedule: WidgetSnapshot.CalendarSummary.Schedule
    if !features.contains(.holidays) {
      schedule = .holidaysDisabled
    } else if !hasHolidayData(year: day.year) {
      schedule = .unknown
    } else if let holiday = day.holiday {
      if holiday.isWork {
        schedule = .makeupWork
      } else if day.year == 2026 {
        if statutoryHolidays2026.contains(day.id) {
          schedule = .holiday
        } else if adjustedDaysOff2026.contains(day.id) {
          schedule = .makeupDayOff
        } else {
          schedule = day.isWeekend ? .weekend : .unknown
        }
      } else {
        schedule = .dayOff
      }
    } else {
      schedule = day.isWeekend ? .weekend : .work
    }
    let almanac = almanac(for: day)
    let seasons =
      features.contains(.seasonalInfo)
      ? [day.dogDays, day.plumRain, day.nineDays].compactMap { $0 } : []
    var festivals = features.contains(.festivals) ? day.festivals : []
    if features.contains(.overseasFestivals) {
      festivals.append(contentsOf: day.internationalEvents)
    }
    return .init(
      dateKey: day.id, festivals: festivals,
      solarTerm: features.contains(.seasonalInfo) ? day.solarTerm : nil,
      schedule: schedule, holidayName: features.contains(.holidays) ? day.holiday?.name : nil,
      twelveStar: almanac?.twelveStar, isEcliptic: almanac?.twelveStarIsLucky ?? false,
      recommends: Array(almanac?.recommends.prefix(3) ?? []),
      avoids: Array(almanac?.avoids.prefix(3) ?? []),
      seasonalDescriptions: seasons.isEmpty ? nil : seasons)
  }

  static func widgetMonthSummary(
    year: Int, month: Int, firstWeekday: Int, features: Set<CalendarFeature>,
    timeZone: TimeZone = .autoupdatingCurrent
  ) -> WidgetSnapshot.MonthSummary {
    let days = self.month(year: year, month: month, firstWeekday: firstWeekday, timeZone: timeZone)
      .map { day in
        let holiday = features.contains(.holidays) ? day.holiday : nil
        return WidgetSnapshot.MonthDay(
          dateKey: day.id, number: day.day,
          subtitle: day.subtitle(features: features),
          holidayName: holiday?.name, isWork: holiday?.isWork,
          isWeekend: day.isWeekend)
      }
    return .init(
      monthKey: WidgetSnapshot.monthKey(year: year, month: month), firstWeekday: firstWeekday,
      featureKeys: features.map(\.rawValue).sorted(), days: days)
  }

  static func almanac(for day: CalendarDay) -> CalendarAlmanac? {
    guard let solar = try? SolarDay.fromYmd(day.year, day.month, day.day) else { return nil }
    let lunar = solar.getLunarDay()
    let cycle = solar.getSixtyCycleDay()
    let gods = cycle.gods
    let star = cycle.twentyEightStar
    let pengZu = cycle.sixtyCycle.pengZu
    // Tyme 返回早子时、丑至亥、晚子时共 13 项。末项 23 点已用次日日柱，
    // 黄历的十二格取前 12 项，避免重复子时；保留农历闰月信息，直接使用原对象。
    let hours = lunar.hours.prefix(12).enumerated().map { index, hour in
      CalendarAlmanac.Hour(
        id: index, stem: hour.sixtyCycle.heavenStem.getName(),
        branch: hour.sixtyCycle.earthBranch.getName(),
        isLucky: hour.twelveStar.ecliptic.luck.index == 0,
        timeRange: index == 0
          ? "00:00–00:59" : String(format: "%02d:00–%02d:59", index * 2 - 1, index * 2))
    }
    return CalendarAlmanac(
      id: day.id,
      ganzhiSummary:
        "\(cycle.year.getName())(\(cycle.year.earthBranch.getZodiac().getName()))年 \(cycle.month.getName())月 \(cycle.sixtyCycle.getName())日",
      recommends: cycle.recommends.map { $0.getName() }, avoids: cycle.avoids.map { $0.getName() },
      sound: cycle.sixtyCycle.sound.getName(),
      opposingZodiac: cycle.sixtyCycle.earthBranch.getOpposite().getZodiac().getName(),
      ominousDirection: cycle.sixtyCycle.earthBranch.getOminous().getName(),
      twelveStar: cycle.twelveStar.getName(),
      twelveStarIsLucky: cycle.twelveStar.ecliptic.luck.index == 0,
      hours: hours, duty: cycle.duty.getName(),
      luckyGods: gods.filter { $0.luck.index == 0 }.map { $0.getName() },
      unluckyGods: gods.filter { $0.luck.index != 0 }.map { $0.getName() },
      fetus: lunar.fetusDay.getName(),
      pengZu: [pengZu.pengZuHeavenStem.getName(), pengZu.pengZuEarthBranch.getName()],
      star: star.getName() + star.sevenStar.getName() + star.getAnimal().getName(),
      starIsLucky: star.luck.index == 0)
  }
}

struct CalendarAlmanacHighlight: Equatable {
  enum Kind: Equatable {
    case holiday, festival, internationalObservance, solarTerm, seasonalMilestone
  }

  struct SolarTerm: Equatable {
    // Tyme 的交节时刻以东八区给出；名义节气日期沿用月历所用的中国历法日期。
    static let referenceTimeZone = TimeZone(secondsFromGMT: 8 * 60 * 60) ?? .gmt
    let name: String
    let previous: String
    let next: String
    let transition: Date?
  }

  let kind: Kind
  let name: String
  let date: Date
  let solarTerm: SolarTerm?
}

extension CalendarEngine {
  // 日历面板每分钟会更新一次；仅缓存最近选中日的节令结果，避免重复查找假期。
  private static var highlightCache:
    (
      date: Date, timeZone: String, features: Set<CalendarFeature>, milestone: String?,
      value: CalendarAlmanacHighlight?
    )?

  static func almanacHighlight(
    onOrAfter selected: CalendarDay, features: Set<CalendarFeature>,
    timeZone: TimeZone = .autoupdatingCurrent, includesMilestones: Bool = true
  ) -> CalendarAlmanacHighlight? {
    let supported = features.intersection([
      .holidays, .festivals, .overseasFestivals, .seasonalInfo,
    ])
    guard !supported.isEmpty else { return nil }
    let milestone =
      includesMilestones && supported.contains(.seasonalInfo)
      ? selected.seasonalBoundary.flatMap { boundary in
        ["初伏", "中伏", "末伏", "三九", "入梅", "出梅"].contains(boundary) ? boundary : nil
      } : nil
    if let cached = highlightCache, cached.date == selected.date,
      cached.timeZone == timeZone.identifier, cached.features == supported,
      cached.milestone == milestone
    {
      return cached.value
    }
    let highlight = computeAlmanacHighlight(
      for: selected, features: supported, calendar: gregorian(timeZone: timeZone),
      milestone: milestone)
    highlightCache = (selected.date, timeZone.identifier, supported, milestone, highlight)
    return highlight
  }

  private static func computeAlmanacHighlight(
    for selected: CalendarDay, features: Set<CalendarFeature>, calendar: Calendar,
    milestone: String?
  ) -> CalendarAlmanacHighlight? {
    guard let day = try? SolarDay.fromYmd(selected.year, selected.month, selected.day) else {
      return nil
    }
    let term: SolarTerm?
    if features.contains(.seasonalInfo) {
      let current = day.termDay
      term = current.dayIndex == 0 ? current.solarTerm : current.solarTerm.next(1)
    } else {
      term = nil
    }
    let termDay = term?.getSolarDay()
    let termOffset = termDay?.subtract(day)
    let termDetails = term.map { value in
      let time = value.julianDay.getSolarTime()
      let china = gregorian(timeZone: CalendarAlmanacHighlight.SolarTerm.referenceTimeZone)
      let transition = china.date(
        from: DateComponents(
          year: time.year, month: time.month, day: time.day,
          hour: time.hour, minute: time.minute, second: time.second))
      return CalendarAlmanacHighlight.SolarTerm(
        name: value.getName(), previous: value.next(-1).getName(), next: value.next(1).getName(),
        transition: transition)
    }

    let showsFestivals = features.contains(.festivals)
    let showsInternationalEvents = features.contains(.overseasFestivals)
    let showsHolidays =
      features.contains(.holidays)
      && (hasHolidayData(year: selected.year) || hasHolidayData(year: selected.year + 1))
    // 传统时令只在阶段首日进主卡，并沿用同日主标注的优先级。
    if showsHolidays || showsFestivals || showsInternationalEvents || milestone != nil {
      let searchLimit = milestone == nil ? max(0, termOffset ?? 366) : 0
      for offset in 0...searchLimit {
        guard let current = try? day.next(offset), current.year <= 2101 else { break }
        let holiday =
          showsHolidays && hasHolidayData(year: current.year) ? current.legalHoliday : nil
        let festivals: [String]
        if !showsFestivals {
          festivals = []
        } else if offset == 0 {
          festivals = selected.festivals
        } else if let cached = cachedMonthDay(
          year: current.year, month: current.month, day: current.day, timeZone: calendar.timeZone)
        {
          // 月历已经按农历优先的顺序算好了节日。即使当天没有节日，也无需再查 Tyme。
          festivals = cached.festivals
        } else {
          festivals = [lunarFestivalName(for: current.getLunarDay()), current.festival?.getName()]
            .compactMap { $0 }
        }
        let label: (kind: CalendarAlmanacHighlight.Kind, name: String)
        if let holiday, !holiday.isWork {
          label = (.holiday, CalendarDay.holidayDisplayName(holiday.name, festivals: festivals))
        } else if offset == termOffset {
          // 放假优先。同日节气排在其余节日之前，交给下方统一生成节气卡。
          break
        } else if let festival = festivals.first {
          label = (.festival, festival == "龙头节" ? "龙抬头" : festival)
        } else if showsInternationalEvents,
          let overseasFestival = overseasFestivalName(for: current)
        {
          label = (.festival, overseasFestival)
        } else if showsInternationalEvents,
          let observance = internationalObservanceName(for: current)
        {
          label = (.internationalObservance, observance)
        } else if offset == 0, let milestone {
          label = (.seasonalMilestone, milestone)
        } else {
          continue
        }
        if let date = calendar.date(
          from: DateComponents(year: current.year, month: current.month, day: current.day, hour: 12)
        ) {
          // 放假占据主卡时，依然保留同一天的节气详情。
          return .init(
            kind: label.kind, name: label.name, date: date,
            solarTerm: offset == termOffset ? termDetails : nil)
        }
      }
    }
    guard let termDay, let termDetails,
      let date = calendar.date(
        from: DateComponents(year: termDay.year, month: termDay.month, day: termDay.day, hour: 12))
    else { return nil }
    return .init(kind: .solarTerm, name: termDetails.name, date: date, solarTerm: termDetails)
  }
}
