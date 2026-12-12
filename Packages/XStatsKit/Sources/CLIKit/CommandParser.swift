// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import Foundation

public enum Metric: String, CaseIterable, Sendable {
  case cpu, memory, disk, battery, network
}

public enum CommandParser {
  public enum Command: Equatable, Sendable {
    case help
    case get([Metric])
    case control(ControlRequest.Action)
  }

  public static func parse(_ arguments: [String]) throws(CLIError) -> Command {
    let args = arguments.filter { $0 != "--json" }
    guard arguments.count - args.count <= 1 else { throw .invalidArguments }
    if args == ["--help"] || args == ["-h"] { return .help }
    guard args.count >= 2 else { throw .invalidArguments }

    switch (args[0], args[1], args.count) {
    case ("get", "all", 2): return .get(Metric.allCases)
    case ("get", let name, 2):
      guard let metric = Metric(rawValue: name) else { throw .invalidArguments }
      return .get([metric])
    case ("keepawake", "on", 2): return .control(.setKeepAwake(true))
    case ("keepawake", "off", 2): return .control(.setKeepAwake(false))
    case ("keepawake", "on", 4):
      guard args[2] == "--minutes",
        let minutes = ControlRequest.durations.first(where: { String($0) == args[3] })
      else { throw .invalidArguments }
      return .control(.keepAwakeFor(minutes: minutes))
    case ("rest", "start", 2), ("rest", "pause", 2): return .control(.startPause)
    case ("rest", "reset", 2): return .control(.reset)
    case ("rest", "skip", 2): return .control(.skip)
    case ("hosts", "switch", 3):
      switch args[2] {
      case "off": return .control(.switchHosts(.off))
      case "local": return .control(.switchHosts(.local))
      default:
        guard let id = UUID(uuidString: args[2]) else { throw .invalidArguments }
        return .control(.switchHosts(.profile(id)))
      }
    case ("page", let route, 2):
      guard ControlPage(rawValue: route) != nil else { throw .invalidArguments }
      return .control(.openPage(route))
    default: throw .invalidArguments
    }
  }
}
