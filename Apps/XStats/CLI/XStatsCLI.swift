// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import AppKit
import CLIKit
import Localization
import OSLog

@main
enum XStatsCLI {
  private static let appID = "work.12306.xstats.app"
  private static let log = Logger(subsystem: "work.12306.xstats.cli", category: "CLI")

  static func main() {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let json = arguments.contains("--json")
    L10n.configure(.system)
    let output: CLIOutput
    do {
      output = try run(arguments)
    } catch {
      output = .failure(error)
    }
    if output.exitCode == 4 { log.error("指标采样超时") }
    do {
      let text = try output.render(json: json)
      let stream =
        json || output.exitCode == 0 ? FileHandle.standardOutput : FileHandle.standardError
      try stream.write(contentsOf: Data((text + "\n").utf8))
    } catch {
      log.error("无法输出命令结果")
      exit(EXIT_FAILURE)
    }
    exit(output.exitCode)
  }

  private static func run(_ arguments: [String]) throws(CLIError) -> CLIOutput {
    switch try CommandParser.parse(arguments) {
    case .help: return .usage
    case .get(let metrics):
      // Widget 摘要不含监控开关。仅对运行中的 App 读取明确保存的设置，缺失时独立采样。
      let enabled =
        isRunning
        ? CFPreferencesCopyAppValue("enabledMonitoringModules" as CFString, appID as CFString)
          as? [String]
        : nil
      return .sample(metrics, enabled: enabled, read: MetricSampler.read)
    case .control(let action):
      try ControlClient(isRunning: isRunning).send(action)
      return .submitted
    }
  }

  private static var isRunning: Bool {
    NSRunningApplication.runningApplications(withBundleIdentifier: appID).contains {
      !$0.isTerminated
    }
  }
}
