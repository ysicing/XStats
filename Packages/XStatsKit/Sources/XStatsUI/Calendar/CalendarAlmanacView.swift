// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
import Localization
import SwiftUI

/// 日期详情按显示偏好分区；其他历法沿用各自的功能开关。
struct CalendarAlmanacView: View {
  let day: CalendarDay
  let almanac: CalendarAlmanac?
  let features: Set<CalendarFeature>
  var preferences = CalendarPreferences()
  var now = Date()
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var accessibilityContrast
  @State private var showsFullAdvice = false
  private let lucky = Color.dynamic(light: 0x288B3B, dark: 0x63CC76)

  var body: some View {
    let isSeasonal = preferences.almanacLayout == .seasonal
    let enabled = isSeasonal ? features : features.intersection([.seasonalInfo])
    let highlight = CalendarEngine.almanacHighlight(
      onOrAfter: day, features: enabled, includesMilestones: isSeasonal)
    let lunarDate =
      features.contains(.lunar)
      ? CalendarEngine.lunarDateTitle(at: day.date, locale: L10n.locale) : nil
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: isSeasonal ? .center : .leading, spacing: 5) {
        Text(dateTitle).font(.title2.weight(.semibold))
          .foregroundStyle(DS.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        if let lunarDate {
          let lunarTitle = Text(verbatim: "\(tr("农历")) \(lunarDate)")
          Group {
            if let ganzhiSummary {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                  Text(ganzhiSummary)
                  lunarTitle
                }
                VStack(alignment: isSeasonal ? .center : .leading, spacing: 3) {
                  Text(ganzhiSummary)
                  lunarTitle
                }
              }
            } else {
              lunarTitle
            }
          }
          .font(.subheadline).foregroundStyle(DS.Palette.textSecondary)
          .multilineTextAlignment(isSeasonal ? .center : .leading)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityElement(children: .combine)
        }
      }
      .frame(maxWidth: .infinity, alignment: isSeasonal ? .center : .leading)

      if isSeasonal, let highlight {
        seasonalCard(highlight)
      }

      if let almanac, preferences.showAlmanacAdvice {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          advice(tr("宜"), entries: almanac.recommends, color: lucky)
          advice(tr("忌"), entries: almanac.avoids, color: .red)
          if almanac.recommends.count > 3 || almanac.avoids.count > 3 {
            Button {
              showsFullAdvice.toggle()
            } label: {
              Label(
                tr(showsFullAdvice ? "收起宜忌" : "展开全部宜忌"),
                systemImage: showsFullAdvice ? "chevron.up" : "chevron.down"
              )
              .font(.caption)
            }
            .buttonStyle(.borderless)
          }
        }
      }

      if !isSeasonal, let highlight, let term = highlight.solarTerm {
        Divider()
        DisclosureGroup {
          termDetails(term)
        } label: {
          ViewThatFits(in: .horizontal) {
            HStack {
              Text(tr(highlight.date == day.date ? "节气" : "下个节气"))
              Spacer(minLength: 8)
              Text(tr(term.name) + " · " + highlightDate(highlight))
                .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading) {
              Text(tr(highlight.date == day.date ? "节气" : "下个节气"))
              Text(tr(term.name) + " · " + highlightDate(highlight))
                .foregroundStyle(.secondary)
            }
          }
          .font(.subheadline)
        }
      }

      if let almanac {
        if preferences.showAlmanacHours {
          Divider()
          DisclosureGroup(tr("时辰吉凶")) { hourTable(almanac).padding(.top, 8) }
        }
        if preferences.showAlmanacDetails {
          Divider()
          DisclosureGroup(tr("专业黄历")) {
            almanacDetails(almanac, showsGanzhi: lunarDate == nil).padding(.top, 8)
          }
        }
      }
      supplementaryDetails
    }
    .padding(.bottom, 6)
    .textSelection(.enabled)
  }

  private var ganzhiSummary: String? {
    guard let summary = almanac?.ganzhiSummary else { return nil }
    return L10n.language == .traditionalChinese
      ? summary.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? summary
      : summary
  }

  private var dateTitle: String {
    let formatter = DateFormatter()
    formatter.locale = L10n.locale
    formatter.calendar = CalendarEngine.gregorian()
    formatter.setLocalizedDateFormatFromTemplate("yMMMMdEEE")
    return formatter.string(from: day.date)
  }

  private func highlightDate(_ highlight: CalendarAlmanacHighlight) -> String {
    highlight.date.formatted(.dateTime.month().day().locale(L10n.locale))
  }

  private func seasonalCard(_ highlight: CalendarAlmanacHighlight) -> some View {
    let isTerm = highlight.kind == .solarTerm
    let transition = highlight.solarTerm?.transition
    let calendar = CalendarEngine.gregorian()
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: day.date),
        to: calendar.startOfDay(for: highlight.date)
      ).day ?? 0
    let style = CalendarSeasonalContent.artworkStyle(
      preferences.almanacArtworkStyle, for: highlight)
    let artwork: NSImage? =
      preferences.almanacContent.showsArtwork
      ? CalendarSeasonalContent.artworkURL(for: highlight, style: style)
        .flatMap { CalendarSeasonalContent.artwork(at: $0) }
      : nil
    let poem =
      preferences.almanacContent.showsPoetry ? CalendarSeasonalContent.poem(for: highlight) : nil
    let beginsNineDays =
      features.contains(.seasonalInfo) && ["冬至", "冬至节"].contains(highlight.name)
    let dateTitle =
      if isTerm, let transition {
        termTransitionTitle(transition, includesDate: true)
      } else {
        highlightDate(highlight)
      }
    let date =
      beginsNineDays
      ? [dateTitle, tr("一九")].joined(separator: " · ")
      : dateTitle
    let category: String =
      switch highlight.kind {
      case .solarTerm: tr("节气")
      case .holiday: tr("节假日")
      case .festival: tr("节日")
      case .seasonalMilestone:
        ["入梅", "出梅"].contains(highlight.name) ? tr("传统历法") : tr("节令")
      }
    let countdown =
      calendar.isDate(now, inSameDayAs: day.date)
      ? (days == 0 ? tr("今天") : tr("还有 \(days.formatted(.number.locale(L10n.locale))) 天"))
      : nil
    let heading = VStack(alignment: .leading, spacing: 7) {
      Text(category)
        .font(.caption.weight(.medium))
        .foregroundStyle(DS.Palette.textSecondary)
      Text(tr(highlight.name))
        .font(.system(size: 30, weight: .semibold))
        .foregroundStyle(DS.Palette.textPrimary)
        .accessibilityAddTraits(.isHeader)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: isTerm ? 6 : 14) {
          Text(date)
          if let countdown {
            if isTerm, transition != nil {
              Text("·").accessibilityHidden(true)
            }
            Text(countdown)
          }
        }
        .fixedSize(horizontal: true, vertical: false)
        VStack(alignment: .leading, spacing: 3) {
          Text(date).fixedSize(horizontal: false, vertical: true)
          if let countdown { Text(countdown).fixedSize(horizontal: false, vertical: true) }
        }
      }
      .font(.subheadline)
      .foregroundStyle(DS.Palette.textSecondary)
    }

    return VStack(alignment: .leading, spacing: 10) {
      if let poem, artwork == nil {
        let verse = seasonalVerse(poem)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 16) {
            heading.fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 4)
            Divider().frame(height: 54)
            verse
              .fixedSize(horizontal: true, vertical: false)
              .frame(minWidth: 184, alignment: .leading)
          }
          VStack(alignment: .leading, spacing: 10) {
            heading
            Divider()
            verse
          }
        }
        .padding(16)
        .frame(minHeight: 112)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          seasonalFill(isTerm: isTerm, artworkStyle: nil), in: .rect(cornerRadius: DS.Radius.lg))
      } else {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 10) {
            heading
            if let poem { seasonalVerse(poem) }
          }
          .layoutPriority(1)
          if artwork != nil {
            Spacer(minLength: 0)
              .frame(idealWidth: 150, maxWidth: 216)
          }
        }
        .padding(16)
        .frame(minHeight: 112)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
          let fill = seasonalFill(isTerm: isTerm, artworkStyle: artwork == nil ? nil : style)
          ZStack {
            fill
            if let artwork {
              GeometryReader { geometry in
                let width = min(236, geometry.size.width * 0.49)
                Image(nsImage: artwork)
                  .resizable()
                  .scaledToFill()
                  .frame(width: width, height: geometry.size.height)
                  .clipped()
                  .mask {
                    LinearGradient(
                      stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.62),
                      ],
                      startPoint: .leading, endPoint: .trailing)
                  }
                  .opacity(colorScheme == .dark || accessibilityContrast == .increased ? 0.58 : 1)
                  .frame(maxWidth: .infinity, alignment: .trailing)
              }
              .accessibilityHidden(true)
            }
          }
        }
        .clipShape(.rect(cornerRadius: DS.Radius.lg))
      }

      if let term = highlight.solarTerm {
        if isTerm {
          termTimeline(term)
        } else if let transition {
          let time = termTransitionTitle(transition, includesDate: false)
          Text(tr(term.name) + " · " + time)
            .font(.caption)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private func seasonalVerse(_ poem: CalendarSeasonalContent.Poem) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(poem.verse).font(.system(size: 17, design: .serif))
        .foregroundStyle(DS.Palette.textPrimary)
      Text(poem.source).font(.caption)
        .foregroundStyle(DS.Palette.textSecondary)
    }
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityElement(children: .combine)
  }

  private func seasonalFill(
    isTerm: Bool, artworkStyle: CalendarPreferences.AlmanacArtworkStyle?
  ) -> Color {
    switch artworkStyle {
    case .watercolor, .random: .dynamic(light: 0xFAF3EC, dark: 0x322B25)
    case .minimal: .dynamic(light: 0xF8F3E7, dark: 0x2D2D29)
    case .character: .dynamic(light: 0xEDF1F4, dark: 0x29313A)
    case .anime: .dynamic(light: 0xEAF0EE, dark: 0x283432)
    case .sweet: .dynamic(light: 0xF8EEEF, dark: 0x372C33)
    case nil: (isTerm ? Color.accentColor : DS.Palette.warning).opacity(0.09)
    }
  }

  private func termTransitionTitle(_ transition: Date, includesDate: Bool) -> String {
    var components = Locale.Components(locale: L10n.locale)
    components.hourCycle = .zeroToTwentyThree
    let style = Date.FormatStyle(
      locale: Locale(components: components), calendar: Calendar(identifier: .gregorian),
      timeZone: CalendarAlmanacHighlight.SolarTerm.referenceTimeZone
    )
    .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    let time = transition.formatted(includesDate ? style.month().day() : style)
    let zone = tr("北京时间")
    return L10n.language.isChinese ? "\(time)（\(zone)）" : "\(time) (\(zone))"
  }

  private func termDetails(_ term: CalendarAlmanacHighlight.SolarTerm) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      termTimeline(term)
      if let transition = term.transition {
        let style = Date.FormatStyle(
          date: .abbreviated, time: .shortened, locale: L10n.locale,
          calendar: Calendar(identifier: .gregorian),
          timeZone: CalendarAlmanacHighlight.SolarTerm.referenceTimeZone)
        Text(tr("北京时间") + " · " + transition.formatted(style))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.top, 8)
  }

  private func termTimeline(_ term: CalendarAlmanacHighlight.SolarTerm) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      ForEach([term.previous, term.name, term.next], id: \.self) { name in
        VStack(spacing: 5) {
          Text(tr(name))
            .font(.caption.weight(name == term.name ? .semibold : .regular))
            .foregroundStyle(name == term.name ? Color.accentColor : DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
          Circle()
            .fill(name == term.name ? Color.accentColor : DS.Palette.border)
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(name == term.name ? .isSelected : [])
      }
    }
    .padding(.vertical, 5)
  }

  private func advice(_ label: String, entries: [String], color: Color) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
        .frame(minWidth: 24, minHeight: 24)
        .padding(.horizontal, 4)
        .background(color.opacity(0.1), in: Capsule())
      let visible = showsFullAdvice ? entries[...] : entries.prefix(3)
      Text(entries.isEmpty ? tr("无") : visible.joined(separator: "  "))
        .font(.system(size: 13)).foregroundStyle(DS.Palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 3)
    }
  }

  private func almanacDetails(_ almanac: CalendarAlmanac, showsGanzhi: Bool) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if showsGanzhi, let ganzhiSummary {
        Text(ganzhiSummary).font(.caption).foregroundStyle(.secondary)
      }
      HStack(alignment: .top, spacing: 12) {
        tile(tr("纳音")) { Text(almanac.sound) }
        tile(tr("冲煞")) { Text(tr("冲\(almanac.opposingZodiac) 煞\(almanac.ominousDirection)")) }
        tile(tr("值神")) {
          HStack(spacing: 4) {
            Text(almanac.twelveStar)
            luckLabel(almanac.twelveStarIsLucky)
          }
        }
      }
      HStack(alignment: .top, spacing: 20) {
        tile(tr("建除十二神")) { Text(almanac.duty) }
        tile(tr("二十八星宿")) {
          HStack(spacing: 6) {
            Text(almanac.star)
            luckLabel(almanac.starIsLucky)
          }
        }
      }
      HStack(alignment: .top, spacing: 20) {
        tile(tr("吉神宜趋")) { Text(almanac.luckyGods.joined(separator: "  ")) }
        tile(tr("凶神宜忌")) { Text(almanac.unluckyGods.joined(separator: "  ")) }
      }
      tile(tr("今日胎神")) { Text(almanac.fetus) }
      tile(tr("彭祖百忌")) { Text(almanac.pengZu.joined(separator: "\n")) }
    }
  }

  private func hourTable(_ almanac: CalendarAlmanac) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Grid(horizontalSpacing: 6, verticalSpacing: 14) {
        ForEach(0..<2) { row in
          GridRow {
            ForEach(almanac.hours.dropFirst(row * 6).prefix(6)) { hour in
              VStack(spacing: 5) {
                Text(hour.stem + hour.branch).font(.system(size: 13, weight: .medium))
                Text(hour.timeRange).font(.system(size: 10)).monospacedDigit()
                  .foregroundStyle(.secondary)
                  .environment(\.layoutDirection, .leftToRight)
                luckLabel(hour.isLucky, compact: true).font(.system(size: 11))
              }
              .frame(maxWidth: .infinity)
              .accessibilityElement(children: .ignore)
              .accessibilityLabel(
                "\(hour.stem)\(hour.branch) \(hour.timeRange) \(tr(hour.isLucky ? "吉" : "凶"))")
            }
          }
        }
      }
      .help(tr("子时显示当日早子时；23 点起的晚子时按次日干支计算"))
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func tile<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
      content().font(.system(size: 13)).foregroundStyle(DS.Palette.textPrimary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func luckLabel(_ isLucky: Bool, compact: Bool = false) -> some View {
    if compact && !L10n.language.isChinese {
      Image(systemName: isLucky ? "checkmark" : "xmark")
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(isLucky ? lucky : .red)
        .accessibilityLabel(tr(isLucky ? "吉" : "凶"))
        .help(tr(isLucky ? "吉" : "凶"))
    } else {
      Text(tr(isLucky ? "吉" : "凶")).foregroundStyle(isLucky ? lucky : .red)
    }
  }

  @ViewBuilder private var supplementaryDetails: some View {
    let rows = additionalDetails
    if !rows.isEmpty {
      Divider()
      DisclosureGroup(tr("历法详情")) {
        VStack(alignment: .leading, spacing: 7) {
          ForEach(rows) { row in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              Text(row.feature.title).foregroundStyle(.secondary)
              Text(row.value).frame(maxWidth: .infinity, alignment: .trailing)
            }
          }
          if features.contains(.seasonalInfo), day.plumRain != nil {
            Text(tr("按传统历法推算，并非天气预报")).font(.caption2).foregroundStyle(.secondary)
          }
        }
        .font(.caption)
        .padding(.top, 8)
      }
    }
  }

  private var additionalDetails: [CalendarDetail] {
    var rows: [CalendarDetail] = []
    if features.contains(.holidays), let holiday = day.holiday {
      rows.append(
        .init(
          feature: .holidays, value: tr(holiday.name) + " · " + tr(holiday.isWork ? "调休上班" : "放假")))
    }
    if features.contains(.festivals), !day.festivals.isEmpty {
      rows.append(
        .init(feature: .festivals, value: day.festivals.map { tr($0) }.joined(separator: " · ")))
    }
    if features.contains(.seasonalInfo) {
      let values = [day.solarTerm, day.dogDays, day.plumRain, day.nineDays].compactMap { $0 }
      if !values.isEmpty {
        rows.append(.init(feature: .seasonalInfo, value: values.map(tr).joined(separator: " · ")))
      }
    }
    return rows + CalendarEngine.additionalCalendars(for: day, features: features)
  }
}
