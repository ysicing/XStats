// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Charts
import Localization
import SwiftUI

extension WellnessActivityKind {
  var title: String {
    switch self {
    case .focus: tr("专注")
    case .rest: tr("休息")
    }
  }
  var symbol: String {
    switch self {
    case .focus: "timer"
    case .rest: "eye"
    }
  }
}

enum WellnessFormat {
  static func timer(_ seconds: TimeInterval) -> String {
    Duration.seconds(max(0, seconds.rounded(.up)))
      .formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)).locale(L10n.locale))
  }
  static func number(_ value: Int) -> String { value.formatted(.number.locale(L10n.locale)) }
  static func duration(_ seconds: TimeInterval) -> String {
    if seconds > 0 && seconds < 60 { return tr("\(number(Int(seconds.rounded(.down)))) 秒") }
    return tr("\(number(Int(max(0, seconds) / 60))) 分钟")
  }
  static func time(_ date: Date) -> String {
    date.formatted(.dateTime.hour().minute().locale(L10n.locale))
  }
}

struct WellnessHealthCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let wellness = model.wellness
    Card {
      ViewThatFits(in: .horizontal) {
        HStack {
          heading.fixedSize()
          Spacer(minLength: DS.Space.s3)
          restControls
        }
        VStack(alignment: .leading, spacing: DS.Space.s2) {
          heading
          restControls
        }
      }
      if wellness.isEyeRestActive {
        HStack {
          Text(wellness.breakKind.title)
          Text(WellnessFormat.timer(wellness.eyeRestSecondsRemaining))
            .monospacedDigit().environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityElement(children: .combine)
      } else if TimerReminderStatus(wellness: wellness) != .disabled {
        WellnessReminderRow(wellness: wellness)
      }
      if wellness.canContinueFocus && !wellness.isEyeRestActive {
        Button(tr("继续专注")) { wellness.continueFocus() }
          .buttonStyle(DSButtonStyle(kind: .primary))
      }
      if let error = wellness.storageError {
        Text(error).dsFont(.xs).foregroundStyle(DS.Palette.error)
      }
    }
  }

  private var heading: some View {
    Label(tr("休息"), systemImage: "eye").dsFont(.sm, weight: .semibold)
  }

  private var restControls: some View {
    ViewThatFits(in: .horizontal) {
      HStack {
        RestActionsMenu()
        RestOptionsButton(forBreaks: true)
      }.fixedSize()
      VStack(alignment: .leading, spacing: DS.Space.s2) {
        RestActionsMenu()
        RestOptionsButton(forBreaks: true)
      }
    }
  }
}

struct WellnessReminderRow: View {
  let wellness: WellnessController
  var beforeAccept: () -> Void = {}

  var body: some View {
    let status = TimerReminderStatus(wellness: wellness)
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Space.s2) {
        statusLabel(status).fixedSize()
        Spacer(minLength: DS.Space.s2)
        if status == .pending { pendingActions.fixedSize() }
      }
      VStack(alignment: .leading, spacing: DS.Space.s1) {
        statusLabel(status)
        if status == .pending { pendingActions }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
  }

