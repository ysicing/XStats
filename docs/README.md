<!-- Copyright (C) 2026 ysicing
SPDX-License-Identifier: AGPL-3.0-or-later -->

# XStats 文档

应用功能、安装方式与截图见[项目 README](../README.md)，版本变更见[更新日志](../CHANGELOG.md)。

- [命令栏使用指南](COMMAND_BAR.md)：常用命令、键盘操作和各工具入口。
- [开发指南](DEVELOPMENT.md)：开发环境、构建与测试、深链协议、截图生成、签名、网络组件和发布流程。
- [架构说明](ARCHITECTURE.md)（英文）：模块边界、采样机制、资源生命周期、权限与实现约束。
- [清理说明](CLEANUP.md)：清理范围、审阅与执行边界、应用残留保护。
- [Capture 指南](CAPTURE.md)：截图与录屏、权限、素材恢复、独立版构建与发布。
- [本地性能报告](PERFORMANCE.md)：`task perf` 最近一次成功运行的历史测量，适用范围以报告中的构建与环境为准。
- [应用内新版亮点](ReleaseHighlights.md)：亮点清单、跨版本汇总和迁移基线。
- [主程序发布摘要](ReleaseNotes.json)：主程序当前公开版本的中英文更新条目，用于生成更新清单与 GitHub Release 正文。
- [网络组件发布摘要](NetworkComponentReleaseNotes.json)：独立组件当前公开版本的中英文更新条目，由组件发布脚本读取。
- [Capture 发布摘要](CaptureReleaseNotes.json)：独立截图录屏应用当前公开版本的中英文更新条目。

开发指南中的命令均在仓库根目录执行。发布操作还需遵循[发布 runbook](../.agents/skills/xstats-release/references/runbook.md)。

许可范围见[许可说明](../LICENSING.md)，第三方代码与素材来源见[第三方声明](../ThirdPartyNotices.md)。
