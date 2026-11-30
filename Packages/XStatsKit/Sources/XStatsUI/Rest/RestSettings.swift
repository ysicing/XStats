// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI
import UniformTypeIdentifiers

/// 保留现有偏好与备份值；界面统一呈现为“休息后自动开始下一轮”。
public enum RestRunMode: String, CaseIterable, Identifiable, Sendable {
  case single, cycle, workday
  public var id: String { rawValue }
}

enum RestPrimaryAction: CaseIterable, Hashable {
  case startFocus, startNextRound, pause, resume

  var title: String {
    switch self {
    case .startFocus: tr("开始专注")
    case .startNextRound: tr("开始下一轮")
    case .pause: tr("暂停")
    case .resume: tr("继续")
    }
  }
}

public enum RestHUDStyle: String, CaseIterable, Identifiable, Sendable {
  // hourglass 保留为已保存偏好的标识，界面改为更清晰的时间与进度条。
  case countdown, ring, hourglass

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .countdown: tr("数字倒计时")
    case .ring: tr("进度圆环")
    case .hourglass: tr("进度条")
    }
  }

  var symbol: String {
    switch self {
    case .countdown: "numbersign"
    case .ring: "circle.dotted.circle"
    case .hourglass: "rectangle.bottomthird.inset.filled"
    }
  }

}

/// 与菜单栏日历一致：功能页只保留模块开关，详细选项由独立弹出层承载。
struct RestOptionsButton: View {
  @Environment(AppModel.self) private var model
  @State private var shortcutBlocker = UUID()
  @State private var isPresented = false

  var body: some View {
    Button(tr("设置")) { isPresented = true }
      .buttonStyle(DSButtonStyle(kind: .secondary))
      .popover(isPresented: $isPresented, arrowEdge: .top) {
        RestOptionsPopover()
      }
      .onChange(of: isPresented) { _, presented in
        if presented {
          model.timerShortcutBlockers.insert(shortcutBlocker)
        } else {
          model.timerShortcutBlockers.remove(shortcutBlocker)
        }
      }
      .onDisappear { model.timerShortcutBlockers.remove(shortcutBlocker) }
  }
}

struct RestOptionsPopover: View {
  var forBreaks = false
  var beforeStartExercise: () -> Void = {}
  @Environment(\.dismiss) private var dismiss
  @Environment(\.isSnapshot) private var isSnapshot

  var body: some View {
    ScrollView {
      RestOptionsContent(forBreaks: forBreaks) {
        dismiss()
        beforeStartExercise()
      }
      .padding(DS.Space.s4)
    }
    .frame(width: min(480, max(1, (NSScreen.main?.visibleFrame.width ?? 512) - 32)))
    .frame(
      height: isSnapshot
        ? nil
        : min(forBreaks ? 460 : 470, max(300, (NSScreen.main?.visibleFrame.height ?? 800) - 120))
    )
    .fixedSize(horizontal: false, vertical: isSnapshot)
    .background(DS.Palette.background)
    .appLanguageEnvironment()
  }
}

struct RestOptionsContent: View {
  var forBreaks: Bool
  var beforeStartExercise: () -> Void = {}
  @Environment(AppModel.self) private var model
  @State private var soundPreviewFailed = false
  @State private var selectsAudio = false
  @State private var importsAudio = false
  @State private var audioImportError: String?
  @State private var importTask: Task<Void, Never>?
  private let audioStore = RestCustomAudioStore()

