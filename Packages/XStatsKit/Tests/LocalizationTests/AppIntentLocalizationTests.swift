// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import Localization

struct AppIntentLocalizationTests {
  // 系统元数据要求静态字符串，无法直接调用应用翻译表。逐语言核对，避免双份资源漂移。
  @Test func intentResourcesMatchCatalogs() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../../../Apps/XStats").standardizedFileURL
    func strings(_ path: String) throws -> [String: String] {
      let data = try Data(contentsOf: root.appending(path: path))
      return try #require(
        PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    let source = try strings("IntentResources/zh-Hans.lproj/AppIntents.strings")
    let phrases = try strings("App/zh-Hans.lproj/AppShortcuts.strings")
    #expect(phrases.count == 4)
    for key in ["获取系统指标", "切换防休眠", "控制番茄钟", "打开页面", "切换 Hosts 环境"] {
      #expect(source[key] == key)
    }
    for language in AppLanguage.allCases where language != .system && language != .chinese {
      let table = try #require(Translations.catalog(for: language))
      let localized = try strings(
        "IntentResources/\(language.languageCode).lproj/AppIntents.strings")
      #expect(localized.keys == source.keys)
      for key in source.keys {
        #expect(table.sourceKeys.contains(key))
        #expect(localized[key] == table.translate(key), "\(language): \(key)")
      }
      let shortcuts = try strings("App/\(language.languageCode).lproj/AppShortcuts.strings")
      #expect(shortcuts.keys == phrases.keys)
      for phrase in shortcuts.values {
        #expect(phrase.components(separatedBy: "${applicationName}").count == 2)
      }
    }
  }
}
