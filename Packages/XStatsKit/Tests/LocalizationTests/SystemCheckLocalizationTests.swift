// SPDX-License-Identifier: AGPL-3.0-or-later

import Testing
@testable import Localization

struct SystemCheckLocalizationTests {
  @Test(arguments: AppLanguage.allCases.filter { $0 != .system && $0 != .chinese })
  func reportCatalog(_ language: AppLanguage) throws {
    let catalog = try #require(Translations.catalog(for: language))
    let keys = Translations(tables: [Translations.systemCheckEnglish]).sourceKeys
    #expect(keys.contains("生成体检报告"))
    #expect(catalog.sourceKeys == Translations.shared.sourceKeys)
    for key in keys {
      #expect(catalog.translate(key)?.isEmpty == false, "\(language): \(key)")
    }
    let startup = try #require(catalog.translate("后台代理 12 · 系统服务 3"))
    #expect(startup.contains("12") && startup.contains("3"))
    #expect(!startup.contains("{}"))
  }
}