  var body: some View {
    @Bindable var settings = model.settings

    VStack(alignment: .leading, spacing: DS.Space.s4) {
      if forBreaks {
        WellnessPreferencesSettings(beforeStartExercise: beforeStartExercise)
      }
      SettingsGroup(caption: tr(forBreaks ? "休息设置" : "番茄钟")) {
        if !forBreaks {
          GroupRow(showsDivider: false) {
            SettingRow(title: tr("专注时长")) {
              Picker(tr("专注时长"), selection: $settings.restWorkMinutes) {
                ForEach(AppSettings.restWorkOptions, id: \.self) { minutes in
                  Text(tr("\(minutes) 分钟")).tag(minutes)
                }
              }
              .labelsHidden()
              .pickerStyle(.menu)
              .controlSize(.small)
              .fixedSize()
              .frame(width: 160, alignment: .trailing)
            }
          }
          GroupRow {
            SettingRow(title: tr("轮间休息"), subtitle: tr("每轮专注结束后的休息。")) {
              Picker(tr("轮间休息"), selection: $settings.restBreakMinutes) {
                ForEach(AppSettings.restBreakOptions, id: \.self) { minutes in
                  Text(tr("\(minutes) 分钟")).tag(minutes)
                }
              }
              .labelsHidden()
              .pickerStyle(.menu)
              .controlSize(.small)
              .fixedSize()
              .frame(width: 160, alignment: .trailing)
            }
          }
          GroupRow {
            SettingRow(title: tr("长休息")) {
              Picker(tr("长休息"), selection: $settings.restLongBreakMinutes) {
                ForEach(AppSettings.restLongBreakOptions, id: \.self) { minutes in
                  Text(tr("\(minutes) 分钟")).tag(minutes)
                }
              }
              .labelsHidden()
              .pickerStyle(.menu)
              .controlSize(.small)
              .fixedSize()
              .frame(width: 160, alignment: .trailing)
            }
          }
          GroupRow {
            SettingRow(title: tr("长休息间隔")) {
              Picker(tr("长休息间隔"), selection: $settings.timerPreferences.longBreakInterval) {
                ForEach(1...12, id: \.self) { rounds in
                  Text(tr("每 \(WellnessFormat.number(rounds)) 轮")).tag(rounds)
                }
              }.labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
            }
          }
          GroupRow {
            SettingRow(title: tr("目标轮数"), subtitle: tr("完成目标后的休息结束时停止自动循环。")) {
              Picker(tr("目标轮数"), selection: $settings.timerPreferences.targetRounds) {
                Text(tr("不限")).tag(0)
                ForEach(1...24, id: \.self) { rounds in
                  Text(WellnessFormat.number(rounds)).tag(rounds)
                }
              }.labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
            }
          }
          GroupRow {
            SettingRow(title: tr("休息后自动开始下一轮"), subtitle: tr("关闭时，休息结束后由你开始下一轮。")) {
              DSToggle(isOn: $settings.restAutomaticallyStartsNextRound, label: tr("休息后自动开始下一轮"))
            }
          }
        }
        if forBreaks {
          GroupRow(showsDivider: false) {
            SettingRow(title: tr("休息时关闭显示器"), subtitle: tr("唤亮屏幕后休息继续，结束时不会主动点亮屏幕。")) {
              DSToggle(
                isOn: $settings.timerPreferences.sleepDisplayDuringBreak, label: tr("休息时关闭显示器"))
            }
          }
          GroupRow {
            SettingRow(title: tr("休息声音"), subtitle: tr("试听 5 秒后自动停止")) {
              HStack(spacing: DS.Space.s2) {
                if settings.restSound != .off
                  && (settings.restSound != .custom || settings.restCustomAudio != nil)
                {
                  Button {
                    if model.rest.isPreviewingSound {
                      model.rest.stopSoundPreview()
                    } else {
                      soundPreviewFailed = !model.rest.startSoundPreview()
                    }
                  } label: {
                    Image(systemName: model.rest.isPreviewingSound ? "stop.fill" : "play.fill")
                      .font(.system(size: 11, weight: .semibold))
                      .frame(width: 24, height: 24)
                      .contentShape(Rectangle())
                  }
                  .buttonStyle(.borderless)
                  .controlSize(.small)
                  .accessibilityLabel(tr(model.rest.isPreviewingSound ? "停止试听" : "试听"))
                  .help(tr(model.rest.isPreviewingSound ? "停止试听" : "试听"))
                  .disabled(!model.rest.canPreviewSound)
                }
                Picker(tr("休息声音"), selection: $settings.restSound) {
                  ForEach(RestSound.allCases) { sound in
                    Text(sound.title).tag(sound)
                  }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
              }
              .frame(width: 160, alignment: .trailing)
            }
          }
          if settings.restSound == .custom {
            GroupRow {
              SettingRow(
                title: tr("音频文件"),
                subtitle: settings.restCustomAudio?.displayName ?? tr("选择本地音频，休息时循环播放。")
              ) {
                Button(
                  tr(importsAudio ? "正在导入…" : settings.restCustomAudio == nil ? "选择文件…" : "更换文件…")
                ) {
                  model.rest.stopSoundPreview()
                  selectsAudio = true
                }
                .controlSize(.small).disabled(importsAudio)
              }
            }
          }
          GroupRow {
            SettingRow(title: tr("迷你 HUD 样式")) {
              Picker(tr("迷你 HUD 样式"), selection: $settings.restHUDStyle) {
                ForEach(RestHUDStyle.allCases) { style in
                  Text(style.title).tag(style)
                }
              }
              .labelsHidden()
              .pickerStyle(.menu)
              .controlSize(.small)
              .fixedSize()
              .frame(width: 160, alignment: .trailing)
            }
          }
        }
      }
    }
    .onChange(of: model.settings.restSound) { model.rest.stopSoundPreview() }
    .onDisappear {
      model.rest.stopSoundPreview()
      importTask?.cancel()
    }
    .fileImporter(isPresented: $selectsAudio, allowedContentTypes: [.audio]) { result in
      guard case .success(let url) = result else { return }
      importsAudio = true
      importTask?.cancel()
      importTask = Task {
        defer {
          importsAudio = false
          importTask = nil
        }
        do {
          let audio = try await audioStore.importAudio(from: url)
          // 离开设置或在导入期间改选其他声音时，不发布过期的选择。
          guard !Task.isCancelled, settings.restSound == .custom else {
            try? await audioStore.remove(audio)
            return
          }
          let previous = settings.restCustomAudio
          settings.restCustomAudio = audio
          settings.restSound = .custom
          model.rest.syncSound()
          // 先发布可用的新副本再清理上一份，不影响取消或失败时继续使用原音频。
          if let previous { try? await audioStore.remove(previous) }
        } catch is CancellationError {
          // 离开设置取消导入，原有选项和文件保持有效。
        } catch RestCustomAudioStore.Failure.tooLarge {
          audioImportError = tr("请选择不超过 50 MB 的音频文件。")
        } catch {
          audioImportError = tr("无法读取该音频，请选择 MP3、M4A、WAV 或 AIFF 文件。")
        }
      }
    }
    .alert(
      tr("无法导入音频"),
      isPresented: Binding(
        get: { audioImportError != nil }, set: { if !$0 { audioImportError = nil } })
    ) {
      Button(tr("完成"), role: .cancel) {}
    } message: {
      Text(audioImportError ?? "")
    }
    .alert(tr("无法播放声音"), isPresented: $soundPreviewFailed) {
      Button(tr("完成"), role: .cancel) {}
    } message: {
      Text(tr("请检查音频输出设备后重试。"))
    }
  }
}

struct WellnessPreferencesSettings: View {
  @Environment(AppModel.self) private var model
  var beforeStartExercise: () -> Void = {}

