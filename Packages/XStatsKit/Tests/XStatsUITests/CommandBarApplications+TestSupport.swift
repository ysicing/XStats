// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
@testable import XStatsUI

extension CommandBarApplications {
  static func scan() throws -> [AppCommand] {
    try scanResult().commands
  }

  static func scan(directories: [URL]) throws -> [AppCommand] {
    try scanResult(directories: directories).commands
  }

  static func scanResult(directories: [URL]) throws -> (
    commands: [AppCommand], isTruncated: Bool
  ) {
    try scanResult(directories: directories, optionalDirectories: [])
  }
}
