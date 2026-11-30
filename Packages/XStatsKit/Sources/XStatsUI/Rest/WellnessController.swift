// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Localization
import Observation

/// 协调健康提醒、番茄阶段与手动休息；只有开始休息才暂停专注。
@MainActor @Observable final class WellnessController {
  private static let manualPauseDuration: TimeInterval = 30 * 60

  var displaySleepFailed = false
  private(set) var breakKind: ManualBreakKind = .eye
  private(set) var screenBreakPresentation: WellnessScreenBreakPresentation?
  var onSleepDisplay: (() -> Void)?
  var pausesFocus: Bool { rest.isRunning && rest.phase == .work }
  private(set) var pending: Set<HealthReminderKind> = []
  private(set) var isEyeRestActive = false
  private(set) var eyeRestSecondsRemaining: TimeInterval = 0
  /// 开始护眼休息时的实际时长；番茄休息中可能缩短，不随偏好或历史清空改变。
  private(set) var eyeRestDuration: TimeInterval = 0
  var pelvicStep: PelvicExercise.Step? {
    guard isEyeRestActive, breakKind == .pelvic else { return nil }
    return PelvicExercise.step(remaining: eyeRestSecondsRemaining)
  }
  var pelvicPhase: PelvicExercise.Phase? { pelvicStep?.phase }
  private(set) var canContinueFocus = false
  private(set) var summary = WellnessSummary.make(activities: [], at: Date())
  private(set) var storageError: String?
  private(set) var nextReminderKind: HealthReminderKind?
  private(set) var nextReminderAt: Date?
  private(set) var menuProgressQuarter: Int?
  @ObservationIgnored private var menuProgressVisible = false
  private(set) var nextWake: TimeInterval?
  var isManuallyPaused: Bool { manualPauseDeadline != nil }
  var remindersPaused: Bool { isManuallyPaused || contextPaused || systemPaused }
  var manualReminderResumeAt: Date? {
    guard !contextPaused, !systemPaused, let deadline = manualPauseDeadline,
      settings.wellnessEnabled,
      HealthReminderKind.allCases.contains(where: settings.wellnessPreferences.isEnabled)
    else { return nil }
    let remaining = deadline - clock()
    return remaining > 0 ? date().addingTimeInterval(remaining) : nil
  }
  var onReminder: ((Set<HealthReminderKind>) -> Void)?
  var onDismissReminder: (() -> Void)?
  var onStateChange: (() -> Void)?

  let settings: AppSettings
  private let rest: RestController
  private let store: WellnessActivityStore
  private let clock: () -> TimeInterval
  private let date: () -> Date
  private let schedulesTimers: Bool
  @ObservationIgnored private var schedule = HealthReminderSchedule()
  @ObservationIgnored private var deadlineTimer: Timer?
  @ObservationIgnored private var displayTimer: Timer?
  @ObservationIgnored private var scheduledWake: TimeInterval?
  @ObservationIgnored private var storageTask: Task<Void, Never>?
  @ObservationIgnored private var pendingStorage = 0
  @ObservationIgnored private var pageVisible = false
  @ObservationIgnored private var summaryDay = Calendar.current.startOfDay(for: Date())
  private var manualPauseDeadline: TimeInterval?
  private var contextPaused = false
  private var systemPaused = false
  @ObservationIgnored private var isReconciling = false
  @ObservationIgnored private var wasPomodoroRest = false
  @ObservationIgnored private var restDeadline: TimeInterval?
  @ObservationIgnored private var nextRotatingBackground: WellnessBackground = .mountain
  @ObservationIgnored private var nextPromptIndex: [ManualBreakKind: Int] = [:]
  @ObservationIgnored private var activeReminderKinds: Set<HealthReminderKind> = []
  @ObservationIgnored private var eyeRestSegmentStart: TimeInterval?
  @ObservationIgnored private var eyeRestSegmentDate: Date?
  @ObservationIgnored private var embeddedInRest = false
  @ObservationIgnored private var preview = false

