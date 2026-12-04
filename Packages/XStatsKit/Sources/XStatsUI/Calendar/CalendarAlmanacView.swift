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
  @State private var showsProfessionalDetails = false
  private let lucky = Color.dynamic(light: 0x207039, dark: 0x8AD9A0)
  private let unlucky = Color.dynamic(light: 0xA43536, dark: 0xF0A29C)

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
          let lunarTitle = "\(tr("农历")) \(lunarDate)"
          Group {
            if let ganzhiSummary {
              // SwiftUI 的文本选择只能在同一个 Text 内连续拖选。
              ViewThatFits(in: .horizontal) {
                Text(verbatim: "\(ganzhiSummary) \(lunarTitle)")
                  .fixedSize(horizontal: true, vertical: false)
                Text(verbatim: "\(ganzhiSummary)\n\(lunarTitle)")
                  .lineSpacing(3)
              }
            } else {
              Text(verbatim: lunarTitle)
            }
          }
          .font(.subheadline).foregroundStyle(DS.Palette.textSecondary)
          .multilineTextAlignment(isSeasonal ? .center : .leading)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: isSeasonal ? .center : .leading)

      if isSeasonal, let highlight {
        seasonalCard(highlight)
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

      if let almanac,
        preferences.showAlmanacAdvice || preferences.showAlmanacHours
          || preferences.showAlmanacDetails
      {
        almanacSections(almanac, showsGanzhi: lunarDate == nil)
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
      case .internationalObservance: tr("国际纪念日")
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

      if !isTerm, let term = highlight.solarTerm, let transition {
        let time = termTransitionTitle(transition, includesDate: false)
        Text(tr(term.name) + " · " + time)
          .font(.caption)
          .foregroundStyle(DS.Palette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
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

  private func almanacSections(_ almanac: CalendarAlmanac, showsGanzhi: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if preferences.showAlmanacAdvice {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          advice(tr("宜"), entries: almanac.recommends, color: lucky)
          advice(tr("忌"), entries: almanac.avoids, color: unlucky)
        }
        .padding(.vertical, 12)
      }
      if preferences.showAlmanacHours {
        let current = almanac.currentHour(at: now, on: day, calendar: CalendarEngine.gregorian())
        Divider()
        DisclosureGroup {
          hourTable(almanac.hours, current: current)
        } label: {
          almanacSectionLabel(tr("时辰吉凶")) {
            if let current {
              HStack(spacing: 4) {
                Text(tr("当前\(current.branch)时") + " ·")
                luckLabel(current.isLucky)
              }
            }
          }
        }
      }
      if preferences.showAlmanacDetails {
        let clash = tr("冲\(almanac.opposingZodiac) · 煞\(almanac.ominousDirection)")
        Divider()
        DisclosureGroup(isExpanded: $showsProfessionalDetails) {
          almanacDetails(almanac, clash: clash, showsGanzhi: showsGanzhi)
        } label: {
          almanacSectionLabel(tr("专业黄历")) {
            if !showsProfessionalDetails { Text(verbatim: clash) }
          }
        }
      }
    }
    .disclosureGroupStyle(AlmanacDisclosureStyle())
  }

  private func almanacSectionLabel<Summary: View>(
    _ title: String, @ViewBuilder summary: () -> Summary
  ) -> some View {
    let titleText = Text(verbatim: title).font(.system(size: 13, weight: .semibold))
    let summaryView = summary().dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        titleText
        Spacer(minLength: 0)
        summaryView
      }
      .fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 3) {
        titleText
        summaryView
      }
    }
  }

  private func advice(_ label: String, entries: [String], color: Color) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(verbatim: label).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
        .frame(minWidth: 24, minHeight: 24)
        .padding(.horizontal, 4)
        .background(color.opacity(0.1), in: Capsule())
        .fixedSize()
      CalendarAlmanacTerms(entries: entries.isEmpty ? [tr("无")] : entries)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 3)
    }
  }

  private func almanacDetails(_ almanac: CalendarAlmanac, clash: String, showsGanzhi: Bool)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      if showsGanzhi, let ganzhiSummary {
        Text(verbatim: ganzhiSummary).font(.caption).foregroundStyle(DS.Palette.textSecondary)
      }
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
        almanacField(tr("冲煞")) { Text(verbatim: clash) }
        almanacField(tr("值神")) {
          HStack(spacing: 4) {
            Text(almanac.twelveStar)
            luckLabel(almanac.twelveStarIsLucky)
          }
        }
        almanacField(tr("建除十二神")) { Text(almanac.duty) }
        almanacField(tr("二十八星宿")) {
          HStack(spacing: 6) {
            Text(almanac.star)
            luckLabel(almanac.starIsLucky)
          }
        }
        almanacField(tr("纳音")) { Text(almanac.sound) }

        Divider().gridCellUnsizedAxes(.horizontal).padding(.vertical, 3)

        almanacField(tr("吉神宜趋")) { Text(almanac.luckyGods.joined(separator: " · ")) }
        almanacField(tr("凶神宜忌")) { Text(almanac.unluckyGods.joined(separator: " · ")) }
        almanacField(tr("今日胎神")) { Text(almanac.fetus) }
        almanacField(tr("彭祖百忌")) { Text(almanac.pengZu.joined(separator: "\n")) }
      }
      .font(.system(size: 13))
    }
  }

  private func almanacField<Value: View>(
    _ title: String, @ViewBuilder value: () -> Value
  ) -> some View {
    GridRow(alignment: .firstTextBaseline) {
      Text(verbatim: title)
        .dsFont(.xs)
        .foregroundStyle(DS.Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      value()
        .foregroundStyle(DS.Palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func hourTable(_ hours: [CalendarAlmanac.Hour], current: CalendarAlmanac.Hour?)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        hourGrid(hours, columns: 6, currentID: current?.id)
        hourGrid(hours, columns: 4, currentID: current?.id)
        hourGrid(hours, columns: 3, currentID: current?.id)
      }
      Text(tr("23:00 起的晚子时按次日干支计算。"))
        .font(.system(size: 11))
        .foregroundStyle(DS.Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func hourGrid(_ hours: [CalendarAlmanac.Hour], columns: Int, currentID: Int?) -> some View
  {
    Grid(horizontalSpacing: 4, verticalSpacing: 4) {
      ForEach(Array(stride(from: 0, to: hours.count, by: columns)), id: \.self) { start in
        GridRow {
          ForEach(hours.dropFirst(start).prefix(columns)) { hour in
            let isCurrent = hour.id == currentID
            let currentLabel = isCurrent ? tr("当前\(hour.branch)时") + " · " : ""
            VStack(spacing: 3) {
              HStack(spacing: 4) {
                Text(hour.stem + hour.branch).font(.system(size: 13, weight: .semibold))
                luckLabel(hour.isLucky, compact: true).font(.system(size: 11))
              }
              Text(hour.timeRange).font(.system(size: 11)).monospacedDigit()
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize()
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.vertical, 6)
            .frame(minWidth: 73, maxWidth: .infinity)
            .background(
              isCurrent ? DS.Palette.sidebarSelected : Color.clear,
              in: RoundedRectangle(cornerRadius: DS.Radius.sm)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
              "\(currentLabel)\(hour.stem)\(hour.branch) \(hour.timeRange) \(tr(hour.isLucky ? "吉" : "凶"))"
            )
          }
        }
      }
    }
  }

  @ViewBuilder private func luckLabel(_ isLucky: Bool, compact: Bool = false) -> some View {
    let color = isLucky ? lucky : unlucky
    if compact && !L10n.language.isChinese {
      Image(systemName: isLucky ? "checkmark" : "xmark")
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(color)
        .accessibilityLabel(tr(isLucky ? "吉" : "凶"))
        .help(tr(isLucky ? "吉" : "凶"))
    } else {
      Text(tr(isLucky ? "吉" : "凶")).foregroundStyle(color)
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
    if features.contains(.overseasFestivals) {
      let events = day.internationalEvents
      if !events.isEmpty {
        rows.append(
          .init(feature: .overseasFestivals, value: events.map(tr).joined(separator: " · ")))
      }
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

private struct AlmanacDisclosureStyle: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        HStack(spacing: 6) {
          Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.forward")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(DS.Palette.textTertiary)
            .frame(width: 8)
            .accessibilityHidden(true)
          configuration.label
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .textSelection(.disabled)
      .accessibilityValue(tr(configuration.isExpanded ? "已展开" : "已收起"))
      if configuration.isExpanded {
        configuration.content.padding(.bottom, 12)
      }
    }
  }
}
