// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import Localization

struct HostsLocalizationTests {
  @Test(arguments: AppLanguage.allCases.filter { $0 != .system && $0 != .chinese })
  func hostsStringsHaveExplicitTranslations(language: AppLanguage) throws {
    let table = try #require(Translations.catalog(for: language))
    for key in [
      "切换 Hosts 环境", "快速 Ping", "快速添加 Hosts", "管理 Hosts",
      "关闭入口后，已应用的 hosts 映射仍然生效。", "已关闭",
      "Hosts 方案", "与「{}」的快捷键重复", "快捷键", "快捷键无效或已被占用，原设置已保留。",
      "打开 Hosts 选择器", "这个快捷键已被其他应用或系统占用，请换一个",
      "在菜单栏显示{}", "独立图标", "跟随指标布局",
      "刷新", "设置",
      "Hosts 映射", "保存", "保存并应用", "公共配置", "删除", "删除环境", "取消", "只读", "启用",
      "已启用", "快速 Ping…", "撤销上次切换", "新建环境", "环境", "环境名称", "系统 hosts",
      "配置已更改，请重新载入后编辑。", "重命名", "重新载入",
      "放弃未保存的更改？", "继续编辑", "放弃更改",
      "搜索环境", "辅助工具设置",
      "IP 地址", "保存到配置", "关闭窗口", "域名", "替换", "替换已有映射？", "每次添加一行 Hosts 映射。",
      "添加并应用", "目标配置", "验证此域名",
      "Hosts 配置超出大小或数量限制。", "%@ 已映射到 %@，是否替换为 %@？", "仅公共配置",
      "停用 XStats Hosts", "恢复上次 Hosts 配置", "公共配置和所选环境为 %@ 指定了不同的同族地址。",
      "无法读取本机 Hosts 配置。",
      "无法保存本机 Hosts 配置。", "映射已更改，请重新提交。",
      "未知环境", "本机 Hosts 区块已被修改。请先备份，将需保留的映射移到区块外，再移除本机区块及起止标记并重新载入。",
      "系统 Hosts 区块不属于当前配置。请由创建该区块的账户停用后重新载入。", "系统 Hosts 区块已移除，请重新载入。",
      "请输入 IP 地址和域名。", "请输入环境名称。", "请选择有效的 Hosts 配置。",
      "Hosts 托管块格式无效，请检查起止标记和正文。", "Hosts 文件已更改，请重新读取后再试。",
      "Hosts 文件或托管块超过大小限制。", "Hosts 条目无效，请检查 IP 地址和主机名。",
      "托管块与系统 Hosts 中已有的主机名映射冲突。", "无法写入系统 Hosts 文件。",
      "尚未确认 Hosts 写入结果，请重新载入。", "等待 Hosts 辅助工具响应超时，请重试。",
      "无法读取系统 Hosts 文件。", "无法连接辅助工具", "系统 Hosts 文件无法安全访问。", "辅助工具未启用",
      "辅助工具版本比应用旧，部分功能可能无法使用，请重新安装一次（需要管理员授权）。",
      "Hosts 预期地址", "与 Hosts 不匹配", "与 Hosts 完全匹配", "与 Hosts 部分匹配", "停止",
      "开始测试", "探测地址", "无记录", "最近域名", "ICMP 应答", "平均", "未收到应答", "未设置", "模式", "正在解析",
      "测试已取消", "第 {} 次", "系统解析 · {}", "解析不完整，无法确认匹配", "解析失败", "解析结果",
      "解析超时", "请输入有效的 IP 地址。", "请输入有效的域名。",
    ] {
      let present = table.sourceKeys.contains(key)
      #expect(present, "\(language): \(key)")
    }

    let domain = "app.example.test"
    let existing = "192.0.2.1"
    let incoming = "2001:db8::2"
    let replacementFormat = try #require(table.translate("%@ 已映射到 %@，是否替换为 %@？"))
    let replacement = String(format: replacementFormat, domain, existing, incoming)
    for value in [domain, existing, incoming] {
      let expected = language.isRightToLeft ? "\u{2068}\(value)\u{2069}" : value
      #expect(replacement.contains(expected), "\(language): \(replacement)")
    }
    let conflictFormat = try #require(table.translate("公共配置和所选环境为 %@ 指定了不同的同族地址。"))
    let conflict = String(format: conflictFormat, domain)
    let expectedDomain = language.isRightToLeft ? "\u{2068}\(domain)\u{2069}" : domain
    #expect(conflict.contains(expectedDomain), "\(language): \(conflict)")
    #expect(table.translate("系统解析 · IPv6")?.contains("IPv6") == true)
    #expect(table.translate("第 3 次")?.contains("3") == true)
  }
}