  init(
    rest: RestController, settings: AppSettings, store: WellnessActivityStore,
    clock: @escaping () -> TimeInterval = { Double(RestClock.now()) / 1e9 },
    date: @escaping () -> Date = Date.init, schedulesTimers: Bool = true
  ) {
    self.rest = rest
    self.settings = settings
    self.store = store
    self.clock = clock
    self.date = date
    self.schedulesTimers = schedulesTimers
    rest.onActivity = { [weak self] activity in self?.recordPomodoro(activity) }
    rest.onSessionChange = { [weak self] in self?.pomodoroChanged() }
    rest.onFocusCompletionUndo = { [weak self] in
      guard let self else { return }
      let today = Calendar.current.startOfDay(for: self.date())
      self.mutateStore { try await $0.revokeLatestFocusCompletion(since: today) }
    }
  }

  var requiresTerminationPreparation: Bool {
    isEyeRestActive || rest.isRunning || pendingStorage > 0
  }
  var hasDisplayTimer: Bool { displayTimer != nil }
  var hasDeadlineTimer: Bool { deadlineTimer != nil }
  var isSystemPaused: Bool { systemPaused }

  var screenBreakElapsed: TimeInterval? {
    guard screenBreakPresentation != nil, !systemPaused, let restDeadline else { return nil }
    let remaining = restDeadline - clock()
    guard remaining > 0 else { return nil }
    return max(0, eyeRestDuration - remaining)
  }

  private var focusBreakAt: TimeInterval? {
    rest.isRunning && rest.phase == .work ? rest.deadline.map { Double($0) / 1e9 } : nil
  }
  private var pomodoroRestRemaining: TimeInterval {
    rest.deadline.map { max(0, Double($0) / 1e9 - clock()) } ?? 0
  }
  private var pomodoroRestIsRunning: Bool { rest.phase.isResting && rest.isRunning }
  var standsDuringPomodoroRest: Bool { pomodoroRestIsRunning && pending.contains(.stand) }

  func sync() {
    guard !preview else { return }
    let previousPending = schedule.pending
    let now = clock()
    settleManualPause(at: now)
    schedule.configure(
      preferences: settings.wellnessPreferences, enabled: settings.wellnessEnabled, at: now)
    if !settings.wellnessEnabled {
      let wasPaused = remindersPaused
      manualPauseDeadline = nil
      updateReminderPause(wasPaused: wasPaused, at: now)
      onDismissReminder?()
      finishEyeRest(completed: false)
      canContinueFocus = false
    } else if previousPending != schedule.pending && !pomodoroRestIsRunning {
      schedule.requeuePending(at: now)
      onDismissReminder?()
    }
    refresh()
  }

  func setPageVisible(_ visible: Bool) {
    guard pageVisible != visible else { return }
    pageVisible = visible
    if visible { reloadSummary() }
    refresh()
  }

  func setMenuProgressVisible(_ visible: Bool) {
    guard visible != menuProgressVisible else { return }
    menuProgressVisible = visible
    publishSchedule()
  }

  func refresh() {
    guard !preview, !isReconciling else { return }
    settleManualPause(at: clock())
    guard settings.wellnessEnabled && !systemPaused else {
      // 息屏仍可用单次截止唤醒完成休息；系统睡眠期间不唤醒电脑，恢复后补结算。
      if settings.wellnessEnabled, let restDeadline, clock() >= restDeadline {
        finishEyeRest(completed: true)
      }
      publishSchedule()
      return
    }
    // 健康和番茄截止点可能同一轮到达，先让原计时器结算，避免重复提醒。
    if let deadline = rest.deadline, Double(deadline) / 1e9 <= clock() { rest.sync() }
    let now = clock()
    if let restDeadline, now >= restDeadline { finishEyeRest(completed: true) }
    let replacesPending = !schedule.pending.isEmpty
    let due: Set<HealthReminderKind>
    if remindersPaused || pomodoroRestIsRunning || isEyeRestActive {
      due = []
    } else {
      due = schedule.due(at: now, focusBreakAt: focusBreakAt)
    }
    eyeRestSecondsRemaining = restDeadline.map { max(0, $0 - now) } ?? 0
    if replacesPending && !due.isEmpty { onDismissReminder?() }
    publishSchedule()
    if !due.isEmpty && due == schedule.pending { onReminder?(due) }
  }

