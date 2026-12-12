// SPDX-License-Identifier: AGPL-3.0-or-later

import CoreLocation
import Localization
import SwiftUI

struct AutomationSettingsPage: View {
  @Environment(AppModel.self) private var model
  @State private var editing: AutomationRule?
  @State private var deleting: AutomationRule?
  @State private var tested: UUID?

  private var store: AutomationStore { model.automation.store }

  var body: some View {
    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("自动化规则"), subtitle: tr("仅保存在本机，最多 20 条规则。")) {
          Button(tr("添加规则"), systemImage: "plus") { editing = AutomationRule() }
            .disabled(store.rules.count >= AutomationStore.limit)
        }
      }
      if store.rules.isEmpty {
        GroupRow {
          Text(tr("暂无规则")).dsFont(.sm).foregroundStyle(DS.Palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      ForEach(store.rules) { rule in
        GroupRow {
          HStack(spacing: DS.Space.s3) {
            DSToggle(
              isOn: Binding(
                get: { rule.isEnabled },
                set: { enabled in
                  var updated = rule
                  updated.isEnabled = enabled
                  store.save(updated)
                }), label: rule.name)
            VStack(alignment: .leading, spacing: DS.Space.s1) {
              Text(rule.name).dsFont(.sm, weight: .medium)
              HStack(spacing: DS.Space.s1) {
                Text(rule.condition.summary)
                Image(systemName: "arrow.forward").accessibilityHidden(true)
                Text(actionSummary(rule.action))
              }
              .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
              if let date = rule.lastFiredAt {
                Text(
                  tr(
                    "上次触发 \(date.formatted(.dateTime.month().day().hour().minute().locale(L10n.locale)))"
                  )
                )
                .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
              }
              if tested == rule.id {
                Text(tr("测试已记录，未执行动作。")).dsFont(.xs)
              }
            }
            Spacer(minLength: 0)
            Button(tr("测试")) {
              store.test(rule)
              tested = rule.id
            }
            Button(tr("编辑")) { editing = rule }
            Button(tr("删除"), systemImage: "trash", role: .destructive) { deleting = rule }
              .labelStyle(.iconOnly)
          }
        }
      }
    }
    .sheet(item: $editing) { rule in
      AutomationEditor(rule: rule)
    }
    .alert(
      tr("删除规则？"),
      isPresented: Binding(
        get: { deleting != nil },
        set: {
          if !$0 { deleting = nil }
        }), presenting: deleting
    ) { rule in
      Button(tr("删除"), role: .destructive) { store.delete(rule.id) }
      Button(tr("取消"), role: .cancel) {}
    } message: { rule in
      Text(rule.name)
    }
  }

  private func actionSummary(_ action: AutomationRule.Action) -> String {
    switch action {
    case .setKeepAwake(let active): return active ? tr("开启防休眠") : tr("停止防休眠")
    case .keepAwakeFor(let minutes): return tr("防休眠") + " · " + tr("\(minutes) 分钟")
    case .rest(let choice): return tr("番茄钟") + " · " + choice.title
    case .activateHosts(let id):
      let name = model.hosts.profiles.first { $0.id == id }?.name ?? tr("选择")
      return tr("切换 Hosts 环境") + " · " + name
    case .openPage(let route):
      return tr("打开页面") + " · " + (AppDeepLink.pages[route]?.headerTitle ?? route)
    case .setMenuBarLayout(let layout): return tr("菜单栏布局") + " · " + layout.title
    case .notify(let title, _): return tr("发送通知") + " · " + title
    }
  }
}

extension AutomationRule.Rest {
  fileprivate var title: String {
    switch self {
    case .startPause: tr("开始或暂停")
    case .reset: tr("重置")
    case .skip: tr("跳过")
    }
  }
}

extension AutomationRule.Condition {
  fileprivate var summary: String {
    switch self {
    case .cpuThreshold(let comparison, let percent):
      let threshold = (Double(percent) / 100).formatted(.percent.locale(L10n.locale))
      return comparison == .above ? tr("CPU 高于 \(threshold)") : tr("CPU 低于 \(threshold)")
    case .powerPlugged(let plugged): return plugged ? tr("接通电源") : tr("电池供电")
    case .wifiSSID(let name): return "Wi-Fi · " + name
    case .displayCountChanged: return tr("显示器数量变化")
    case .dailyTime(let hour, let minute, let weekday):
      let day = weekday.map { weekdayName($0) } ?? tr("每天")
      let time = timeOfDay(hour, minute).formatted(.dateTime.hour().minute().locale(L10n.locale))
      return day + " · " + time
    }
  }
}