  var body: some View {
    @Bindable var settings = model.settings
    SettingsGroup(caption: tr("休息提醒")) {
      ForEach(HealthReminderKind.allCases.filter { $0 != .pelvic }, id: \.self) { kind in
        GroupRow(showsDivider: kind != .rest) { reminderRow(kind) }
      }
      GroupRow {
        SettingRow(title: tr("护眼休息时长")) {
          Picker(tr("护眼休息时长"), selection: $settings.wellnessPreferences.breakSeconds) {
            ForEach(WellnessPreferences.breakDurations, id: \.self) { seconds in
              Text(WellnessFormat.duration(Double(seconds))).tag(seconds)
            }
          }
          .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }
      }
    }
    SettingsGroup(caption: tr("可选练习")) {
      GroupRow(showsDivider: false) { reminderRow(.pelvic) }
    }
    SettingsGroup(caption: tr("提醒方式")) {
      GroupRow {
        SettingRow(title: tr("显示方式")) {
          Picker(tr("显示方式"), selection: $settings.wellnessPreferences.reminderDisplay) {
            ForEach(WellnessReminderDisplay.allCases, id: \.self) { display in
              Text(display.title).tag(display)
            }
          }
          .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }
      }
      GroupRow {
        SettingRow(title: tr("自动开始休息")) {
          Toggle(tr("自动开始休息"), isOn: $settings.wellnessPreferences.autoStartBreak)
            .labelsHidden().toggleStyle(.switch)
        }
      }
      GroupRow {
        SettingRow(title: tr("菜单栏显示休息进度")) {
          Toggle(tr("菜单栏显示休息进度"), isOn: $settings.wellnessPreferences.menuProgressEnabled)
            .labelsHidden().toggleStyle(.switch)
        }
      }
      GroupRow {
        SettingRow(title: tr("手绘陪伴")) {
          Toggle(tr("手绘陪伴"), isOn: $settings.wellnessPreferences.companionEnabled)
            .labelsHidden().toggleStyle(.switch)
        }
      }
      if settings.wellnessPreferences.companionEnabled {
        GroupRow {
          SettingRow(title: tr("入场动作")) {
            Picker(tr("入场动作"), selection: $settings.wellnessPreferences.entranceMotion) {
              ForEach(WellnessEntranceMotion.allCases, id: \.self) { motion in
                Text(motion.title).tag(motion)
              }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
          }
        }
        GroupRow {
          SettingRow(title: tr("眨眼动作")) {
            Picker(tr("眨眼动作"), selection: $settings.wellnessPreferences.blinkMotion) {
              ForEach(WellnessBlinkMotion.allCases, id: \.self) { motion in
                Text(motion.title).tag(motion)
              }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
          }
        }
      }
      GroupRow {
        SettingRow(title: tr("休息背景")) {
          Picker(tr("休息背景"), selection: $settings.wellnessPreferences.background) {
            ForEach(WellnessBackground.allCases, id: \.self) { background in
              Text(background.title).tag(background)
            }
          }
          .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }
      }
      GroupRow {
        SettingRow(title: tr("预览提醒")) {
          Menu(tr("预览")) {
            ForEach(HealthReminderKind.allCases, id: \.self) { kind in
              Button {
                NotificationCenter.default.post(name: .restReminderPreview, object: kind)
              } label: {
                Label(kind.title, systemImage: kind.symbol)
              }
            }
          }
          .menuStyle(.borderlessButton).controlSize(.small)
        }
      }
    }
    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("全屏时暂停提醒")) {
          Toggle(tr("全屏时暂停提醒"), isOn: $settings.wellnessPreferences.pauseForFullScreen)
            .labelsHidden().toggleStyle(.switch)
        }
      }
      WellnessExcludedAppsSettings(settings: settings)
    }
  }

