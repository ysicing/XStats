// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

struct ActivityCloudRetention: Codable, Equatable, Sendable {
  let days: Int
  let revision: UUID
  let cutoffDay: String

  var selection: ActivityRetention { ActivityRetention(rawValue: days) ?? .forever }

  var cutoff: Date? { try? ActivitySyncShard.utc.parse(cutoffDay) }

  var isValid: Bool {
    ActivityRetention(rawValue: days) != nil && ActivitySyncShard.validDay(cutoffDay)
  }

  struct Change: Sendable {
    let selection: ActivityRetention
    let markerID: String
    let revision: UUID?
  }
}