  @ViewBuilder private func statusLabel(_ status: TimerReminderStatus) -> some View {
    if case .scheduled(let date) = status, let kind = wellness.nextReminderKind {
      HStack(spacing: DS.Space.s2) {
        Label(kind.title, systemImage: kind.symbol)
        Text(WellnessFormat.time(date))
          .monospacedDigit().accessibilityLabel(status.title)
      }
      .accessibilityElement(children: .combine)
    } else if status == .pending {
      let kinds = HealthReminderKind.allCases.filter { wellness.pending.contains($0) }
      Label(pendingTitle(kinds), systemImage: kinds.first?.symbol ?? "bell")
    } else {
      HStack(spacing: DS.Space.s2) {
        Label(tr("休息提醒"), systemImage: "bell")
        Text(status.title)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func pendingTitle(_ kinds: [HealthReminderKind]) -> String {
    let formatter = ListFormatter()
    formatter.locale = L10n.locale
    return formatter.string(from: kinds.map(\.title)) ?? tr("待处理")
  }

  private var pendingActions: some View {
    let pending = wellness.pending
    let combinesBreaks = pending.contains(.rest) && pending.contains(.stand)
    return Menu(tr("待处理")) {
      if combinesBreaks {
        Button(tr("开始休息")) {
          beforeAccept()
          wellness.acceptReminder([.rest, .stand])
        }
      }
      ForEach(HealthReminderKind.allCases, id: \.self) { kind in
        if pending.contains(kind) && !(combinesBreaks && kind.isScreenBreak) {
          Button {
            if kind != .water && kind != .blink { beforeAccept() }
            wellness.acceptReminder([kind])
          } label: {
            Label(kind == .pelvic ? tr("开始跟练") : kind.title, systemImage: kind.symbol)
          }
        }
      }
      if let screenBreak = pending.first(where: \.isScreenBreak) {
        Divider()
        Button(tr("稍后 10 分钟")) { wellness.postpone(screenBreak) }
      }
    }
    .menuStyle(.borderlessButton).controlSize(.small)
  }
}

struct WellnessTodayCard: View {
  @Environment(AppModel.self) private var model
  @State private var showsStatistics = false

  var body: some View {
    let today = model.wellness.summary.today
    Card {
      HStack {
        Label(tr("今日概览"), systemImage: "chart.bar")
          .dsFont(.sm, weight: .semibold)
        Spacer()
        Button(tr("查看统计")) { showsStatistics = true }
          .buttonStyle(.plain).dsFont(.xs).foregroundStyle(DS.Palette.primary)
      }
      LazyVGrid(
        columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading,
        spacing: DS.Space.s3
      ) {
        metric(tr("专注"), value: WellnessFormat.duration(today?.focusSeconds ?? 0), symbol: "timer")
        metric(tr("休息"), value: WellnessFormat.duration(today?.restSeconds ?? 0), symbol: "eye")
      }
      Text(tr("已记录 \(WellnessFormat.number(today?.focusCount ?? 0)) 轮"))
        .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)

    }
    .sheet(isPresented: $showsStatistics) { WellnessStatisticsView(wellness: model.wellness) }
  }

  private func metric(_ title: String, value: String, symbol: String) -> some View {
    HStack(spacing: DS.Space.s2) {
      Image(systemName: symbol).foregroundStyle(DS.Palette.textSecondary)
        .frame(width: DS.Size.iconStandalone)
      VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
        Text(title).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
        Text(value).dsFont(.base, weight: .semibold).monospacedDigit()
      }
      Spacer(minLength: 0)
    }
  }
}

struct WellnessStatisticsView: View {
  let wellness: WellnessController
  @Environment(\.dismiss) private var dismiss
  @State private var confirmsClear = false

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s4) {
      HStack {
        Text(tr("活动统计")).dsFont(.lg, weight: .semibold)
        Spacer()
        MiniIconButton(systemName: "xmark", help: tr("关闭")) { dismiss() }
      }
      Text(tr("最近 7 天")).dsFont(.sm, weight: .medium)
      Chart(wellness.summary.days) { day in
        BarMark(
          x: .value(tr("日期"), day.date, unit: .day), y: .value(tr("分钟"), day.focusSeconds / 60)
        )
        .foregroundStyle(by: .value(tr("活动"), tr("专注")))
        BarMark(
          x: .value(tr("日期"), day.date, unit: .day), y: .value(tr("分钟"), day.restSeconds / 60)
        )
        .foregroundStyle(by: .value(tr("活动"), tr("休息")))
      }
      .chartForegroundStyleScale([tr("专注"): Color.blue, tr("休息"): Color.green])
      .chartXAxis {
        AxisMarks(values: .stride(by: .day)) { value in
          AxisValueLabel {
            if let date = value.as(Date.self) {
              Text(date.formatted(.dateTime.weekday(.abbreviated).locale(L10n.locale)))
            }
          }
        }
      }
      .frame(height: 150)
      Text(tr("今日时间线")).dsFont(.sm, weight: .medium)
      ScrollView {
        LazyVStack(spacing: DS.Space.s3) {
          if wellness.summary.todayActivities.isEmpty {
            Text(tr("今天还没有活动记录。"))
              .dsFont(.sm).foregroundStyle(DS.Palette.textSecondary).padding(.vertical, DS.Space.s6)
          }
          ForEach(Array(wellness.summary.todayActivities.suffix(100).reversed())) { activity in
            HStack(spacing: DS.Space.s3) {
              Image(systemName: activity.kind.symbol).frame(width: DS.Size.iconStandalone)
                .foregroundStyle(DS.Palette.textSecondary)
              VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
                Text(activity.kind.title).dsFont(.sm)
                Text(WellnessFormat.time(activity.startedAt)).dsFont(.xs).foregroundStyle(
                  DS.Palette.textSecondary)
              }
              Spacer()
              Text(WellnessFormat.duration(activity.duration))
                .dsFont(.sm).monospacedDigit()
            }
          }
        }
      }
      .frame(height: 210)
      HStack {
        Text(tr("仅保存在这台 Mac，保留 90 天。"))
          .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
        Spacer()
        Button(tr("清除记录"), role: .destructive) { confirmsClear = true }
          .buttonStyle(.plain).dsFont(.xs)
      }
    }
    .padding(DS.Space.s6).frame(width: 560)
    .appLanguageEnvironment()
    .confirmationDialog(tr("清除活动记录？"), isPresented: $confirmsClear, titleVisibility: .visible) {
      Button(tr("清除记录"), role: .destructive) { wellness.clearHistory() }
      Button(tr("取消"), role: .cancel) {}
    } message: {
      Text(tr("将删除本机专注与休息记录，计时配置和已有完成轮数保留。"))
    }
  }
}

