// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import Foundation

public struct ControlClient {
  private let directory: () -> URL
  private let isRunning: Bool

  public init(isRunning: Bool, directory: @escaping () -> URL = { ControlInbox.directory() }) {
    self.directory = directory
    self.isRunning = isRunning
  }

  public func send(
    _ action: ControlRequest.Action, notify: () -> Void = ControlInbox.postNotification
  ) throws(CLIError) {
    guard isRunning else { throw .controlUnavailable }
    do {
      try ControlInbox.send(action, in: directory(), notify: notify)
    } catch {
      throw .controlUnavailable
    }
  }
}
