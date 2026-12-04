// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import EventKit
import Localization
import SwiftUI

struct CalendarAgendaView: View {
  @Environment(AppModel.self) private var model
  let day: CalendarDay
  let now: Date
  var previewItems: [CalendarAgendaItem]?
  var showAll: (() -> Void)?

  var body: some View {
    let agenda = model.calendarAgenda
    let preferences = model.settings.calendarPreferences
    let hasEvents =
      preferences.showEvents
      && (previewItems != nil || agenda.eventsAccess == .fullAccess)
    let hasReminders =
      preferences.showReminders
      && (previewItems != nil || agenda.remindersAccess == .fullAccess)
    let calendar = CalendarEngine.gregorian()
    let schedule = CalendarDayAgenda(
      items: previewItems ?? agenda.items, date: day.date, now: now, calendar: calendar)
    VStack(alignment: .leading, spacing: 8) {
      if preferences.showEvents && !hasEvents {
        accessNotice(tr("日程尚未授权"))
      }
      if preferences.showReminders && !hasReminders {
        accessNotice(tr("提醒事项尚未授权"))
      }
      if agenda.isLoading {
        ProgressView().controlSize(.small)
      } else if agenda.failed {
        Button(tr("读取失败，请重试")) { agenda.revision += 1 }.buttonStyle(.borderless)
      } else if let showAll {
        let items = schedule.upcoming ?? schedule.items
        let isToday = schedule.upcoming != nil
        let showsMore = isToday ? !schedule.items.isEmpty : schedule.items.count > 3
        if showsMore {
          HStack {
            if isToday {
              Text(tr(items.isEmpty ? "接下来 2 小时没有安排" : "接下来 2 小时"))
                .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            if showsMore {
              let count = schedule.items.count.formatted(.number.locale(L10n.locale))
              Button(action: showAll) {
                Label(
                  isToday ? tr("查看全天") : tr("查看全部 \(count) 项"),
                  systemImage: "chevron.forward"
                )
                .labelStyle(CalendarForwardLabelStyle())
              }
              .buttonStyle(.borderless)
            }
          }
          .font(.caption)
          .foregroundStyle(.secondary)
        }
        ForEach(items.prefix(3)) { item in
          agendaRow(item, calendar: calendar)
        }
        if items.isEmpty && !showsMore && (hasEvents || hasReminders) {
          emptyDay
        }
      } else if !schedule.items.isEmpty {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(schedule.items) { item in
            agendaRow(item, calendar: calendar)
          }
        }
      } else if hasEvents || hasReminders {
        emptyDay
      }
    }
  }

  private var emptyDay: some View {
    let settings = model.settings
    let noEvents =
      !settings.calendarPreferences.showEvents || settings.calendarEventSourceIDs?.isEmpty == true
    let noReminders =
      !settings.calendarPreferences.showReminders
      || settings.calendarReminderSourceIDs?.isEmpty == true
    return Text(tr(noEvents && noReminders ? "尚未选择任何列表" : "这一天没有日程或到期提醒"))
      .font(.caption).foregroundStyle(.secondary)
  }

  private func agendaRow(_ item: CalendarAgendaItem, calendar: Calendar) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Divider()
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: item.isReminder ? "square" : "circle.fill")
          .font(.system(size: 9))
          .foregroundStyle(item.isReminder ? DS.Palette.textSecondary : Color.accentColor)
          .frame(width: 14)
          .accessibilityHidden(true)
        Text(item.timeLabel(on: day.date, calendar: calendar))
          .font(.caption.monospacedDigit())
          .foregroundStyle(DS.Palette.textSecondary)
          .frame(minWidth: 56, maxWidth: 94, alignment: .leading)
        Text(item.title.isEmpty ? tr("无标题") : item.title)
          .font(.subheadline)
          .lineLimit(showAll == nil ? nil : 2)
          .frame(maxWidth: .infinity, alignment: .leading)
        if showAll == nil {
          Text(item.source)
            .font(.caption)
            .foregroundStyle(DS.Palette.textSecondary)
            .multilineTextAlignment(.trailing)
            .lineLimit(2)
        }
      }
      .padding(.vertical, 8)
      .accessibilityElement(children: .combine)
      .accessibilityValue(item.isReminder ? tr("提醒事项") : tr("日程"))
    }
  }

  private func accessNotice(_ title: String) -> some View {
    HStack {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button(tr("日历设置…")) { model.openCalendarSettings() }.buttonStyle(.borderless)
    }
  }
}

struct CalendarForwardLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 4) {
      configuration.title
      configuration.icon.imageScale(.small)
    }
  }
}

struct CalendarHolidayPlanView: View {
  let plan: CalendarHolidayPlan

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Label(tr(plan.name), systemImage: "sun.max").font(.subheadline.weight(.medium))
        Spacer()
        Text(plan.daysUntil == 0 ? tr("假期中") : tr("还有 \(number(plan.daysUntil)) 天"))
          .font(.subheadline).foregroundStyle(Color.accentColor)
      }
      Text(tr("\(range(plan.start, plan.end)) · 连休 \(number(plan.totalDays)) 天"))
        .font(.caption).foregroundStyle(.secondary)
      if !plan.leaveOptions.isEmpty {
        DisclosureGroup(tr("请假建议")) {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(plan.leaveOptions) { option in
              VStack(alignment: .leading, spacing: 3) {
                Text(tr("请 \(number(option.leaveDates.count)) 天，连休 \(number(option.totalDays)) 天"))
                  .font(.subheadline)
                Text(range(option.start, option.end)).font(.caption).foregroundStyle(.secondary)
                let dates = option.leaveDates.map {
                  $0.formatted(.dateTime.month().day().locale(L10n.locale))
                }
                Text(tr("请假日期：\(dates.formatted(.list(type: .and).locale(L10n.locale)))"))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
            Text(tr("按双休及已公布的中国调休安排计算，实际请假以单位批准为准。"))
              .font(.caption).foregroundStyle(.secondary)
          }.padding(.top, 8)
        }
        .font(.caption)
      }
    }
    .padding(12)
    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
  }

  private func number(_ value: Int) -> String { value.formatted(.number.locale(L10n.locale)) }

  private func range(_ start: Date, _ end: Date) -> String {
    let formatter = DateIntervalFormatter()
    formatter.locale = L10n.locale
    formatter.calendar = CalendarEngine.gregorian()
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter.string(from: start, to: end)
  }
}
