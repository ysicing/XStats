// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import Foundation
import Localization

public enum CLIError: String, Error, Encodable {
  case invalidArguments, controlUnavailable, sampleTimeout

  var code: Int32 {
    switch self {
    case .invalidArguments: 2
    case .controlUnavailable: 3
    case .sampleTimeout: 4
    }
  }
}

public struct CLIOutput: Encodable, Sendable {
  public struct Reading: Encodable, Sendable {
    let status: String
    let values: [String: Double]?

    public static let paused = Reading(status: "paused", values: nil)
    public static let unavailable = Reading(status: "unavailable", values: nil)

    public static func live(_ values: [String: Double]) -> Reading {
      guard !values.isEmpty, values.values.allSatisfy(\.isFinite) else { return .unavailable }
      return Reading(status: "live", values: values)
    }
  }

  let schema = "xstats.cli/1"
  let timestamp = Date.now.ISO8601Format()
  let status: String
  var metrics: [String: Reading]?
  var error: CLIError?
  var help: String?

  public var exitCode: Int32 { error?.code ?? 0 }

  public static func failure(_ error: CLIError) -> Self {
    Self(status: "error", error: error)
  }

  public static var submitted: Self { Self(status: "submitted") }

  public static var usage: Self {
    Self(
      status: "help",
      help: """
        xstats [--json] get cpu|memory|disk|battery|network|all
        xstats [--json] keepawake on [--minutes 15|60|120|240]
        xstats [--json] keepawake off
        xstats [--json] rest start|pause|reset|skip
          \(tr("start 和 pause 都会在运行和暂停之间切换。"))
        xstats [--json] hosts switch off|local|<profile-id>
        xstats [--json] page <route>
          \(ControlPage.allCases.map(\.rawValue).joined(separator: ", "))
        """)
  }

  // 在独立队列执行阻塞式系统读取。超时后 CLI 直接退出，不等待卡住的系统调用或输出半份结果。
  public static func sample(
    _ metrics: [Metric], enabled: [String]?, timeout: DispatchTimeInterval = .seconds(5),
    read: @escaping @Sendable ([Metric]) -> [Metric: Reading]
  ) -> Self {
    var readings: [Metric: Reading] = [:]
    let active = metrics.filter { enabled?.contains($0.rawValue) ?? true }
    let work = DispatchWorkItem { readings = read(active) }
    DispatchQueue.global(qos: .userInitiated).async(execute: work)
    guard work.wait(timeout: .now() + timeout) == .success else {
      work.cancel()
      return .failure(.sampleTimeout)
    }
    for metric in metrics where !active.contains(metric) { readings[metric] = .paused }
    let statuses = readings.values.map(\.status)
    let status =
      statuses.contains("live") ? "live" : statuses.contains("paused") ? "paused" : "unavailable"
    return Self(
      status: status,
      metrics: Dictionary(uniqueKeysWithValues: readings.map { ($0.key.rawValue, $0.value) }))
  }

  public func render(json: Bool) throws -> String {
    if json {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
    if let help { return help }
    if let error {
      return "xstats: \(error.rawValue) (\(exitCode))" + (exitCode == 2 ? " — xstats --help" : "")
    }
    guard let metrics else { return status }
    return Metric.allCases.compactMap { metric -> String? in
      guard let reading = metrics[metric.rawValue] else { return nil }
      guard let values = reading.values else { return "\(metric.rawValue)  \(reading.status)" }
      let fields = values.sorted { $0.key < $1.key }.map { key, value in
        let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(L10n.locale))
        return "\(key)=\(number)"
      }
      return "\(metric.rawValue)  \(fields.joined(separator: "  "))"
    }.joined(separator: "\n")
  }
}