  private func reminderRow(_ kind: HealthReminderKind) -> some View {
    let settings = model.settings
    let isEnabled = Binding(
      get: { settings.wellnessPreferences.isEnabled(kind) },
      set: { settings.wellnessPreferences.setEnabled($0, for: kind) }
    )
    let interval = Binding(
      get: { settings.wellnessPreferences.intervalMinutes(for: kind) },
      set: { settings.wellnessPreferences.setIntervalMinutes($0, for: kind) }
    )
    let choices =
      kind == .rest
      ? WellnessPreferences.breakIntervals : [5, 10, 15, 20, 30, 40, 45, 60, 90, 120]
    return SettingRow(title: kind.title, icon: kind.symbol) {
      HStack(spacing: DS.Space.s2) {
        if kind == .pelvic {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.s2) {
              startExerciseButton
              intervalPicker(interval, choices: choices, enabled: isEnabled.wrappedValue)
            }.fixedSize()
            VStack(alignment: .trailing, spacing: DS.Space.s1) {
              startExerciseButton
              intervalPicker(interval, choices: choices, enabled: isEnabled.wrappedValue)
            }
          }
        } else {
          intervalPicker(interval, choices: choices, enabled: isEnabled.wrappedValue)
        }
        Toggle(kind.title, isOn: isEnabled)
          .labelsHidden().toggleStyle(.switch)
      }
    }
  }

  @ViewBuilder private func intervalPicker(_ interval: Binding<Int>, choices: [Int], enabled: Bool)
    -> some View
  {
    if enabled {
      Picker(tr("提醒间隔"), selection: interval) {
        ForEach(Set(choices + [interval.wrappedValue]).sorted(), id: \.self) { minutes in
          Text(WellnessFormat.duration(Double(minutes) * 60)).tag(minutes)
        }
      }
      .labelsHidden().pickerStyle(.menu).controlSize(.small)
    }
  }

  private var startExerciseButton: some View {
    Button(tr("开始跟练")) {
      beforeStartExercise()
      model.wellness.startBreak(.pelvic)
    }
    .controlSize(.small)
    .disabled(
      !model.settings.restEnabled || model.wellness.isEyeRestActive || model.wellness.isSystemPaused
    )
  }
}

private struct WellnessExcludedAppsSettings: View {
  let settings: AppSettings

  var body: some View {
    GroupRow {
      SettingRow(title: tr("排除应用")) {
        Button(action: chooseApplications) {
          Label(tr("添加应用…"), systemImage: "plus")
        }
        .controlSize(.small)
      }
    }
    ForEach(Set(settings.wellnessPreferences.excludedBundleIDs).sorted(), id: \.self) {
      identifier in
      GroupRow {
        let name =
          NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
          .map { FileManager.default.displayName(atPath: $0.path) } ?? identifier
        HStack(spacing: DS.Space.s2) {
          Text(name).dsFont(.sm).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .help(identifier)
          Spacer(minLength: 0)
          Button {
            settings.wellnessPreferences.excludedBundleIDs.removeAll { $0 == identifier }
          } label: {
            Label(tr("从排除列表移除 \(name)"), systemImage: "minus.circle")
              .labelStyle(.iconOnly)
          }
          .buttonStyle(.borderless).controlSize(.small)
        }
      }
    }
  }

  private func chooseApplications() {
    let picker = NSOpenPanel()
    picker.title = tr("排除应用")
    picker.allowedContentTypes = [.applicationBundle]
    picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    picker.canChooseDirectories = false
    picker.allowsMultipleSelection = true
    picker.begin { [settings] response in
      guard response == .OK else { return }
      let identifiers = picker.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
      var excluded = settings.wellnessPreferences.excludedBundleIDs
      for identifier in identifiers where !excluded.contains(identifier) {
        excluded.append(identifier)
      }
      if excluded != settings.wellnessPreferences.excludedBundleIDs {
        settings.wellnessPreferences.excludedBundleIDs = excluded
      }
      if identifiers.count != picker.urls.count {
        let alert = NSAlert()
        alert.messageText = tr("无法读取所选应用")
        alert.addButton(withTitle: tr("完成"))
        alert.runModal()
      }
    }
  }
}