struct WellnessEyeRestView: View {
  let wellness: WellnessController
  var dismiss: () -> Void = {}

  var body: some View {
    let language = wellness.settings.language.resolved
    ViewThatFits(in: .vertical) {
      curtainContent
      ScrollView {
        curtainContent
          .frame(maxWidth: .infinity)
      }
    }
    .frame(maxWidth: 560)
    .environment(\.locale, L10n.locale(for: language))
    .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
  }

  private var curtainContent: some View {
    let step = wellness.pelvicStep
    let seconds = step?.secondsRemaining ?? wellness.eyeRestSecondsRemaining
    return VStack(spacing: DS.Space.s4) {
      ViewThatFits(in: .horizontal) {
        RestCountdownRing(
          title: wellness.breakKind.title, secondsRemaining: seconds,
          duration: step?.duration ?? wellness.eyeRestDuration
        )
        .environment(\.layoutDirection, .leftToRight)
        VStack(spacing: DS.Space.s2) {
          Text(wellness.breakKind.title)
          Text(WellnessFormat.timer(seconds))
            .font(.largeTitle.monospacedDigit())
            .environment(\.layoutDirection, .leftToRight)
        }
      }
      if wellness.settings.wellnessPreferences.companionEnabled {
        RestCompanionView(kind: companionKind)
          .frame(width: 80, height: 80)
      }
      if let instruction = instruction(for: step?.phase) {
        Text(instruction)
          .font(.system(size: 34, weight: .medium, design: .rounded))
          .fixedSize(horizontal: false, vertical: true)
      }
      if wellness.breakKind == .eye || wellness.breakKind == .stand {
        Text(
          wellness.breakKind == .stand
            ? tr("走动几步，看看远处，让身体和眼睛都休息") : tr("看看远处，轻轻眨眼，放松肩颈")
        )
        .font(.system(size: 16)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: DS.Space.s3) { controls }.fixedSize()
        VStack(spacing: DS.Space.s2) { controls }
      }
      Text(tr("按 Esc 收起提醒，计时继续"))
        .dsFont(.xs).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .multilineTextAlignment(.center)
    .padding(DS.Space.s6)
  }

  private var controls: some View {
    Group {
      Button(tr("收起提醒"), action: dismiss)
      Button(wellness.breakKind.endActionTitle) {
        wellness.finishEyeRest(completed: false)
      }
    }
    .buttonStyle(DSButtonStyle(kind: .secondary))
  }

  private var companionKind: HealthReminderKind {
    switch wellness.breakKind {
    case .stand: .stand
    case .pelvic: .pelvic
    default: .rest
    }
  }

  private func instruction(for phase: PelvicExercise.Phase?) -> String? {
    switch wellness.breakKind {
    case .pelvic:
      switch phase {
      case .prepare: tr("准备")
      case .contract: tr("收缩")
      case .relax: tr("放松")
      case nil: nil
      }
    case .stand: tr("起身活动一下")
    case .eye: tr("让眼睛休息一下")
    case .short, .long: nil
    }
  }
}

extension ManualBreakKind {
  var endActionTitle: String { self == .pelvic ? tr("结束跟练") : tr("结束休息") }
}