  func acceptReminder(_ kinds: Set<HealthReminderKind>) {
    guard settings.wellnessEnabled, !remindersPaused, !preview else { return }
    let accepted = kinds.intersection(schedule.pending)
    guard !accepted.isEmpty else { return }
    if accepted.contains(where: \.isScreenBreak) {
      let screenBreaks = schedule.pending.filter(\.isScreenBreak)
      startBreak(screenBreaks.contains(.stand) ? .stand : .eye, reminders: screenBreaks)
    } else if accepted.contains(.pelvic) {
      startBreak(.pelvic, reminders: [.pelvic])
    } else {
      let now = clock()
      for kind in accepted { schedule.acknowledge(kind, at: now) }
      onDismissReminder?()
      refresh()
    }
  }

  func expireReminder(_ kinds: Set<HealthReminderKind>) {
    guard !preview, !kinds.isEmpty, schedule.pending == kinds else { return }
    // 被动收起不算完成，也不覆盖轻提醒已经排好的下一轮。
    schedule.closePending(at: clock())
    publishSchedule()
  }

  func postpone(_ kind: HealthReminderKind) {
    guard settings.wellnessEnabled, !remindersPaused, !preview, schedule.pending.contains(kind)
    else {
      return
    }
    let kinds = kind.isScreenBreak ? schedule.pending.filter(\.isScreenBreak) : [kind]
    let now = clock()
    for kind in kinds { schedule.postpone(kind, at: now) }
    onDismissReminder?()
    refresh()
  }

  // 保留原护眼动作的调用契约，短休和长休使用显式类型。
  func startShortRest() { startBreak(.eye) }

  func startBreak(_ kind: ManualBreakKind) {
    switch kind {
    case .eye where schedule.pending.contains(.rest) && schedule.pending.contains(.stand):
      startBreak(.stand, reminders: [.rest, .stand])
    case .eye, .short, .long:
      startBreak(kind, reminders: [.rest])
    case .stand:
      startBreak(kind, reminders: [.stand])
    case .pelvic:
      startBreak(kind, reminders: [.pelvic])
    }
  }

  private func startBreak(_ kind: ManualBreakKind, reminders: Set<HealthReminderKind>) {
    guard settings.wellnessEnabled, !isEyeRestActive, !systemPaused, !preview, !isReconciling else {
      return
    }
    let now = clock()
    activeReminderKinds = schedule.pending.intersection(reminders)
    for reminder in activeReminderKinds { schedule.acknowledge(reminder, at: now) }
    schedule.closePending(at: now)

    var duration = kind.duration(settings: settings)
    if kind == .stand && reminders.contains(.rest) {
      duration = max(duration, ManualBreakKind.eye.duration(settings: settings))
    }
    pauseFocusForExercise()
    if pomodoroRestIsRunning
      && kind != .eye && (kind != .stand || pomodoroRestRemaining < duration)
    {
      // 手动休息不推进或重置番茄阶段，暂停已有休息以免重复累计。
      isReconciling = true
      rest.setRunning(false)
      isReconciling = false
      wasPomodoroRest = pomodoroRestIsRunning
    }
    breakKind = kind
    embeddedInRest = pomodoroRestIsRunning
    eyeRestDuration = embeddedInRest ? min(duration, pomodoroRestRemaining) : duration
    let started = clock()
    restDeadline = started + eyeRestDuration
    eyeRestSegmentStart = started
    eyeRestSegmentDate = date()
    screenBreakPresentation = selectScreenBreakPresentation(for: kind, advanceCycle: true)
    isEyeRestActive = true
    onDismissReminder?()
    refresh()
    if kind != .pelvic && settings.timerPreferences.sleepDisplayDuringBreak { onSleepDisplay?() }
  }

  func finishEyeRest(completed: Bool) {
    guard isEyeRestActive else { return }
    recordEyeRestSegment(completed: completed)
    let now = clock()
    var reminders = activeReminderKinds
    if completed {
      switch breakKind {
      case .eye, .short, .long: reminders.insert(.rest)
      case .stand: reminders.insert(.stand)
      case .pelvic: reminders.insert(.pelvic)
      }
      for kind in reminders { schedule.acknowledge(kind, at: now) }
    } else {
      for kind in reminders { schedule.postpone(kind, at: now) }
    }
    activeReminderKinds.removeAll()
    if breakKind != .pelvic { schedule.skipDueBlink(at: now) }
    restDeadline = nil
    screenBreakPresentation = nil
    isEyeRestActive = false
    eyeRestSecondsRemaining = 0
    eyeRestDuration = 0
    embeddedInRest = false
    publishSchedule()
  }

