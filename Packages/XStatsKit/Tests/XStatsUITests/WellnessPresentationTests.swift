// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import XStatsUI

@MainActor struct WellnessPresentationTests {
  @Test func centeredReminderUsesSelectedDisplayAndEdgeAvoidsPointer() throws {
    let visible = NSRect(x: -1440, y: 72, width: 1440, height: 810)
    let size = NSSize(width: 306, height: 96)
    let pointer = NSPoint(x: visible.maxX - 3, y: visible.maxY - 3)
    let centeredFrame = try #require(
      RestReminderPanel.frame(for: size, in: visible, placement: .center, pointer: pointer))
    #expect(centeredFrame.midX == visible.midX && centeredFrame.midY == visible.midY)
    #expect(visible.contains(centeredFrame))

    let edgeFrame = try #require(
      RestReminderPanel.frame(for: size, in: visible, placement: .edge, pointer: pointer))
    #expect(edgeFrame.minX == visible.minX && edgeFrame.maxY == visible.maxY)
    #expect(!edgeFrame.contains(pointer))
    #expect(
      RestReminderPanel.frame(
        for: NSSize(width: 2000, height: 100), in: visible, placement: .center, pointer: pointer)
        == nil)
  }

  @Test func activeExerciseFitsWhenEveryCornerOverlapsThePointer() throws {
    let visible = NSRect(x: -640, y: 24, width: 624, height: 416)
    let size = NSSize(width: PelvicExerciseView.preferredWidth, height: 300)
    let pointer = NSPoint(x: visible.midX, y: visible.midY)
    #expect(
      RestReminderPanel.frame(for: size, in: visible, placement: .edge, pointer: pointer) == nil)
    let frame = try #require(
      RestReminderPanel.frame(
        for: size, in: visible, placement: .edge, pointer: pointer, allowsPointerOverlap: true))
    #expect(visible.contains(frame) && frame.maxX == visible.maxX && frame.maxY == visible.maxY)
  }

  @Test(arguments: [RestReminderPanel.Side.left, .right])
  func edgeReminderPrefersItsEntrySide(_ side: RestReminderPanel.Side) throws {
    let visible = NSRect(x: -1440, y: 72, width: 1440, height: 810)
    let size = NSSize(width: 306, height: 96)
    let x = side == .left ? visible.minX : visible.maxX - size.width
    let pointer = NSPoint(x: x + size.width / 2, y: visible.maxY - 10)
    let frame = try #require(
      RestReminderPanel.frame(
        for: size, in: visible, placement: .edge, pointer: pointer, preferredSide: side))
    #expect(frame.minX == x && frame.minY == visible.minY)
    #expect(!frame.contains(pointer))
  }

  @Test func animationRotationVisitsEachConcreteStyle() {
    let entrance = WellnessEntranceMotion.rotation.next
    let blink = WellnessBlinkMotion.rotation.next
    #expect([entrance, entrance.next, entrance.next.next] == [.dash, .hop, .peek])
    #expect(entrance.next.next.next == entrance)
    #expect([blink, blink.next, blink.next.next] == [.pop, .peek, .sway])
    #expect(blink.next.next.next == blink)
  }

  @Test(
    arguments: [
      (WellnessScreenBreakPresentation.Prompt.blink, 0.22), (.lookAway, 1.8), (.standAndLook, 1.8),
    ])
  func screenBreakCompanionKeepsItsActionWindowOnRestore(
    _ prompt: WellnessScreenBreakPresentation.Prompt, _ duration: TimeInterval
  ) {
    let start = 0.75
    let end = start + duration
    let waiting = prompt.companionActionTiming(at: 0.5)
    #expect(waiting.isActive == false && waiting.nextChangeAt == start)
    let started = prompt.companionActionTiming(at: start)
    #expect(started.isActive && started.nextChangeAt == end)
    let restored = prompt.companionActionTiming(at: end - 0.05)
    #expect(restored.isActive && restored.nextChangeAt == end)
    for elapsed in [end, end + 5] {
      let finished = prompt.companionActionTiming(at: elapsed)
      #expect(finished.isActive == false && finished.nextChangeAt == nil)
    }
  }

  @Test(arguments: WellnessReminderDisplay.allCases)
  func companionDrawsDirectlyOnDesktop(_ placement: WellnessReminderDisplay) throws {
    let content = RestReminderContent(
      kind: .water, combinesBreaks: false, autoStarts: false,
      language: .english, start: {}, postpone: {}, placement: placement)
    let renderer = ImageRenderer(content: content.environment(\.isSnapshot, true))
    let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let middle = bitmap.pixelsHigh / 2
    #expect(bitmap.pixelsHigh > 100)
    #expect(try #require(bitmap.colorAt(x: 3, y: middle)).alphaComponent < 0.02)
    #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 4)).alphaComponent < 0.02)
    let hasBlueHair = (8..<88).contains { column in
      (middle..<bitmap.pixelsHigh - 8).contains { row in
        guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else {
          return false
        }
        return color.alphaComponent > 0.9 && color.blueComponent - color.redComponent > 0.35
      }
    }
    #expect(hasBlueHair)
  }

  @Test func arabicSpeechBubbleHasItsTailOnTheCompanionSide() throws {
    let content = RestReminderContent(
      kind: .water, combinesBreaks: false, autoStarts: false,
      language: .arabic, start: {}, postpone: {}, placement: .center)
    let renderer = ImageRenderer(content: content.environment(\.isSnapshot, true))
    let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let leftEdgeHeight = (0..<bitmap.pixelsWide / 2).lazy.map { column in
      (0..<bitmap.pixelsHigh).count {
        (bitmap.colorAt(x: column, y: $0)?.alphaComponent ?? 0) > 0.85
      }
    }.first { $0 > 0 }
    #expect(try #require(leftEdgeHeight) > bitmap.pixelsHigh / 8)
  }

  @Test(
    arguments: [WellnessReminderCompanion.banjin, .baliang],
    [.stand, .water, .blink] as [HealthReminderKind])
  func dogReminderRendersBundledArtwork(
    _ companion: WellnessReminderCompanion, _ kind: HealthReminderKind
  ) throws {
    let content = RestReminderContent(
      kind: kind, combinesBreaks: false, autoStarts: false,
      language: .english, start: {}, postpone: {}, companion: companion, placement: .center)
    let renderer = ImageRenderer(
      content: content.environment(\.isSnapshot, true).environment(\.colorScheme, .light))
    let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let dogPixels = (15..<85).flatMap { x in
      (0..<bitmap.pixelsHigh).compactMap { y in
        bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
      }
    }.filter { color in
      guard color.alphaComponent > 0.95 else { return false }
      return companion == .banjin
        ? color.redComponent < 0.36 && color.greenComponent < 0.33
        : color.redComponent > 0.65 && color.redComponent - color.blueComponent > 0.28
    }
    #expect(dogPixels.count > 450)
  }

  @Test(
    arguments: [WellnessReminderCompanion.banjin, .baliang], WellnessReminderDisplay.allCases)
  func dogEyeRestReminderLeavesSpaceBeforeSpeechBubble(
    _ companion: WellnessReminderCompanion, _ placement: WellnessReminderDisplay
  ) throws {
    let content = RestReminderContent(
      kind: .rest, combinesBreaks: false, autoStarts: false,
      language: .english, start: {}, postpone: {}, companion: companion, placement: placement)
    let renderer = ImageRenderer(content: content.environment(\.isSnapshot, true))
    let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let companionWidth = Int(content.companionSize * 0.75)
    let hasGap = (companionWidth - 4..<companionWidth + 20).contains { x in
      (x..<x + 3).allSatisfy { column in
        (0..<bitmap.pixelsHigh).allSatisfy { row in
          (bitmap.colorAt(x: column, y: row)?.alphaComponent ?? 1) < 0.5
        }
      }
    }
    #expect(hasGap, "The companion and speech bubble must leave a visible gap")
  }

  @Test(arguments: [WellnessReminderCompanion.banjin, .baliang])
  func frontFacingDogKeepsItsPoseWhenBlinking(_ companion: WellnessReminderCompanion) throws {
    func render(_ kind: HealthReminderKind, facesLeft: Bool = false) throws -> Data {
      let renderer = ImageRenderer(
        content: RestDogCompanion(
          companion: companion, kind: kind, motion: nil, size: 132, facesLeft: facesLeft
        ).environment(\.isSnapshot, true))
      let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
      return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    let open = try render(.pelvic)
    let closed = try render(.blink)
    #expect(open != closed)
    #expect(try render(.pelvic, facesLeft: true) == open)
    #expect(try render(.blink, facesLeft: true) == closed)
  }

  @Test(arguments: [WellnessReminderCompanion.banjin, .baliang])
  func pelvicGuideUsesTheSelectedDog(_ companion: WellnessReminderCompanion) throws {
    let name = "PelvicGuideCompanionTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    settings.wellnessEnabled = true
    settings.wellnessPreferences.reminderCompanion = companion
    let rest = RestController(settings: settings, localDefaults: defaults, sharedDefaults: nil)
    let wellness = WellnessController(
      rest: rest, settings: settings, store: WellnessActivityStore(url: nil), schedulesTimers: false
    )
    wellness.startBreak(.pelvic)
    defer {
      wellness.finishEyeRest(completed: false)
      rest.stop()
    }

    let renderer = ImageRenderer(
      content: WellnessEyeRestView(wellness: wellness)
        .environment(\.isSnapshot, true).environment(\.colorScheme, .light)
        .frame(width: PelvicExerciseView.preferredWidth))
    let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let center = bitmap.pixelsWide / 2
    let colors = (center - 32..<center + 32).flatMap { column in
      (20..<95).compactMap { row in
        bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
      }
    }.filter { $0.alphaComponent > 0.95 }
    let dogPixels = colors.filter { color in
      companion == .banjin
        ? max(color.redComponent, color.greenComponent, color.blueComponent) < 0.38
        : color.redComponent > 0.65 && color.redComponent - color.blueComponent > 0.28
    }
    #expect(dogPixels.count > 250)
    #expect(!colors.contains { $0.blueComponent - $0.redComponent > 0.35 })
  }

  @Test(
    arguments: [
      (ManualBreakKind.eye, WellnessBackground.solid), (.eye, .mountain), (.stand, .ocean),
      (.short, .solid), (.pelvic, .solid),
    ])
  func restRendersWithoutMainWindowEnvironment(
    _ kind: ManualBreakKind, _ background: WellnessBackground
  ) async throws {
    let name = "WellnessPresentationTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    settings.wellnessEnabled = true
    settings.wellnessPreferences.background = background
    let rest = RestController(settings: settings, localDefaults: defaults, sharedDefaults: nil)
    let wellness = WellnessController(
      rest: rest, settings: settings,
      store: WellnessActivityStore(url: nil), schedulesTimers: false)
    wellness.startBreak(kind)
    #expect(wellness.isEyeRestActive)

    // 独立休息窗口只持有 WellnessController，不注入主页面的 AppModel。
    let host = NSHostingView(
      rootView: WellnessEyeRestView(wellness: wellness)
        .environment(\.isSnapshot, true).frame(width: 560, height: 600))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    host.layoutSubtreeIfNeeded()
    #expect(host.fittingSize.width > 0 && host.fittingSize.height > 0)
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0)
    if background == .mountain || background == .ocean {
      let rows = [bitmap.pixelsHigh * 2 / 3, bitmap.pixelsHigh * 3 / 4, bitmap.pixelsHigh * 7 / 8]
      let hasPhoto = rows.contains { row in
        let brightness = [1, 2, 8, 9].compactMap { column -> CGFloat? in
          guard
            let color = bitmap.colorAt(x: bitmap.pixelsWide * column / 10, y: row)?
              .usingColorSpace(.sRGB)
          else { return nil }
          return (color.redComponent + color.greenComponent + color.blueComponent) / 3
        }
        return (brightness.max() ?? 0) - (brightness.min() ?? 0) > 0.015
      }
      #expect(hasPhoto, "A bundled photo must render varying color across a row")
    }

    wellness.finishEyeRest(completed: false)
    #expect(!wellness.isEyeRestActive)
    rest.stop()
    await wellness.prepareForTermination()
  }
}
