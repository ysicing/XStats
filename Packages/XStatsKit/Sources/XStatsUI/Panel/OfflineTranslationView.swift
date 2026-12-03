// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI
import Translation

@available(macOS 15.0, *)
struct OfflineTranslationView: View {
  @Environment(\.locale) private var locale
  @FocusState private var isSourceFocused: Bool
  @State private var languages: [Locale.Language] = []
  @State private var sourceLanguage: Locale.Language?
  @State private var targetLanguage: Locale.Language?
  @State private var sourceText = ""
  @State private var translatedText = ""
  @State private var feedback: Feedback?
  @State private var configuration: TranslationSession.Configuration?

  private enum Feedback: Sendable {
    case downloading, downloadNeeded, unsupported, unknownSource, failed, copied

    var text: String {
      switch self {
      case .downloading: tr("首次使用需联网下载语言包。")
      case .downloadNeeded: tr("翻译未完成。请确认语言包已下载后重试。")
      case .unsupported: tr("不支持此语言组合。")
      case .unknownSource: tr("无法识别源语言，请手动选择。")
      case .failed: tr("翻译失败，请重试。")
      case .copied: tr("已拷贝")
      }
    }
  }

  private var isTranslating: Bool { configuration != nil }
  private var canTranslate: Bool {
    !isTranslating && !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      languagePickers.disabled(isTranslating)
      VStack(alignment: .leading, spacing: DS.Space.s2) {
        Text(tr("原文")).dsFont(.sm, weight: .semibold)
        TextEditor(text: $sourceText)
          .font(.body)
          .scrollContentBackground(.hidden)
          .padding(DS.Space.s2)
          .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
          .accessibilityLabel(tr("原文"))
          .focused($isSourceFocused)
          .disabled(isTranslating)
      }
      VStack(alignment: .leading, spacing: DS.Space.s2) {
        HStack {
          Text(tr("译文")).dsFont(.sm, weight: .semibold)
          Spacer()
          Button(tr("复制译文")) { copyTranslation() }
            .buttonStyle(DSButtonStyle(kind: .secondary))
            .disabled(translatedText.isEmpty)
        }
        ScrollView {
          Text(verbatim: translatedText)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DS.Space.s3)
        }
        .frame(maxHeight: .infinity)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .accessibilityLabel(tr("译文"))
      }
      HStack(spacing: DS.Space.s3) {
        if isTranslating { ProgressView().controlSize(.small) }
        if isTranslating || feedback != nil {
          Text(feedback?.text ?? tr("正在翻译…"))
            .dsFont(.xs)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Button(tr("翻译")) { startTranslation() }
          .buttonStyle(DSButtonStyle(kind: .primary))
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!canTranslate)
      }
    }
    .padding(DS.Space.s4)
    .background(DS.Palette.background)
    .defaultFocus($isSourceFocused, true)
    .task(id: locale) {
      let supported = await Self.supportedLanguages()
      guard !Task.isCancelled else { return }
      languages = supported.sorted {
        languageName($0).compare(languageName($1), locale: locale) == .orderedAscending
      }
    }
    .onChange(of: sourceText) { _, _ in clearTranslation() }
    .onChange(of: sourceLanguage) { _, _ in clearTranslation() }
    .onChange(of: targetLanguage) { _, _ in clearTranslation() }
    .translationTask(configuration, action: translationAction)
  }

  private var languagePickers: some View {
    HStack(spacing: DS.Space.s4) {
      Picker(tr("源语言"), selection: $sourceLanguage) {
        Text(tr("自动")).tag(nil as Locale.Language?)
        ForEach(languages, id: \.self) { language in
          Text(verbatim: languageName(language)).tag(Optional(language))
        }
      }
      Picker(tr("目标语言"), selection: $targetLanguage) {
        Text(tr("跟随系统")).tag(nil as Locale.Language?)
        ForEach(languages, id: \.self) { language in
          Text(verbatim: languageName(language)).tag(Optional(language))
        }
      }
    }
    .pickerStyle(.menu)
  }

  private func languageName(_ language: Locale.Language) -> String {
    locale.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
  }

  private func clearTranslation() {
    translatedText = ""
    feedback = nil
  }

  private func startTranslation() {
    guard canTranslate else { return }
    clearTranslation()
    configuration = .init(source: sourceLanguage, target: targetLanguage)
  }

  private var translationAction: @Sendable (TranslationSession) async -> Void {
    let text = sourceText
    let source = sourceLanguage
    let target = targetLanguage
    // 会话由 SwiftUI 提供且不可跨 actor 传递，直接在任务中使用。
    return { @Sendable session in
      guard !Task.isCancelled else { return }
      let status = await Self.languageStatus(for: text, source: source, target: target)
      guard !Task.isCancelled else { return }
      guard status != .unsupported else {
        await finishTranslation(feedback: .unsupported)
        return
      }
      if status == .supported {
        await MainActor.run {
          if !Task.isCancelled { feedback = .downloading }
        }
      }
      guard !Task.isCancelled else { return }
      do {
        let result = try await session.translate(text)
        await finishTranslation(text: result.targetText)
      } catch {
        let message: Feedback
        switch error {
        case TranslationError.unableToIdentifyLanguage: message = .unknownSource
        case TranslationError.unsupportedLanguagePairing,
          TranslationError.unsupportedSourceLanguage,
          TranslationError.unsupportedTargetLanguage:
          message = .unsupported
        default: message = status == .supported ? .downloadNeeded : .failed
        }
        await finishTranslation(feedback: message)
      }
    }
  }

  private func finishTranslation(text: String = "", feedback: Feedback? = nil) {
    guard !Task.isCancelled else { return }
    translatedText = text
    self.feedback = feedback
    configuration = nil
  }

  // LanguageAvailability 不可跨 actor 传递，在同一并发上下文创建并完成查询。
  @concurrent
  private static func supportedLanguages() async -> [Locale.Language] {
    await LanguageAvailability().supportedLanguages
  }

  @concurrent
  private static func languageStatus(
    for text: String, source: Locale.Language?, target: Locale.Language?
  ) async -> LanguageAvailability.Status? {
    let availability = LanguageAvailability()
    if let source { return await availability.status(from: source, to: target) }
    // 识别不确定时交给系统界面，保留让用户选择源语言的机会。
    return try? await availability.status(for: text, to: target)
  }

  private func copyTranslation() {
    guard !translatedText.isEmpty else { return }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    if pasteboard.setString(translatedText, forType: .string) { feedback = .copied }
  }
}