  private func selectScreenBreakPresentation(for kind: ManualBreakKind, advanceCycle: Bool)
    -> WellnessScreenBreakPresentation?
  {
    let prompts: [WellnessScreenBreakPresentation.Prompt]
    switch kind {
    case .eye: prompts = WellnessScreenBreakPresentation.Prompt.eye
    case .stand: prompts = WellnessScreenBreakPresentation.Prompt.stand
    case .short, .long, .pelvic: return nil
    }
    let index = nextPromptIndex[kind, default: 0]
    let preference = settings.wellnessPreferences.background
    let background = preference == .rotation ? nextRotatingBackground : preference
    if advanceCycle {
      nextPromptIndex[kind] = (index + 1) % prompts.count
      if preference == .rotation {
        nextRotatingBackground = background == .mountain ? .ocean : .mountain
      }
    }
    return WellnessScreenBreakPresentation(background: background, prompt: prompts[index])
  }

  func continueFocus() {
    guard canContinueFocus, !isEyeRestActive, settings.restEnabled else { return }
    rest.setRunning(true)
    // 计时互斥确认被取消时仍可恢复原专注，不能提前隐藏入口。
    if rest.isRunning { canContinueFocus = false }
  }

  func pauseReminders() {
    guard settings.wellnessEnabled, !preview else { return }
    let now = clock()
    settleManualPause(at: now)
    guard !isManuallyPaused else { return }
    let wasPaused = remindersPaused
    manualPauseDeadline = now + Self.manualPauseDuration
    updateReminderPause(wasPaused: wasPaused, at: now)
    refresh()
  }

  func resumeReminders() {
    guard isManuallyPaused else { return }
    manualPauseDeadline = nil
    updateReminderPause(wasPaused: true, at: clock())
    refresh()
  }

  func setContextPaused(_ paused: Bool) {
    guard contextPaused != paused else { return }
    let now = clock()
    settleManualPause(at: now)
    let wasPaused = remindersPaused
    contextPaused = paused
    updateReminderPause(wasPaused: wasPaused, at: now)
    refresh()
  }

  func resetAfterIdle() {
    guard !preview else { return }
    schedule.reset(at: clock())
    onDismissReminder?()
    refresh()
  }

  func suspend(preservingRest: Bool = false) {
    guard !systemPaused else {
      if !preservingRest { finishEyeRest(completed: false) }
      return
    }
    let wasPaused = remindersPaused
    systemPaused = true
    updateReminderPause(wasPaused: wasPaused, at: clock())
    if preservingRest && isEyeRestActive && embeddedInRest {
      // 番茄活动将在休眠处理时截断；之后的主动休息由自己的截止点结算。
      detachBreakFromPomodoro()
      rest.setRunning(false)
    }
    if !preservingRest { finishEyeRest(completed: false) }
    publishSchedule()
  }

  func resume() {
    guard systemPaused else { return }
    let now = clock()
    // 锁屏中到期时，从解锁时起恢复其他提醒的剩余时间。
    if let deadline = manualPauseDeadline, deadline <= now { manualPauseDeadline = nil }
    systemPaused = false
    updateReminderPause(wasPaused: true, at: now)
    sync()
  }

  private func settleManualPause(at now: TimeInterval) {
    guard !systemPaused, let deadline = manualPauseDeadline, deadline <= now else { return }
    manualPauseDeadline = nil
    updateReminderPause(wasPaused: true, at: deadline)
  }

  private func updateReminderPause(wasPaused: Bool, at now: TimeInterval) {
    guard wasPaused != remindersPaused else { return }
    if remindersPaused {
      schedule.suspend(at: now)
      onDismissReminder?()
    } else {
      schedule.resume(at: now)
    }
  }

  func clearHistory() {
    rest.restartActivityTracking()
    if eyeRestSegmentStart != nil {
      eyeRestSegmentStart = clock()
      eyeRestSegmentDate = date()
    }
    mutateStore { try await $0.clear() }
  }

