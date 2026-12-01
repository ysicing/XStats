// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

struct PelvicExerciseView: View {
  static let preferredWidth: CGFloat = 376

  let step: PelvicExercise.Step
  let remaining: TimeInterval
  let companion: WellnessReminderCompanion
  let dismiss: () -> Void
  let finish: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isSnapshot) private var isSnapshot

  private static let clearing =
    Bundle.module.url(
      forResource: "woodland-clearing", withExtension: "webp", subdirectory: "RestCompanion"
    )
    .flatMap(NSImage.init(contentsOf:))
  private let accent = Color.dynamic(light: 0x345D47, dark: 0xB0D9B6)

  var body: some View {
    VStack(spacing: DS.Space.s1) {
      scene
      VStack(alignment: .leading, spacing: DS.Space.s3) {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s2) {
          phaseLabel(\.title)
            .font(.system(.title2, design: .rounded, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
          Spacer(minLength: DS.Space.s2)
          Text(tr("\(WellnessFormat.number(Int(ceil(step.secondsRemaining)))) 秒"))
            .font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
            .foregroundStyle(accent)
            .fixedSize()
        }
        phaseLabel(\.instruction)
          .font(.callout)
          .foregroundStyle(DS.Palette.textSecondary)
        let progress = 1 - remaining / PelvicExercise.duration
        ProgressTrack(fraction: progress, color: accent, height: 6)
          .accessibilityRepresentation {
            ProgressView(value: progress) { Text(tr("盆底练习")) }
          }
        HStack(spacing: DS.Space.s2) {
          let total = WellnessFormat.number(PelvicExercise.rounds)
          Text(
            step.round.map { tr("第 \(WellnessFormat.number($0)) / \(total) 轮") }
              ?? tr("共 \(total) 轮")
          )
          .font(.subheadline).monospacedDigit()
          .foregroundStyle(DS.Palette.textSecondary)
          Spacer(minLength: DS.Space.s2)
          Button(action: dismiss) {
            Image(systemName: "minus.circle").frame(width: 24, height: 24).contentShape(Rectangle())
          }
          .accessibilityLabel(Text(tr("收起提醒")))
          .help(tr("按 Esc 收起提醒，计时继续"))
          .foregroundStyle(DS.Palette.textSecondary)
          Button(tr("结束跟练"), action: finish)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(accent)
            .accessibilityIdentifier("pelvic-finish")
        }
        .buttonStyle(.plain)
      }
      .foregroundStyle(DS.Palette.textPrimary)
      .padding(DS.Space.s4)
      .background {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
        shape.fill(Color.dynamic(light: 0xFCF8EE, dark: 0x252E29))
          .overlay {
            shape.strokeBorder(
              contrast == .increased
                ? DS.Palette.textSecondary : Color.dynamic(light: 0xD9D3C1, dark: 0x566457),
              lineWidth: contrast == .increased ? 2 : 1)
          }
          .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
      }
    }
    .padding(DS.Space.s2)
    .fixedSize(horizontal: false, vertical: true)
  }

  // 按三个阶段中最长的译文预留空间，切换动作时结束按钮不会跳动。
  private func phaseLabel(_ text: KeyPath<PelvicExercise.Phase, String>) -> some View {
    ZStack(alignment: .topLeading) {
      ForEach(PelvicExercise.Phase.allCases, id: \.self) { phase in
        Text(phase[keyPath: text])
          .opacity(step.phase == phase ? 1 : 0)
          .accessibilityHidden(step.phase != phase)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private var scene: some View {
    let relaxed = step.phase == .relax
    let pose: HealthReminderKind = relaxed ? .blink : .pelvic
    return ZStack(alignment: .bottom) {
      if let clearing = Self.clearing {
        Image(nsImage: clearing).resizable().scaledToFit()
      }
      Group {
        if companion == .handDrawn {
          RestReminderCompanion(kind: pose, motion: nil, size: 100, direction: 1)
        } else {
          RestDogCompanion(companion: companion, kind: pose, motion: nil, size: 100)
        }
      }
      .id(relaxed)
      .transition(.opacity)
      .offset(y: !reduceMotion && step.phase == .contract ? -3 : 0)
      .padding(.bottom, DS.Space.s3)
    }
    .frame(maxWidth: .infinity)
    .frame(height: 116)
    .animation(reduceMotion || isSnapshot ? nil : .easeInOut(duration: 0.55), value: step.phase)
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}

extension PelvicExercise.Phase {
  fileprivate var title: String {
    switch self {
    case .prepare: tr("准备")
    case .contract: tr("轻收盆底")
    case .relax: tr("完全放松")
    }
  }

  fileprivate var instruction: String {
    switch self {
    case .prepare: tr("找个舒服的姿势，自然呼吸。")
    case .contract: tr("自然呼吸，臀腿放松。如有疼痛，请停止。")
    case .relax: tr("慢慢松开盆底，继续自然呼吸。")
    }
  }
}
