// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import Localization

struct AIUsageFormatTests {
  @Test(arguments: [
    ("self_serve_business_prolite", "Business Pro Lite"),
    ("pro", "Pro"),
    ("Pro", "Pro"),
    ("ChatGPT Plus", "ChatGPT Plus"),
    ("Claude Max", "Claude Max"),
    ("Gemini Advanced", "Gemini Advanced"),
    ("unknown_business_prolite", "unknown_business_prolite"),
    ("self_serve_business_prolite_v2", "self_serve_business_prolite_v2"),
    (" custom_plan ", " custom_plan "),
    ("", ""),
  ])
  func quotaPlanOnlyFormatsKnownIdentifiers(_ name: String, _ expected: String) {
    #expect(AIUsageFormat.quotaPlan(name) == expected)
  }

  @Test(arguments: [
    ("5hours", "5 小时"), ("5 hours", "5 小时"),
    ("7days", "7 天"), ("7 days", "7 天"),
    ("1day", "1 天"), ("1 day", "1 天"),
  ])
  func quotaWindowUsesExplicitLanguage(_ name: String, _ source: String) {
    for language in AppLanguage.allCases where language != .system {
      #expect(
        AIUsageFormat.quotaWindow(name, language: language)
          == L10n.translate(source, language: language))
    }
    #expect(AIUsageFormat.quotaWindow(name, language: .chinese) == source)
    #expect(AIUsageFormat.quotaWindow(name, language: .english) != source)
  }

  @Test(arguments: [
    "custom_window", "7days (Sonnet)", "5hours_extra", "70days", " 7days ", "",
  ])
  func quotaWindowPreservesUnknownNames(_ name: String) {
    for language in AppLanguage.allCases where language != .system {
      #expect(AIUsageFormat.quotaWindow(name, language: language) == name)
    }
  }

  @Test func quotaResetUsesExplicitLanguageAndDoesNotGuessMissingDates() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(AIUsageFormat.quotaReset(at: nil, relativeTo: now, language: .english) == "—")
    #expect(AIUsageFormat.quotaReset(at: now, relativeTo: now, language: .english) == "—")
    #expect(
      AIUsageFormat.quotaReset(at: now.addingTimeInterval(-60), relativeTo: now, language: .english)
        == "—")
    let days = AIUsageFormat.quotaReset(
      at: now.addingTimeInterval(2 * 86400 + 1800), relativeTo: now, language: .chinese)
    #expect(days.contains("2"))
    #expect(days.hasSuffix("后重置"))
    let hours = AIUsageFormat.quotaReset(
      at: now.addingTimeInterval(3 * 3600 + 1800), relativeTo: now, language: .english)
    #expect(hours.hasPrefix("Resets in "))
    #expect(hours.contains("3"))
    for language in AppLanguage.allCases where language != .system {
      for interval in [1800.0, 10800.0, 172800.0] {
        let text = AIUsageFormat.quotaReset(
          at: now.addingTimeInterval(interval), relativeTo: now, language: language)
        #expect(!text.isEmpty && text != "—")
        if language != .chinese && language != .traditionalChinese {
          #expect(!text.contains("重置"))
        }
      }
    }
  }

  @Test(arguments: [
    (0, "0"), (999, "999"), (1_000, "1K"), (1_234, "1.2K"),
    (100_000, "100K"), (123_456, "123K"), (999_499, "999K"),
    (999_500, "1M"), (1_000_000, "1M"), (1_234_567, "1.2M"),
    (10_000_000, "10M"), (12_345_678, "12M"), (999_499_999, "999M"),
    (999_500_000, "1B"), (1_000_000_000, "1B"), (1_234_567_890, "1.23B"),
    (1_374_863_940, "1.37B"),
    (-1_234, "-1.2K"),
  ])
  func westernTokens(_ value: Int, _ expected: String) {
    #expect(AIUsageFormat.tokens(value, locale: Locale(identifier: "en_US")) == expected)
  }

  @Test(arguments: [
    (9_999, "9999"), (10_000, "1万"), (12_345, "1.2万"),
    (99_999_499, "9999.9万"), (99_999_500, "1亿"),
    (100_000_000, "1亿"), (123_456_789, "1.23亿"),
  ])
  func simplifiedChineseTokens(_ value: Int, _ expected: String) {
    #expect(AIUsageFormat.tokens(value, locale: Locale(identifier: "zh_CN")) == expected)
  }

  @Test(arguments: [
    (0, "0"), (999, "999"), (12_345, "1.2万"),
    (1_234_567, "123.5万"), (1_374_863_940, "13.75亿"),
  ])
  func simplifiedChineseTokensWithExplicitScript(_ value: Int, _ expected: String) {
    #expect(AIUsageFormat.tokens(value, locale: Locale(identifier: "zh_Hans_CN")) == expected)
  }

  @Test func tokenLocalesAndWesternOverride() {
    #expect(AIUsageFormat.tokens(12_345, locale: Locale(identifier: "zh_Hant_TW")) == "1.2萬")
    #expect(
      AIUsageFormat.tokens(1_374_863_940, locale: Locale(identifier: "zh_Hant_TW")) == "13.75億")
    #expect(AIUsageFormat.tokens(123_456_789, locale: Locale(identifier: "zh_TW")) == "1.23億")
    #expect(
      AIUsageFormat.tokens(12_345, westernUnits: true, locale: Locale(identifier: "zh_CN"))
        == "12.3K")
    #expect(AIUsageFormat.tokens(1_234, locale: Locale(identifier: "de_DE")) == "1,2K")
    #expect(AIUsageFormat.tokens(1_234, locale: Locale(identifier: "ar_SA")) == "١٫٢K")
    #expect(!AIUsageFormat.tokens(Int.min, locale: Locale(identifier: "en_US")).isEmpty)
    #expect(!AIUsageFormat.tokens(Int.max, locale: Locale(identifier: "zh_CN")).isEmpty)
  }

  @Test func quotaClampsAndInverts() {
    #expect(AIUsageFormat.quotaValue(remainingPercent: -10, showsRemaining: true) == 0)
    #expect(AIUsageFormat.quotaValue(remainingPercent: 110, showsRemaining: true) == 100)
    #expect(AIUsageFormat.quotaValue(remainingPercent: -10, showsRemaining: false) == 100)
    #expect(AIUsageFormat.quotaValue(remainingPercent: 110, showsRemaining: false) == 0)
    #expect(AIUsageFormat.quotaValue(remainingPercent: 75, showsRemaining: false) == 25)
  }

  @Test(arguments: [Double.nan, Double.infinity, -Double.infinity])
  func unknownQuotaIsNotZero(_ value: Double) {
    #expect(AIUsageFormat.quotaValue(remainingPercent: value, showsRemaining: true) == nil)
    #expect(AIUsageFormat.quotaValue(remainingPercent: value, showsRemaining: false) == nil)
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: value, showsRemaining: true,
        locale: Locale(identifier: "en_US")) == "—")
  }

  @Test func compactQuotaPreservesEndpoints() {
    let locale = Locale(identifier: "en_US")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 0, showsRemaining: true, locale: locale, compact: true) == "0%")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 100, showsRemaining: true, locale: locale, compact: true) == "100%")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 0.4, showsRemaining: true, locale: locale, compact: true) == "<1%")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 99.6, showsRemaining: true, locale: locale, compact: true) == ">99%")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 99.6, showsRemaining: false, locale: locale, compact: true) == "<1%")
    #expect(
      AIUsageFormat.quotaPercent(
        remainingPercent: 0, showsRemaining: false, locale: locale, compact: true) == "100%")
    #expect(
      AIUsageFormat.quotaPercent(remainingPercent: 99.6, showsRemaining: true, locale: locale)
        == "99.6%")
    #expect(
      AIUsageFormat.quotaPercent(remainingPercent: 99.6, showsRemaining: false, locale: locale)
        == "0.4%")
  }

  @Test func percentUsesExplicitLocale() {
    let arabic = AIUsageFormat.quotaPercent(
      remainingPercent: 12.3, showsRemaining: true, locale: Locale(identifier: "ar_SA"))
    #expect(arabic.contains("١٢٫٣"))
    #expect(arabic.contains("٪"))
    let german = AIUsageFormat.quotaPercent(
      remainingPercent: 12.3, showsRemaining: true, locale: Locale(identifier: "de_DE"))
    #expect(german.contains("12,3"))
  }

}