  func reloadSummary() {
    summaryDay = Calendar.current.startOfDay(for: date())
    mutateStore { _ in }
  }
  func flush() async { await storageTask?.value }

  func prepareForTermination() async {
    suspend()
    await flush()
  }

  private func pauseFocusForExercise() {
    if rest.isRunning && rest.phase == .work {
      isReconciling = true
      rest.setRunning(false)
      isReconciling = false
      canContinueFocus = true
    }
  }

  private func pomodoroChanged() {
    guard !preview, !isReconciling, !systemPaused else { return }
    isReconciling = true
    let resting = pomodoroRestIsRunning
    if resting && !wasPomodoroRest {
      _ = schedule.mergeForBreak(at: clock())
      onDismissReminder?()
    }
    if embeddedInRest && !settings.restEnabled {
      detachBreakFromPomodoro()
    }
    if isEyeRestActive
      && ((embeddedInRest && !resting)
        || (!embeddedInRest && rest.isRunning && rest.phase == .work))
    {
      let completed = restDeadline.map { clock() >= $0 } ?? false
      finishEyeRest(completed: completed)
    }
    if wasPomodoroRest && !resting {
      let now = clock()
      for kind in schedule.pending where kind.isScreenBreak { schedule.postpone(kind, at: now) }
      schedule.skipDueBlink(at: now)
    }
    wasPomodoroRest = resting
    if rest.isRunning || rest.phase != .work || !rest.canEndSession
      || (settings.restMode == .workday && !rest.isWorkdayActive)
    {
      canContinueFocus = false
    }
    isReconciling = false
    refresh()
  }

  private func detachBreakFromPomodoro() {
    embeddedInRest = false
    eyeRestSegmentStart = clock()
    eyeRestSegmentDate = date()
  }

  private func recordPomodoro(_ activity: WellnessActivity) {
    record(activity)
    guard activity.kind == .rest else { return }
    if activity.duration >= Double(settings.wellnessPreferences.normalized.breakSeconds) {
      schedule.acknowledge(.rest, at: clock())
    }
    if activity.duration >= ManualBreakKind.standDuration
      && schedule.isDueOrPending(.stand, at: clock())
    {
      schedule.acknowledge(.stand, at: clock())
    }
  }

  private func recordEyeRestSegment(completed: Bool) {
    guard let started = eyeRestSegmentStart, let date = eyeRestSegmentDate, isEyeRestActive else {
      return
    }
    let duration = max(0, min(clock(), restDeadline ?? clock()) - started)
    eyeRestSegmentStart = nil
    eyeRestSegmentDate = nil
    // 同一段番茄休息已经由原计时器记录，护眼子视图不能再次计入。
    guard duration > 0, !embeddedInRest else { return }
    record(
      WellnessActivity(
        kind: .rest, startedAt: date,
        endedAt: date.addingTimeInterval(duration), completed: completed))
  }

  private func record(_ activity: WellnessActivity) {
    let now = date()
    mutateStore { try await $0.record(activity, now: now) }
  }

