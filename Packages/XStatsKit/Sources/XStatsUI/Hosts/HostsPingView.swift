// SPDX-License-Identifier: AGPL-3.0-or-later

import Localization
import SwiftUI

@MainActor
struct HostsPingView: View {
  let initialTarget: String?
  let hosts: HostsController
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(\.locale) private var locale
  @State private var engine: HostsPingEngine
  @State private var mode = HostsPingEngine.Mode.domain
  @State private var domain = ""
  @State private var ip = ""

  init(initialTarget: String?, hosts: HostsController) {
    self.init(initialTarget: initialTarget, hosts: hosts, engine: HostsPingEngine())
  }

  /// 持有窗口的调用方可注入同一个引擎，在窗口关闭或隐藏时直接取消。
  init(initialTarget: String?, hosts: HostsController, engine: HostsPingEngine) {
    self.initialTarget = initialTarget
    self.hosts = hosts
    _engine = State(initialValue: engine)
  }

  var body: some View {
    Form {
      Section {
        Picker(
          tr("模式"),
          selection: Binding(
            get: { mode },
            set: { newMode in
              engine.reset()
              mode = newMode
            })
        ) {
          Text(tr("域名")).tag(HostsPingEngine.Mode.domain)
          Text(tr("IP 地址")).tag(HostsPingEngine.Mode.ip)
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        HStack {
          TextField(
            mode == .domain ? tr("域名") : tr("IP 地址"),
            text: Binding(
              get: { mode == .domain ? domain : ip },
              set: { value in
                engine.reset()
                if mode == .domain { domain = value } else { ip = value }
              })
          )
          .textFieldStyle(.roundedBorder)
          .onSubmit { submit() }
          if engine.phase == .resolving || engine.phase == .probing {
            Button(tr("停止")) { engine.cancel() }
          } else {
            Button(tr("开始测试")) { submit() }
              .disabled((mode == .domain ? domain : ip).isEmpty)
          }
        }
        if mode == .domain, !hosts.recentDomains.isEmpty {
          Menu(tr("最近域名")) {
            ForEach(hosts.recentDomains, id: \.self) { name in
              Button {
                domain = name
                submit()
              } label: {
                Text(verbatim: name)
              }
            }
          }
        }
        if engine.phase == .invalidTarget {
          Text(mode == .domain ? tr("请输入有效的域名。") : tr("请输入有效的 IP 地址。"))
            .foregroundStyle(.secondary)
        }
      }

      if mode == .domain, engine.phase != .idle, engine.phase != .invalidTarget {
        Section(tr("解析结果")) {
          LabeledContent(tr("Hosts 预期地址")) {
            Text(
              verbatim: engine.expected.isEmpty
                ? tr("未设置") : engine.expected.joined(separator: "\n")
            ).textSelection(.enabled)
          }
          ForEach(IPFamily.allCases) { family in
            if let answer = engine.answers[family] {
              LabeledContent(tr("系统解析 · \(family.title)")) {
                VStack(alignment: .trailing) {
                  ForEach(answer.addresses, id: \.self) { address in
                    Text(verbatim: address).textSelection(.enabled)
                  }
                  switch answer.status {
                  case .complete:
                    if answer.addresses.isEmpty { Text(tr("无记录")).foregroundStyle(.secondary) }
                  case .timedOut: Text(tr("解析超时")).foregroundStyle(.secondary)
                  case .failed: Text(tr("解析失败")).foregroundStyle(.secondary)
                  }
                }
              }
            }
          }
          if engine.phase == .resolving {
            ProgressView(tr("正在解析")).controlSize(.small)
          } else if let match = engine.match {
            Text(matchText(match)).foregroundStyle(.secondary)
          }
        }
      }

      if let selected = engine.selectedAddress {
        Section("ICMP") {
          if engine.actual.count > 1 {
            Picker(tr("探测地址"), selection: Binding(get: { selected }, set: engine.selectAddress)) {
              ForEach(engine.actual, id: \.self) { address in Text(verbatim: address).tag(address) }
            }
            .pickerStyle(.menu)
          } else {
            LabeledContent(tr("探测地址"), value: selected)
          }
          if engine.phase == .complete {
            let replies = engine.samples.compactMap { $0 }
            LabeledContent(
              tr("ICMP 应答"),
              value: replies.count.formatted(.number.locale(locale))
                + " / " + engine.samples.count.formatted(.number.locale(locale)))
            if !replies.isEmpty {
              let mean = replies.reduce(0, +) / Double(replies.count)
              LabeledContent(
                tr("平均"),
                value: mean.formatted(
                  .number.precision(.fractionLength(1)).locale(locale)) + " ms")
            }
          }
          ForEach(1...3, id: \.self) { sequence in
            LabeledContent(tr("第 \(sequence.formatted(.number.locale(locale))) 次")) {
              if sequence <= engine.samples.count {
                if let latency = engine.samples[sequence - 1] {
                  let number = latency.formatted(
                    .number.precision(.fractionLength(1)).locale(locale))
                  Text(verbatim: number + " ms").monospacedDigit()
                } else {
                  Text(tr("未收到应答")).foregroundStyle(.secondary)
                }
              } else {
                Text(verbatim: "—").foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      if engine.phase == .cancelled { Text(tr("测试已取消")).foregroundStyle(.secondary) }
    }
    .formStyle(.grouped)
    .onChange(of: initialTarget, initial: true) { _, target in
      guard let target else { return }
      if HostsPingEngine.literal(target) == nil {
        mode = .domain
        domain = target
      } else {
        mode = .ip
        ip = target
      }
      if !isSnapshot { submit() }
    }
    .onDisappear { engine.cancel() }
  }

  private func submit() {
    engine.start(target: mode == .domain ? domain : ip, mode: mode) { [hosts] name in
      await hosts.waitUntilLoaded()
      return hosts.expectedAddresses(for: name)
    }
  }

  private func matchText(_ match: HostsPingEngine.Match) -> String {
    switch match {
    case .exact: tr("与 Hosts 完全匹配")
    case .partial: tr("与 Hosts 部分匹配")
    case .mismatch: tr("与 Hosts 不匹配")
    case .inconclusive: tr("解析不完整，无法确认匹配")
    }
  }
}
