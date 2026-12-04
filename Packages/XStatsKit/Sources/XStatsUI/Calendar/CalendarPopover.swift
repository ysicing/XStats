// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
import EventKit
import Localization
import SwiftUI

/// 菜单栏月历随当前显示器的可用区域缩放；额外卡片超出高度时在面板内滚动。
struct CalendarPopoverSizing: Equatable {
  let width: CGFloat
  let cellHeight: CGFloat
  let dayFontSize: CGFloat
  let subtitleFontSize: CGFloat
  let headerPadding: CGFloat
  let sectionSpacing: CGFloat
  let maxHeight: CGFloat

  static let standard = fitting(visibleSize: CGSize(width: 1920, height: 1080))

  static func fitting(visibleSize: CGSize) -> Self {
    let compact = visibleSize.width < 1100 || visibleSize.height < 850
    let width = min(compact ? 460 : 520, max(1, visibleSize.width - 2 * DS.Space.s2))
    let maxHeight = min(
      640, max(360, visibleSize.height * 0.72),
      max(1, visibleSize.height - DS.Space.s2))
    return .init(
      width: width, cellHeight: compact ? 48 : 56,
      dayFontSize: compact ? 17 : 19, subtitleFontSize: compact ? 10 : 11,
      headerPadding: compact ? 14 : 16, sectionSpacing: compact ? 12 : 14,
      maxHeight: maxHeight)
  }
}

/// 月历、黄历和当天安排在同一个面板内切换。
struct CalendarPopover: View {
  enum Page: Hashable {
    case month
    case almanac
    case agenda
  }

  @Environment(AppModel.self) private var model
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @State private var month: CalendarMonth
  @State private var yearInput: String
  @FocusState private var yearFocused: Bool
  @FocusState private var navigationFocused: Bool
  @State private var selected: CalendarDay?
  @State private var pendingMonthChange: Task<Void, Never>?
  @State private var days: [CalendarDay]
  @State private var lastTodayID: String?
  @State private var page: Page
  @State private var almanac: CalendarAlmanac?
  @State private var holidayPlan: CalendarHolidayPlan?
  private let referenceDate: Date?
  private let sizing: CalendarPopoverSizing
  private let previewAgenda: CalendarAgendaResult?

