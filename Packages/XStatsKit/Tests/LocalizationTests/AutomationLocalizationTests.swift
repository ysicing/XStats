// SPDX-License-Identifier: AGPL-3.0-or-later

import Testing
@testable import Localization

struct AutomationLocalizationTests {
  @Test(
    arguments: AppLanguage.allCases.filter { $0 != .system && $0 != .chinese && $0 != .english })
  func automationCatalog(_ language: AppLanguage) throws {
    let keys = Translations(tables: [Translations.automationEnglish]).sourceKeys
    #expect(keys.contains("自动化") && keys.contains("CPU 高于 {}") && keys.contains("上次触发 {}"))
    let catalog = try #require(Translations.catalog(for: language))
    #expect(keys.isSubset(of: Translations.shared.sourceKeys))
    #expect(catalog.sourceKeys == Translations.shared.sourceKeys)
  }
}