private func weekdayName(_ weekday: Int) -> String {
  var calendar = Calendar.current
  calendar.locale = L10n.locale
  return calendar.weekdaySymbols[weekday - 1]
}

private func timeOfDay(_ hour: Int, _ minute: Int) -> Date {
  Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? .now
}

private struct AutomationEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State var rule: AutomationRule
  @State private var failed = false
  @State private var locationManager: CLLocationManager?

  private var available: Bool {
    if case .activateHosts(let id) = rule.action {
      return model.settings.hostsEnabled && model.hosts.profiles.contains { $0.id == id }
    }
    return true
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      Text(tr("自动化规则")).dsFont(.base, weight: .semibold)
      Form {
        TextField(tr("名称"), text: $rule.name, prompt: Text(tr("最多 40 个字符")))
        conditionFields
        actionFields
        Section {
          seconds(tr("持续时间"), value: $rule.debounceSeconds, range: 10...600)
          seconds(tr("最小触发间隔"), value: $rule.minimumIntervalSeconds, range: 60...86400)
        }
      }
      .formStyle(.grouped)
      HStack {
        if failed || !rule.isValid || !available {
          Text(tr("请填写所有字段并检查取值范围。")).dsFont(.xs).foregroundStyle(.secondary)
        }
        Spacer()
        Button(tr("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("保存")) {
          if model.automation.store.save(rule) {
            if case .notify = rule.action, rule.isEnabled, model.alerts.authorization == .unknown {
              model.alerts.requestAuthorization()
            }
            dismiss()
          } else {
            failed = true
          }
        }
        .keyboardShortcut(.defaultAction)
        .disabled(!rule.isValid || !available)
      }
    }
    .padding(DS.Space.s4)
    .frame(width: 520, height: 540)
    .environment(\.locale, L10n.locale)
  }

  private func seconds(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
    let bounds =
      range.lowerBound.formatted(.number.locale(L10n.locale)) + "–"
      + range.upperBound.formatted(.number.locale(L10n.locale))
    return TextField(title + " · " + bounds + " " + tr("秒"), value: value, format: .number)
      .multilineTextAlignment(.trailing)
  }

  @ViewBuilder private var conditionFields: some View {
    Section(tr("触发条件")) {
      Menu(rule.condition.summary) {
        Button("CPU") { rule.condition = .cpuThreshold(.above, percent: 80) }
        Button(tr("接通电源")) { rule.condition = .powerPlugged(true) }
        Button(tr("电池供电")) { rule.condition = .powerPlugged(false) }
        Button("Wi-Fi") { rule.condition = .wifiSSID("") }
        Button(tr("显示器数量变化")) { rule.condition = .displayCountChanged }
        Button(tr("时间")) { rule.condition = .dailyTime(hour: 9, minute: 0, weekday: nil) }
      }
      switch rule.condition {
      case .cpuThreshold(let comparison, let percent):
        Picker(
          "CPU",
          selection: Binding(
            get: { comparison },
            set: {
              rule.condition = .cpuThreshold($0, percent: percent)
            })
        ) {
          Text(tr("高于")).tag(AutomationRule.Comparison.above)
          Text(tr("低于")).tag(AutomationRule.Comparison.below)
        }
        Stepper(
          "\((Double(percent) / 100).formatted(.percent.locale(L10n.locale)))",
          value: Binding(
            get: { percent }, set: { rule.condition = .cpuThreshold(comparison, percent: $0) }),
          in: 5...100)
        if !model.settings.isModuleEnabled(.cpu) { Text(tr("请先开启 CPU 监控。")) }
      case .wifiSSID(let ssid):
        TextField(tr("网络名称"), text: Binding(get: { ssid }, set: { rule.condition = .wifiSSID($0) }))
        Text(tr("需要网络监控和定位权限。网络名称最多 32 字节。")).foregroundStyle(.secondary)
        Button(tr("定位权限…")) {
          // 只在用户操作时请求读取 SSID 所需的授权，不启动定位更新。
          let manager = locationManager ?? CLLocationManager()
          locationManager = manager
          if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
          } else if let url = URL(
            string:
              "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
          {
            NSWorkspace.shared.open(url)
          }
        }
      case .dailyTime(let hour, let minute, let weekday):
        DatePicker(
          tr("时间"),
          selection: Binding(
            get: { timeOfDay(hour, minute) },
            set: { date in
              let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
              rule.condition = .dailyTime(
                hour: parts.hour ?? hour, minute: parts.minute ?? minute, weekday: weekday)
            }), displayedComponents: .hourAndMinute)
        Picker(
          tr("重复"),
          selection: Binding(
            get: { weekday ?? 0 },
            set: {
              rule.condition = .dailyTime(hour: hour, minute: minute, weekday: $0 == 0 ? nil : $0)
            })
        ) {
          Text(tr("每天")).tag(0)
          ForEach(1...7, id: \.self) { day in Text(weekdayName(day)).tag(day) }
        }
      default: EmptyView()
      }
    }
  }

  @ViewBuilder private var actionFields: some View {
    Section(tr("动作")) {
      Menu(actionTitle) {
        Button(tr("开启防休眠")) { rule.action = .setKeepAwake(true) }
        Button(tr("停止防休眠")) { rule.action = .setKeepAwake(false) }
        Button(tr("限时防休眠")) { rule.action = .keepAwakeFor(minutes: 15) }
        Button(tr("番茄钟")) { rule.action = .rest(.startPause) }
        Button(tr("切换 Hosts 环境")) {
          rule.action = .activateHosts(model.hosts.profiles.first?.id ?? UUID())
        }
        Button(tr("打开页面")) { rule.action = .openPage("overview") }
        Button(tr("菜单栏布局")) { rule.action = .setMenuBarLayout(.combined) }
        Button(tr("发送通知")) { rule.action = .notify(title: "", body: "") }
      }
      switch rule.action {
      case .keepAwakeFor(let minutes):
        Picker(
          tr("时长"),
          selection: Binding(get: { minutes }, set: { rule.action = .keepAwakeFor(minutes: $0) })
        ) {
          ForEach(AutomationRule.durations, id: \.self) { value in
            Text(tr("\(value) 分钟")).tag(value)
          }
        }
      case .rest(let choice):
        Picker(tr("番茄钟"), selection: Binding(get: { choice }, set: { rule.action = .rest($0) })) {
          ForEach([AutomationRule.Rest.startPause, .reset, .skip], id: \.self) { item in
            Text(item.title).tag(item)
          }
        }
      case .activateHosts(let id):
        Picker(
          tr("切换 Hosts 环境"),
          selection: Binding(get: { id }, set: { rule.action = .activateHosts($0) })
        ) {
          if !model.hosts.profiles.contains(where: { $0.id == id }) { Text(tr("选择")).tag(id) }
          ForEach(model.hosts.profiles) { profile in Text(profile.name).tag(profile.id) }
        }
        .disabled(!model.settings.hostsEnabled)
        Text(tr("需启用 Hosts，且目标必须是下一个可切换的环境。")).foregroundStyle(.secondary)
      case .openPage(let route):
        Picker(tr("页面"), selection: Binding(get: { route }, set: { rule.action = .openPage($0) })) {
          ForEach(AppDeepLink.pages.keys.sorted(), id: \.self) { path in
            Text(AppDeepLink.pages[path]?.headerTitle ?? path).tag(path)
          }
        }
      case .setMenuBarLayout(let layout):
        Picker(
          tr("菜单栏布局"),
          selection: Binding(get: { layout }, set: { rule.action = .setMenuBarLayout($0) })
        ) {
          ForEach(MenuBarLayout.allCases) { item in Text(item.title).tag(item) }
        }
      case .notify(let title, let body):
        TextField(
          tr("通知标题"),
          text: Binding(get: { title }, set: { rule.action = .notify(title: $0, body: body) }))
        TextField(
          tr("通知正文"),
          text: Binding(get: { body }, set: { rule.action = .notify(title: title, body: $0) }))
        Text(tr("标题最多 60 字，正文最多 200 字。请勿填写敏感信息。")).foregroundStyle(.secondary)
        if model.alerts.authorization == .denied {
          Button(tr("通知")) { model.alerts.openNotificationSettings() }
        }
      case .setKeepAwake: EmptyView()
      }
    }
  }

  private var actionTitle: String {
    switch rule.action {
    case .setKeepAwake(let active): active ? tr("开启防休眠") : tr("停止防休眠")
    case .keepAwakeFor: tr("限时防休眠")
    case .rest: tr("番茄钟")
    case .activateHosts: tr("切换 Hosts 环境")
    case .openPage: tr("打开页面")
    case .setMenuBarLayout: tr("菜单栏布局")
    case .notify: tr("发送通知")
    }
  }
}
