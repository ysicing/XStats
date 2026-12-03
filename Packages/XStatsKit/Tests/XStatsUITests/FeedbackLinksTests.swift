// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@Suite struct FeedbackLinksTests {
  @Test func githubOpensTheBugReportTemplate() {
    let url = FeedbackLinks.githubBugReport
    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    #expect(url.scheme == "https")
    #expect(url.host == "github.com")
    #expect(url.path == "/ysicing/XStats/issues/new")
    #expect(
      components?.queryItems?.first(where: { $0.name == "template" })?.value == "bug_report.md")
  }
}