  private func mutateStore(
    _ mutation: @escaping @Sendable (WellnessActivityStore) async throws -> Void
  ) {
    guard !preview else { return }
    let previous = storageTask
    let store = store
    pendingStorage += 1
    // 同一控制器的记录、撤销、清空按用户动作排序，查询仅在事件或页面进入时执行。
    storageTask = Task { [weak self] in
      await previous?.value
      guard let self else { return }
      defer { self.pendingStorage -= 1 }
      do {
        try await mutation(store)
        let now = self.date()
        let since =
          Calendar.current.date(
            byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: now)) ?? now
        let activities = try await store.activities(since: since, now: now)
        self.summary = WellnessSummary.make(activities: activities, at: now)
        self.summaryDay = Calendar.current.startOfDay(for: now)
        self.storageError = nil
      } catch {
        self.storageError = tr("无法保存活动记录，请稍后重试。")
      }
    }
  }

  private func publishSchedule() {
    let now = clock()
    let wallTime = date()
    pending = schedule.pending
    let next = schedule.nextReminder(focusBreakAt: focusBreakAt)
    nextReminderKind = next?.kind
    let blockingDeadline =
      restDeadline ?? (pomodoroRestIsRunning ? now + pomodoroRestRemaining : now)
    nextReminderAt = next.map {
      wallTime.addingTimeInterval(max(now, blockingDeadline, $0.deadline) - now)
    }
    let reminderWake = isEyeRestActive || pomodoroRestIsRunning ? nil : next?.deadline
    var progressWake: TimeInterval?
    if menuProgressVisible, !remindersPaused, !isEyeRestActive, !pomodoroRestIsRunning,
      pending.isEmpty,
      let nearest = [HealthReminderKind.rest, .stand].compactMap({ kind in
        schedule.deadline(for: kind, focusBreakAt: focusBreakAt).map { (kind, $0) }
      }).min(by: { $0.1 < $1.1 })
    {
      let quarter = Double(settings.wellnessPreferences.intervalMinutes(for: nearest.0)) * 15
      let level = min(3, max(0, 4 - Int(ceil((nearest.1 - now) / quarter))))
      menuProgressQuarter = level
      // 直接复用下一次截止唤醒，图标只在跨过四分之一刻度时刷新。
      progressWake = nearest.1 - Double(3 - level) * quarter
    } else {
      menuProgressQuarter = nil
    }
    let eyeRestDeadline = restDeadline
    // 只在页面可见时维护跨日统计；隐藏时不为日期切换唤醒应用。
    let tomorrow = Calendar.current.date(
      byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date()))
    let midnight = pageVisible ? tomorrow.map { now + $0.timeIntervalSince(date()) } : nil
    if pageVisible && !Calendar.current.isDate(summaryDay, inSameDayAs: date()) { reloadSummary() }
    nextWake =
      !settings.wellnessEnabled
      ? nil
      : systemPaused
        ? eyeRestDeadline
        : [reminderWake, manualPauseDeadline, eyeRestDeadline, midnight, progressWake].compactMap {
          $0
        }.min()
    if schedulesTimers {
      if let nextWake {
        if scheduledWake.map({ abs($0 - nextWake) > 0.01 }) ?? true {
          deadlineTimer?.invalidate()
          scheduledWake = nextWake
          deadlineTimer = Timer.scheduledTimer(
            withTimeInterval: max(0.01, nextWake - now), repeats: false
          ) { [weak self] _ in
            MainActor.assumeIsolated {
              self?.scheduledWake = nil
              self?.deadlineTimer = nil
              self?.refresh()
            }
          }
          deadlineTimer?.tolerance = !isEyeRestActive ? 1 : 0.01
        }
      } else {
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        scheduledWake = nil
      }
      // 番茄休息已有显示刷新，通过 onSessionChange 共用，不再叠加一个秒级定时器。
      let visibleCountdown = !systemPaused && isEyeRestActive && !embeddedInRest
      if visibleCountdown && displayTimer == nil {
        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
          MainActor.assumeIsolated { self?.refresh() }
        }
        displayTimer?.tolerance = 0.1
      } else if !visibleCountdown {
        displayTimer?.invalidate()
        displayTimer = nil
      }
    }
    rest.setManualRestVisible(isEyeRestActive && !systemPaused)
    onStateChange?()
  }

  /// 只注入演示值，不启用提醒、计时器或写入本机活动库。
  func showPreview(
    activities: [WellnessActivity], at now: Date, eyeRest: Bool = false,
    kind: ManualBreakKind = .eye, remindersPaused: Bool = false
  ) {
    preview = true
    manualPauseDeadline = remindersPaused ? clock() + Self.manualPauseDuration : nil
    breakKind = kind
    isEyeRestActive = eyeRest
    screenBreakPresentation =
      eyeRest ? selectScreenBreakPresentation(for: kind, advanceCycle: false) : nil
    let previewDuration =
      switch kind {
      case .stand, .pelvic: kind.duration(settings: settings)
      default: TimeInterval(60)
      }
    eyeRestDuration = eyeRest ? previewDuration : 0
    eyeRestSecondsRemaining = min(42, eyeRestDuration)
    summary = WellnessSummary.make(activities: activities, at: now)
    nextReminderKind = .rest
    nextReminderAt = now.addingTimeInterval(5 * 60)
  }
}