  init(
    referenceDate: Date? = nil, initialPage: Page = .month,
    sizing: CalendarPopoverSizing = .standard, firstWeekday: Int,
    previewAgenda: CalendarAgendaResult? = nil
  ) {
    self.referenceDate = referenceDate
    self.sizing = sizing
    self.previewAgenda = previewAgenda
    let today = CalendarEngine.today(at: referenceDate ?? Date())
    let month = CalendarMonth(year: today?.year ?? 2026, month: today?.month ?? 1)
    _month = State(initialValue: month)
    _yearInput = State(initialValue: String(month.year))
    _selected = State(initialValue: today)
    _page = State(initialValue: initialPage)
    _almanac = State(initialValue: nil)
    _lastTodayID = State(initialValue: today?.id)
    _days = State(
      initialValue: CalendarEngine.month(
        year: month.year, month: month.month, firstWeekday: firstWeekday))
    _holidayPlan = State(initialValue: nil)
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 60)) { context in
      let now = referenceDate ?? context.date
      let today = CalendarEngine.today(at: now)
      // 摘要在详情覆盖期间仍保留在月历中，由两个视图共用选中日的日程。
      let schedule: CalendarDayAgenda? =
        if let selected, showsAgenda || page == .agenda, !isSnapshot || page != .almanac {
          CalendarDayAgenda(
            items: previewAgenda?.items ?? model.calendarAgenda.items, date: selected.date,
            now: now, calendar: CalendarEngine.gregorian())
        } else {
          nil
        }
      VStack(spacing: 0) {
        Group {
          if page == .month { header(today: today) } else { detailHeader(today: today) }
        }
        .padding(sizing.headerPadding)
        Group {
          if isSnapshot {
            if page == .month {
              monthContent(today: today, schedule: schedule)
                // 日程异步载入，初次测量需为摘要行留出空间，后续刷新只在面板内滚动。
                .padding(.bottom, reservesAgendaSpace ? 112 : 0)
            } else {
              detailContent(now: now, schedule: schedule)
            }
          } else {
            ScrollView {
              monthContent(today: today, schedule: schedule).overlayScrollers()
            }
            .scrollBounceBehavior(.basedOnSize)
            // 详情期间保留月历的滚动位置；只让当前页面响应点击与辅助功能。
            .opacity(page == .month ? 1 : 0)
            .accessibilityHidden(page != .month)
            .disabled(page != .month)
            .allowsHitTesting(page == .month)
            .overlay {
              if page != .month {
                ScrollView {
                  detailContent(now: now, schedule: schedule).overlayScrollers()
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(page)
              }
            }
          }
        }
        .environment(\.isPopover, true)
      }
      .onChange(of: today?.id) { _, newID in
        // 正在看今天时跨日自动跟进；浏览历史日期时保留用户选择。
        if selected?.id == lastTodayID, let today {
          selected = today
          month = CalendarMonth(year: today.year, month: today.month)
        }
        lastTodayID = newID
        refreshHolidayPlan(at: referenceDate ?? context.date)
      }
    }
    .frame(width: isSnapshot ? sizing.width : nil)
    .frame(maxWidth: isSnapshot ? nil : .infinity)
    .frame(maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
    .fixedSize(horizontal: false, vertical: isSnapshot)
    .background(DS.Palette.background, in: RoundedRectangle(cornerRadius: DS.Radius.xl))
    .appLanguageEnvironment()
    .overlay { RoundedRectangle(cornerRadius: DS.Radius.xl).strokeBorder(DS.Palette.border) }
    .focusable(!isSnapshot)
    .focusEffectDisabled()
    .focused($navigationFocused)
    .onKeyPress(keys: [.leftArrow, .rightArrow, .space], phases: .down) { press in
      // 仅处理日历本身的焦点，不抢年份编辑、月份选择和按钮的键盘操作。
      // 方向键本身会带 numericPad / function 标记，不能据此判断用户按了组合键。
      let shortcutModifiers = press.modifiers.intersection([.command, .option, .control, .shift])
      guard !isSnapshot, navigationFocused, !yearFocused, shortcutModifiers.isEmpty else {
        return .ignored
      }
      switch press.key {
      case .leftArrow where page == .month:
        shift(-1)
      case .rightArrow where page == .month:
        shift(1)
      case .space:
        guard let today = CalendarEngine.today(at: referenceDate ?? Date()) else { return .ignored }
        goToToday(today)
      default:
        return .ignored
      }
      return .handled
    }
    .onAppear {
      reload()
      refreshAlmanac()
      refreshHolidayPlan(at: referenceDate ?? Date())
      if !isSnapshot {
        navigationFocused = true
        model.calendarAgenda.refreshAuthorization()
      }
    }
    .task(id: agendaQuery) {
      guard !isSnapshot else { return }
      await model.calendarAgenda.load(agendaQuery)
    }
    .onDisappear {
      pendingMonthChange?.cancel()
      if !isSnapshot { model.calendarAgenda.clear() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
      if !isSnapshot
        && (model.settings.calendarPreferences.showEvents
          || model.settings.calendarPreferences.showReminders)
      {
        model.calendarAgenda.storeChanged()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      if !isSnapshot { model.calendarAgenda.refreshAuthorization() }
    }
    .onChange(of: month) { _, newMonth in
      yearInput = String(newMonth.year)
      reload()
      refreshHolidayPlan(at: referenceDate ?? Date())
    }
    .onChange(of: selected?.id) { _, _ in refreshAlmanac() }
    .onChange(of: model.settings.calendarFeatures) { _, _ in
      refreshHolidayPlan(at: referenceDate ?? Date())
    }
    .onChange(of: model.settings.calendarPreferences.showHolidayOverview) { _, _ in
      refreshHolidayPlan(at: referenceDate ?? Date())
    }
    .onChange(of: model.settings.calendarFirstWeekday) { _, _ in reload() }
    .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
      reload()
      refreshHolidayPlan(at: referenceDate ?? Date())
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
      guard referenceDate == nil, let today = CalendarEngine.today() else { return }
      if selected?.id == lastTodayID { goToToday(today) }
      lastTodayID = today.id
    }
  }

  private var showsAgenda: Bool {
    let preferences = model.settings.calendarPreferences
    return preferences.showEvents || preferences.showReminders
  }

  private var reservesAgendaSpace: Bool {
    let preferences = model.settings.calendarPreferences
    return referenceDate == nil
      && ((preferences.showEvents && model.calendarAgenda.eventsAccess == .fullAccess)
        || (preferences.showReminders && model.calendarAgenda.remindersAccess == .fullAccess))
  }

  private var visibleDays: ArraySlice<CalendarDay> {
    guard let last = days.lastIndex(where: { $0.month == month.month }) else { return days[...] }
    return days.prefix((last / 7 + 1) * 7)
  }

  private func monthContent(today: CalendarDay?, schedule: CalendarDayAgenda?) -> some View {
    VStack(spacing: sizing.sectionSpacing) {
      calendarGrid(today: today)
      if let selected {
        VStack(alignment: .leading, spacing: 10) {
          Divider()
          HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
              Text(dateTitle(selected))
                .font(.headline).accessibilityAddTraits(.isHeader)
              if model.settings.calendarFeatures.contains(.lunar),
                let lunar = CalendarEngine.lunarDateTitle(
                  at: selected.date, locale: L10n.locale, includesYear: true)
              {
                Text(lunar).font(.caption).foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            Spacer(minLength: 8)
            Button(action: showAlmanacDetails) {
              Label(tr("黄历详情"), systemImage: "chevron.forward")
                .labelStyle(CalendarForwardLabelStyle())
            }
            .font(.caption)
            .buttonStyle(.borderless)
          }
          if showsAgenda, let schedule {
            CalendarAgendaView(day: selected, schedule: schedule, usesPreview: previewAgenda != nil)
            {
              page = .agenda
            }
          }
        }
        if model.settings.calendarFeatures.contains(.seasonalInfo),
          let term = CalendarEngine.nextSolarTerm(after: selected)
        {
          Divider()
          let date = term.date.formatted(.dateTime.month().day().locale(L10n.locale))
          Text(tr("下个节气 · \(date) \(tr(term.name))"))
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      if model.settings.calendarFeatures.contains(.holidays),
        model.settings.calendarPreferences.showHolidayOverview,
        CalendarEngine.hasHolidayData(year: month.year)
      {
        // 与实际显示共用开关和年份边界；关闭概览时不为测量查询假期。
        let displayedPlan =
          isSnapshot
          ? CalendarEngine.holidayPlan(from: referenceDate ?? Date(), displayedYear: month.year)
          : holidayPlan
        if let displayedPlan { CalendarHolidayPlanView(plan: displayedPlan) }
      }
      if model.settings.calendarFeatures.contains(.holidays),
        !CalendarEngine.hasHolidayData(year: month.year)
      {
        Text(tr("该年份暂无中国法定假日与调休数据"))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 8 + DS.Space.s3)
    .padding(.bottom, 8 + DS.Space.s1)
  }

  private func detailContent(now: Date, schedule: CalendarDayAgenda?) -> some View {
    VStack(alignment: .leading, spacing: sizing.sectionSpacing) {
      if let selected {
        if page == .almanac {
          // 截图及脱离窗口的测量不会先执行 onAppear。
          let displayedAlmanac = isSnapshot ? CalendarEngine.almanac(for: selected) : almanac
          CalendarAlmanacView(
            day: selected, almanac: displayedAlmanac, features: model.settings.calendarFeatures,
            preferences: model.settings.calendarPreferences, now: now
          )
          .id(selected.id)
        } else if page == .agenda, let schedule {
          Text(dateTitle(selected)).font(.headline).accessibilityAddTraits(.isHeader)
          CalendarAgendaView(day: selected, schedule: schedule, usesPreview: previewAgenda != nil)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 8 + DS.Space.s3)
    .padding(.bottom, 8 + DS.Space.s1)
  }

  private func dateTitle(_ day: CalendarDay) -> String {
    day.date.formatted(.dateTime.month().day().weekday(.wide).locale(L10n.locale))
  }

  private var agendaQuery: CalendarAgendaQuery {
    let calendar = CalendarEngine.gregorian()
    let days = visibleDays
    let start = calendar.startOfDay(for: days.first?.date ?? referenceDate ?? Date())
    let last = calendar.startOfDay(for: days.last?.date ?? start)
    let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
    let settings = model.settings
    return .init(
      start: start, end: end,
      events: settings.calendarPreferences.showEvents,
      reminders: settings.calendarPreferences.showReminders,
      eventIDs: settings.calendarEventSourceIDs, reminderIDs: settings.calendarReminderSourceIDs,
      revision: model.calendarAgenda.revision, timeZone: .current)
  }

  private func header(today: CalendarDay?) -> some View {
    HStack(spacing: 6) {
      TextField(tr("年份"), text: $yearInput)
        .textFieldStyle(.plain)
        .font(.system(size: 16, weight: .semibold))
        .multilineTextAlignment(.center)
        .frame(width: 50, height: 28)
        .background(
          yearFocused ? DS.Palette.surface : .clear,
          in: RoundedRectangle(cornerRadius: DS.Radius.sm)
        )
        .accessibilityLabel(tr("年份"))
        .focused($yearFocused)
        .onSubmit {
          commitYearInput()
          yearFocused = false
          navigationFocused = true
        }
        .onChange(of: yearFocused) { _, focused in
          if !focused { commitYearInput() }
        }
      Picker(tr("月份"), selection: $month.month) {
        ForEach(1...12, id: \.self) { value in Text(monthName(value)).tag(value) }
      }
      .font(.system(size: 16, weight: .semibold))
      .labelsHidden().fixedSize()
      Spacer(minLength: 0)
      Button {
        shift(-1)
      } label: {
        Image(systemName: "chevron.backward").frame(width: 28, height: 28)
      }
      .help(tr("上个月")).accessibilityLabel(tr("上个月"))
      .disabled(month.shifted(by: -1) == nil)
      Button {
        if let today { goToToday(today) }
      } label: {
        Text(tr("今天")).frame(minWidth: 32, minHeight: 28)
      }
      Button {
        shift(1)
      } label: {
        Image(systemName: "chevron.forward").frame(width: 28, height: 28)
      }
      .help(tr("下个月")).accessibilityLabel(tr("下个月"))
      .disabled(month.shifted(by: 1) == nil)
      Button {
        model.openCalendarSettings()
      } label: {
        Image(systemName: "gearshape").frame(width: 28, height: 28)
      }
      .help(tr("日历设置…")).accessibilityLabel(tr("日历设置…"))
    }
    .buttonStyle(.borderless)
  }

  private func calendarGrid(today: CalendarDay?) -> some View {
    let features = model.settings.calendarFeatures
    let preferences = model.settings.calendarPreferences
    let firstWeekday = model.settings.calendarFirstWeekday
    let days = visibleDays
    let markedDays = previewAgenda?.markedDays ?? model.calendarAgenda.markedDays
    let calendar = CalendarEngine.gregorian()
    return VStack(spacing: sizing.cellHeight < 50 ? 6 : 7) {
      HStack(spacing: 4) {
        ForEach(0..<7) { offset in
          let weekday = (firstWeekday - 1 + offset) % 7 + 1
          Text(weekdayName(weekday))
            .font(.system(size: sizing.cellHeight < 50 ? 11 : 12, weight: .medium))
            .foregroundStyle(DS.Palette.textSecondary)
            .frame(maxWidth: .infinity)
        }
      }
      .padding(.bottom, sizing.cellHeight < 50 ? 2 : 3)
      // 月历固定最多 42 格，无需懒布局的高度估算与反复放置。
      VStack(spacing: sizing.cellHeight < 50 ? 3 : 4) {
        ForEach(0..<(days.count / 7), id: \.self) { row in
          HStack(spacing: 4) {
            ForEach(days.dropFirst(row * 7).prefix(7)) { day in
              CalendarDayCell(
                day: day, features: features, isCurrentMonth: day.month == month.month,
                isToday: day.id == today?.id, isSelected: day.id == selected?.id,
                preferences: preferences, sizing: sizing,
                hasAgenda: markedDays.contains(calendar.startOfDay(for: day.date))
              ) {
                selectDayCell(day)
              }
            }
          }
        }
      }
    }
    .background {
      if page == .month, colorSchemeContrast != .increased, let selected,
        let url = CalendarSeasonalContent.monthArtworkURL(
          for: selected, features: features, preferences: preferences),
        let artwork = CalendarSeasonalContent.artwork(at: url)
      {
        GeometryReader { geometry in
          Image(nsImage: artwork)
            .resizable()
            .scaledToFill()
            .frame(
              width: geometry.size.width, height: geometry.size.height * 0.78,
              alignment: .bottomTrailing
            )
            .overlay {
              // 上方融入面板底色，图案留在网格底部；深色下压低插画亮度以衬托浅色文字。
              LinearGradient(
                stops: [
                  .init(color: DS.Palette.background, location: 0),
                  .init(color: DS.Palette.background.opacity(0.94), location: 0.28),
                  .init(
                    color: DS.Palette.background.opacity(colorScheme == .dark ? 0.85 : 0.70),
                    location: 0.65),
                  .init(
                    color: DS.Palette.background.opacity(colorScheme == .dark ? 0.78 : 0.60),
                    location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
      }
    }
  }

  private func selectDayCell(_ day: CalendarDay) {
    pendingMonthChange?.cancel()
    selected = day
    let event = NSApp.currentEvent
    let mouseClick =
      event?.type == .leftMouseUp || event?.type == .leftMouseDown
    let doubleClick = mouseClick && event?.clickCount == 2
    if day.month != month.month, CalendarMonth.years.contains(day.year) {
      let nextMonth = CalendarMonth(year: day.year, month: day.month)
      if mouseClick, !doubleClick {
        // 先选中跨月日期，让第二次点击仍落在原单元格，再决定是否换月。
        let originalMonth = month
        pendingMonthChange = Task { @MainActor in
          try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
          guard !Task.isCancelled, page == .month, month == originalMonth, selected?.id == day.id
          else { return }
          month = nextMonth
        }
      } else {
        month = nextMonth
      }
    }
    if doubleClick { showAlmanacDetails() }
  }

  private func showAlmanacDetails() {
    pendingMonthChange?.cancel()
    page = .almanac
    refreshAlmanac()
  }

  private func detailHeader(today: CalendarDay?) -> some View {
    HStack {
      Button {
        page = .month
        navigationFocused = true
      } label: {
        Label(tr("返回月历"), systemImage: "chevron.backward")
      }
      Spacer()
      Button(tr("今天")) {
        if let today { goToToday(today) }
      }
      if page == .almanac {
        let layout = model.settings.calendarPreferences.almanacLayout
        let next: CalendarPreferences.AlmanacLayout = layout == .compact ? .seasonal : .compact
        let help = next == .seasonal ? tr("切换到节令布局") : tr("切换到简明布局")
        Button {
          model.settings.calendarPreferences.almanacLayout = next
        } label: {
          Image(systemName: next == .seasonal ? "sun.horizon" : "list.bullet")
            .frame(width: 28, height: 28)
        }
        .help(help)
        .accessibilityLabel(tr("黄历布局"))
        .accessibilityValue(layout.title)
        .accessibilityHint(help)
      }
      Button {
        model.openCalendarSettings()
      } label: {
        Image(systemName: "gearshape").frame(width: 28, height: 28)
      }
      .help(tr("日历设置…")).accessibilityLabel(tr("日历设置…"))
    }
    .buttonStyle(.borderless)
  }

  private func refreshAlmanac() {
    guard !isSnapshot else { return }
    guard page == .almanac, let selected else {
      almanac = nil
      return
    }
    guard almanac?.id != selected.id else { return }
    almanac = CalendarEngine.almanac(for: selected)
  }

  private func refreshHolidayPlan(at date: Date) {
    guard !isSnapshot else { return }
    guard model.settings.calendarFeatures.contains(.holidays),
      model.settings.calendarPreferences.showHolidayOverview
    else {
      holidayPlan = nil
      return
    }
    holidayPlan = CalendarEngine.holidayPlan(from: date, displayedYear: month.year)
  }

  private func reload() {
    selected = CalendarEngine.selection(selected, in: month)
    days = CalendarEngine.month(
      year: month.year, month: month.month, firstWeekday: model.settings.calendarFirstWeekday)
  }

  private func shift(_ delta: Int) {
    guard let next = month.shifted(by: delta) else { return }
    month = next
    selected = CalendarEngine.day(year: next.year, month: next.month, day: 1)
  }

  private func commitYearInput() {
    if let year = Int(yearInput), CalendarMonth.years.contains(year) {
      month.year = year
    }
    yearInput = String(month.year)
  }

  private func goToToday(_ today: CalendarDay) {
    month = CalendarMonth(year: today.year, month: today.month)
    selected = today
  }

  private func monthName(_ month: Int) -> String {
    CalendarSymbols.current().months[month - 1]
  }

  private func weekdayName(_ weekday: Int) -> String {
    CalendarSymbols.current().weekdays[weekday - 1]
  }
}

/// 月份与星期名只随应用语言变化；按 locale 缓存一份，避免每次重绘为每个月份、星期新建 DateFormatter
@MainActor
private enum CalendarSymbols {
  private static var cached: (locale: Locale, months: [String], weekdays: [String])?

  static func current() -> (months: [String], weekdays: [String]) {
    let locale = L10n.locale
    if let cached, cached.locale == locale { return (cached.months, cached.weekdays) }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.calendar = CalendarEngine.gregorian()
    cached = (locale, formatter.monthSymbols, formatter.shortWeekdaySymbols)
    return (formatter.monthSymbols, formatter.shortWeekdaySymbols)
  }
}

private struct CalendarDayCell: View {
  let day: CalendarDay
  let features: Set<CalendarFeature>
  let isCurrentMonth: Bool
  let isToday: Bool
  let isSelected: Bool
  let preferences: CalendarPreferences
  let sizing: CalendarPopoverSizing
  let hasAgenda: Bool
  let action: () -> Void

  private var holiday: CalendarDay.Holiday? { features.contains(.holidays) ? day.holiday : nil }

  var body: some View {
    let showsLunar = features.contains(.lunar)
    let largeLunarText = showsLunar && preferences.largeLunarText
    let strongerLunarText = showsLunar && preferences.strongerLunarText
    let subtitle = day.subtitle(features: features)
    let cellShape = RoundedRectangle(cornerRadius: DS.Radius.md)
    Button(action: action) {
      VStack(spacing: 3) {
        Text(day.day.formatted(.number.locale(L10n.locale))).font(
          .system(
            size: sizing.dayFontSize,
            weight: isToday || isSelected ? .semibold : .regular)
        )
        .foregroundStyle(isSelected ? DS.Palette.onPrimary : DS.Palette.textPrimary)
        if !subtitle.isEmpty {
          Text(tr(subtitle))
            .font(
              .system(
                size: largeLunarText ? sizing.subtitleFontSize + 2 : sizing.subtitleFontSize,
                weight: strongerLunarText ? .semibold : .regular)
            )
            .foregroundStyle(
              isSelected
                ? DS.Palette.onPrimary
                : subtitle == day.solarTerm ? Color.accentColor : DS.Palette.textSecondary
            )
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
      }
      .frame(maxWidth: .infinity)
      .frame(height: sizing.cellHeight + (largeLunarText ? 8 : 0))
      .background(isSelected ? Color.accentColor : .clear, in: cellShape)
      .overlay {
        if isToday && !isSelected {
          cellShape.strokeBorder(Color.accentColor, lineWidth: 1.5)
        }
      }
      .overlay(alignment: .topLeading) {
        if let holiday {
          Text(tr(holiday.isWork ? "班" : "休"))
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.white)
            .padding(3)
            .background(
              holiday.isWork ? Color.secondary : DS.Palette.error,
              in: RoundedRectangle(cornerRadius: 3)
            )
            .padding(2)
        }
      }
      .overlay(alignment: .topTrailing) {
        if hasAgenda {
          Circle()
            .fill(isSelected ? DS.Palette.onPrimary : Color.accentColor)
            .frame(width: 5, height: 5)
            .padding(7)
            .accessibilityHidden(true)
        }
      }
      .opacity(isCurrentMonth || isSelected ? 1 : 0.5)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      [
        day.id, features.contains(.lunar) ? day.lunarSummary : "",
        tr(day.subtitle(features: features)),
        holiday.map { tr($0.isWork ? "调休上班" : "放假") } ?? "", isToday ? tr("今天") : "",
        hasAgenda ? tr("有日程或提醒") : "",
      ]
      .filter { !$0.isEmpty }.joined(separator: ", ")
    )
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
