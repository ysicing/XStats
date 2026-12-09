# 第三方声明

XStats 新增代码与修改采用 AGPL-3.0-or-later，范围见 [LICENSING.md](LICENSING.md)。以下列出当前使用的第三方代码、依赖、素材与参考来源。

## Magpie 远端 HTTP

远端 HTTP 网关请求动态链接 macOS 提供的 libcurl（Daniel Stenberg 等，采用 [curl 许可](https://curl.se/docs/copyright.html)）。

## 51Code 应用图标

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/51code.png` 来自
[ysicing/51code](https://github.com/ysicing/51code) 的 `resources/icon.png`，
Copyright (c) 2026 ysicing，采用 AGPL-3.0-only，用于「关于 → 更多应用」中的产品识别。
图标原样保留，未引入该项目的代码或运行时依赖。

## Finder 苹果原生空白模板

`Packages/XStatsKit/Sources/FinderDocuments/Templates/blank.{pages,key}` 基于
[cupertino-files 的固定提交](https://github.com/den-frie-vilje/cupertino-files/tree/9550fc8163c64774f4400b98e0542823da59f8b6)
提供的 MIT 空白模板；其源文档来自 [reichenbach/iwork_mcp](https://github.com/reichenbach/iwork_mcp/tree/f26bb077ca684f4ce39958b9bdb01667a5a22b6d)，
该源项目在 `package.json` 声明 MIT，未提供独立版权署名或许可文件。Keynote 模板额外清空非母版存档中的示例文字，保留母版样式与占位说明。
`blank.numbers` 来自 numbers-parser 4.18.5 源码分发包内的 `data/empty.numbers`（MIT，Copyright 2021 Jon Connell）。
XStats 只分发静态模板，不引入这些项目的运行时、代码或自动化权限。
完整许可、精确来源和复现方法保留在
[模板目录的声明](Packages/XStatsKit/Sources/FinderDocuments/Templates/ThirdPartyNotices.txt)，并随模板资源一同打包。

## 网络泄漏检测协议参考

内置 WebRTC / DNS 检测参考 [MyIP（ipcheck.ing）](https://github.com/jason5ng32/MyIP)
（MIT，Copyright (c) 2026 Jason Ng）的 STUN / ICE 检测思路及 bash.ws 会话探测协议。
XStats 的 Swift 网络请求、原生结果界面与本地 JavaScript 为独立实现，未引入其 Vue 源码或运行时依赖。
检测按需使用 STUN、ipify 与 bash.ws 等服务，服务可用性和使用条件由各提供方决定。

## 项目产物与应用缓存清理范围参考

项目产物的候选目录、默认搜索位置及安全检查参考 [tw93/Mole 的 `mo purge`](https://github.com/tw93/Mole)（GPL-3.0）。
Slack、Discord、旧版 Microsoft Teams、Claude、Codex、Antigravity、Qoder、CodeBuddy 及编辑器的明确缓存位置参考 [Mole V1.61.0 的应用缓存规则](https://github.com/tw93/Mole/blob/V1.61.0/lib/clean/app_caches.sh)及[开发工具规则](https://github.com/tw93/Mole/blob/V1.61.0/lib/clean/dev.sh)（GPL-3.0）。
原生清理使用独立编写的 Swift 扫描、路径保护与确认流程，未引入 Mole 的 Shell 源码。
可选 Mole 引擎调用用户另行安装的 `mo` 命令，按 Mole 自身规则执行。

## 休息与活动回顾设计参考

专注与护眼参考 [MeowOut](https://github.com/huangy7/MeowOut/tree/1085b5a3e6b902610701bf1d1f4a17b51084edd6)
（MIT，Copyright (c) 2026 huangy）的休息提醒和今日/七日回顾交互。
XStats 的 Swift 状态机、提醒合并、SQLite 记录与原生界面为独立实现，未引入上游源码、像素宠物素材或运行时依赖。

## 粉红噪音滤波参考

番茄钟的粉红噪音使用 [Paul Kellett 的滤波系数](https://www.musicdsp.org/en/latest/Filters/76-pink-noise-filter.html)
近似 1/f 频谱；Swift 音频生成器由 XStats 独立编写，未引入音频素材或第三方音频依赖。

## Apple 智能诊断参考

Apple 智能功能对应的偏好键、模型集合和资产清单字段参考
[RemoveMacAI](https://github.com/omlahore/RemoveMacAI/tree/b20c58aec41f5555e2978c9184e10ee0589354cb)（MIT）及其注明的
[pared](https://github.com/4evy/pared)（MIT）研究。XStats 的 Swift 状态判定、只读资产查询、限时子进程与浮层为独立实现，
未引入上游源码或运行时依赖，不执行其模型重置、删除、下载阻断或配置描述文件操作。

## macOS 27 菜单栏应用显示参考

系统 `trackedApplications` / `isAllowed` 字段结构与通过偏好服务更新显示开关的思路参考
[Tuck 的公开实现](https://github.com/beaugunderson/tuck/blob/49bbe23ce9ce22217c7709b6f8293468387c9826/Sources/AllowList.swift)（GPL-3.0）。
XStats 的配置校验、单键写入、恢复日志、串行执行与授权界面为独立实现，未引入 Tuck 源码或运行时依赖，
也未引入 Thaw 的闭源 PlatformRuntimeKit。

## gentpan/OpenStats

XStats 基于 [gentpan/OpenStats](https://github.com/gentpan/OpenStats) 开发，感谢原项目的开源贡献。
原项目使用 MIT License，Copyright (c) 2026 GiantAccel, LLC；完整许可证与版权声明保留在 [LICENSES/OpenStats-MIT.txt](LICENSES/OpenStats-MIT.txt) 中。

网络测速、应用卸载识别与路径校验、多安装副本保护，以及部分菜单栏显示和排序逻辑包含对上游实现的移植与适配。
GPU 工作频率、电池电气参数及 APFS 容量组成参考原项目实现，并适配 XStats 的按需采集与缺失值处理。
风扇切档后的短时转速反馈参考原项目实现，并增加可见性、暂停与过期结果约束，复用现有只读 SMC 连接。

移植代码与测试保留 OpenStats MIT 版权与许可声明；XStats 的新增代码与修改采用 AGPL-3.0-or-later。

上游的残留目录、容器元数据和应用组查找思路参考
[alienator88/Pearcleaner](https://github.com/alienator88/Pearcleaner)，并依据
[Mole](https://github.com/tw93/Mole) 的公开规则独立实现残留识别。
残留识别未复制 Pearcleaner 或 Mole 源码，也不依赖其运行时。

## 运营商标志

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/carrier-*.svg` 来自 [OpenStats](https://github.com/gentpan/OpenStats)，
分别是中国电信、中国联通、中国移动的标志，仅用于标明网络测速中的运营商。三家的名称和标志均为各自公司的商标。

## flag-icons

`Assets/flags-svg/` 中的国旗 SVG（应用内为 `scripts/render_flags.sh` 渲染的 PNG）来自
[lipis/flag-icons](https://github.com/lipis/flag-icons)，MIT License，Copyright (c) 2013 Panayiotis Lipiridis。

## XStats API Go 依赖

`server/api` 使用以下与 AGPL-3.0-or-later 兼容的依赖：

- [gofiber/fiber](https://github.com/gofiber/fiber) v3.5.0，MIT License，Copyright (c) 2019-present Fenny and Contributors
- [libtnb/sqlite](https://github.com/libtnb/sqlite) v1.2.2，MIT License，Copyright (c) TreeNewBee、glebarez、Jinzhu
- [go-gorm/gorm](https://github.com/go-gorm/gorm) v1.31.2，MIT License，Copyright (c) 2013-present Jinzhu
- [modernc.org/sqlite](https://gitlab.com/cznic/sqlite) v1.56.0（由 libtnb/sqlite 引入），BSD-3-Clause，Copyright (c) 2017 The Sqlite Authors

随二进制分发时需要保留的完整文本见 [LICENSES/XStats-API-Dependencies.txt](LICENSES/XStats-API-Dependencies.txt)。

## 品牌标志资源

GitHub 标志用于主窗口侧边栏的项目入口。

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/github.svg` 来自
[primer/octicons](https://github.com/primer/octicons) 的 mark-github，MIT License，Copyright (c) GitHub Inc.；
`site-copilot.svg` 来自同项目的 copilot-16，用于订阅额度服务选择与菜单栏，MIT License，Copyright (c) 2026 GitHub Inc.，完整许可保留在 SVG 文件中。
`google.svg` 是已移除登录入口遗留的 Google 品牌资源，仍随资源目录打包。Apple 标志使用系统 SF Symbols 的 `apple.logo`。
GitHub、GitHub Copilot、Google 与 Apple 的名称和标志均为各自公司的商标。

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/site-twitter.svg` 来自
[Simple Icons v9.21.0 的固定提交](https://github.com/simple-icons/simple-icons/blob/14a89c73d3a1666d3fa073f865fc45ec98b88850/icons/twitter.svg)，
使用 CC0-1.0。XStats 仅补充尺寸与蓝色填色，随资源目录打包。名称和商标属于其权利人。

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/site-telegram.svg` 来自
[gilbarbara/logos 的固定提交](https://github.com/gilbarbara/logos/blob/6663f2bee5ef93ae8ed1cd80c42ab41181925d3b/logos/telegram.svg)，
使用 CC0-1.0。XStats 仅压缩了 SVG 标记，图形保持不变；用于本机安装 Telegram 时显示的侧边栏频道入口。Telegram 的名称和标志属于其权利人。

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/site-workbuddy.svg` 来自
[LobeHub Icons](https://github.com/lobehub/lobe-icons/blob/8b7bbc433d38437fa2b0cca58ae896917162b812/packages/static-svg/icons/workbuddy.svg)，
MIT License，Copyright (c) 2023 LobeHub。完整许可保留在 SVG 中；XStats 仅将尺寸单位调整为像素以供 AppKit 渲染。
该单色标志用于 WorkBuddy 和 WorkBuddy AI 的订阅页面、菜单栏及小组件；名称和标志属于其权利人。

编码套餐与服务图标 `site-{cursor,windsurf,zai,opencode}.svg`、
`site-{kiro,antigravity,qoder,trae,zhipu,kimi,minimax,deepseek,doubao,qwen,bailian,stepfun,openrouter}-color.svg`
同样来自 [LobeHub Icons 的固定版本](https://github.com/lobehub/lobe-icons/tree/8b7bbc433d38437fa2b0cca58ae896917162b812/packages/static-svg/icons)，
MIT License，Copyright (c) 2023 LobeHub。各 SVG 保留完整许可和精确来源，
将尺寸单位调整为像素，并为 DeepSeek／GLM 的弧线参数补齐分隔符以适配 CoreSVG，
不改变路径坐标；渲染时按外观解析 `currentColor`，保留固有品牌色。
这些资源用于识别对应服务及其地区版本，不代表服务商认可或合作；名称和标志属于各自权利人。

网站分流图标 `site-{spotify,kali,nodejs,sony,okx}.svg` 来自
[Simple Icons 的固定版本](https://github.com/simple-icons/simple-icons/tree/b86d5c9a0bdd4f3f5c30898a63654dd32f39fd76/icons)，
`site-amazon.svg` 来自其 [v11.15.0 固定提交](https://github.com/simple-icons/simple-icons/blob/0af835e2949a9222965522780e5e0810d3c53382/icons/amazon.svg)，
使用 CC0-1.0。各 SVG 保留精确来源；XStats 仅补充尺寸和固定填色以供 AppKit 渲染。
这些标志仅用于识别检测站点，名称与商标属于各自权利人。

## 开发工具品牌图标

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/tool-codebuddy.svg` 来自
[LobeHub Icons](https://github.com/lobehub/lobe-icons/blob/8a1b2821bb768c484fe8da20c5e1838b6bf551a9/packages/static-svg/icons/codebuddy-color.svg)，
MIT License，Copyright (c) 2023 LobeHub。完整许可保留在 SVG 中；XStats 仅将尺寸单位调整为像素以供 AppKit 渲染。
CodeBuddy 的名称和标志属于其权利人，图标用于标识对应工具及其订阅额度服务。

`Packages/XStatsKit/Sources/XStatsUI/Resources/Logos/tool-{npm,yarn,pnpm,bun,go,rust,uv}.svg` 来自
[Simple Icons](https://github.com/simple-icons/simple-icons/tree/b86d5c9a0bdd4f3f5c30898a63654dd32f39fd76)，
使用 CC0-1.0。npm、Yarn、pnpm、Bun、Go、Rust、uv 的名称与标志均为各自权利人的商标，XStats 仅用这些图标标识对应工具的缓存。

## exelban/stats

XStats 的以下部分移植自 [exelban/stats](https://github.com/exelban/stats)：

- `Packages/XStatsKit/Sources/SMC/SMCConnection.swift`：SMC 参数结构体布局与读写流程
- `Packages/XStatsKit/Sources/SMC/FanControl.swift`：Apple Silicon 风扇手动模式解锁流程
- 菜单栏迷你样式的字号与基线参数

```
MIT License

Copyright (c) 2019 Serhiy Mytrovtsiy

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Tyme4Swift

日历功能通过 Swift Package Manager 使用 [6tail/tyme4swift](https://github.com/6tail/tyme4swift)
1.5.0（MIT License，Copyright (c) 2026 6tail），提供公历、农历、藏历、回历、干支、
节气、节日、调休、三伏与传统梅雨日期计算。未修改上游源码。
完整许可见 [LICENSES/Tyme4Swift-MIT.txt](LICENSES/Tyme4Swift-MIT.txt)。

## 节令插画

原有插画由 [节期 · Jieqi](https://github.com/gentpan/jieqi.dev) 创作，来自固定提交
`eca6cd19d700d8661b526a4278d0f1d8bded968c` 的 `public/assets/`，采用
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。XStats 对原图进行裁切、缩放与重新编码；
作者、来源、许可及修改说明随 [CalendarArtwork/ATTRIBUTION.md](Packages/XStatsKit/Sources/XStatsUI/Resources/CalendarArtwork/ATTRIBUTION.md) 分发。
XStats 使用 ImageGen 生成的新增节令插画按类别列在同一说明中。

## Sparkle

应用内更新通过 Swift Package Manager 使用 [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle)，
版本以 [Package.swift](Packages/XStatsKit/Package.swift) 为准。未修改上游源码；完整上游许可随应用资源中的 `Sparkle-License.txt` 分发。
完整许可证及其内部组件声明见 [LICENSES/Sparkle-License.txt](LICENSES/Sparkle-License.txt)。

## libwebp

图片上传通过 Swift Package Manager 编译 [SDWebImage/libwebp-Xcode 1.6.0 的固定提交](https://github.com/SDWebImage/libwebp-Xcode/tree/2b5256c29ff4e20f2a0d5ee863b62b1a22144434)。
该封装引用 [Google WebM Project 的 libwebp v1.6.0 源码](https://github.com/webmproject/libwebp/tree/4fa21912338357f89e4fd51cf2368325b59e9bd9)，
采用 BSD-3-Clause（Copyright (c) 2010, Google Inc.），另附 Google 对该实现所必需且可授权的专利权利授予及约定的终止条件。
XStats 未修改上游源码。二进制分发应包含 [完整版权、许可证及 PATENTS](LICENSES/libwebp-LICENSE.txt)。

## 网络地图与 IP 归属地

- 地图轮廓及国家代表坐标来自 [Natural Earth 1:110m](https://github.com/nvkelso/natural-earth-vector)，Public Domain。转换为精简 JSON，仅用于国家级示意，不代表远端设备精确位置。
- 离线 IP 国家表来自 [DB-IP Lite](https://db-ip.com/db/download/ip-to-country-lite)，© DB-IP，采用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。每次发布从 DB-IP 官方本月 CSV 获取 IPv4／IPv6 数据；合并相邻同国家范围，转换为大端二进制只读表并经系统 LZFSE 压缩，发布到 c-ip 后由启用监视的客户端按需下载。查询结果可能不准确或随地址分配变化，应用不向 DB-IP 发送目标 IP。
- 大陆省市和运营商来自 [ip2region](https://github.com/lionsoul2014/ip2region)，固定提交 `6a276cc7c4f9f2d7ff1d8ace14b91af59752f943`，选用 Apache-2.0 许可。未修改官方 XDB 数据；原始双许可声明随应用内 `NetworkGeography/ip2region-LICENSE.txt` 分发。Swift 文件查询器独立实现，不引入上游运行时。
- 中国城市／省份 WGS84 代表点从 [GeoNames CN.zip](https://download.geonames.org/export/dump/CN.zip) 提取，© GeoNames contributors，CC BY 4.0；选取行政区和行政中心、规范化中文名称并精简为 JSON，不代表设备精确位置。转换脚本为 `scripts/build_network_cities.py`。
- 数据保留原许可；地图界面保留 DB-IP 链接。转换脚本见 `scripts/build_network_geography.py`，应用内资源 `Resources/NetworkGeography/ATTRIBUTION.md` 随安装包分发。

## 开发者清理清单参考

清理范围和审阅方式参考 [dusty](https://github.com/yagcioglutoprak/dusty/tree/91dbef751cfb24ad82c6842565f82772fe0bc2b7)
（MIT）、[MacSai](https://github.com/iliyami/MacSai/tree/06271a8fc31b0ae439cf4cc4eb4aa378284033b0)
（BSD-3-Clause）和 [PureMac](https://github.com/momenbasel/PureMac/tree/0eca648d48986b7ea91f56ffe816f817a719c421)
（MIT）。XStats 的清单、执行计划和保护逻辑为独立编写的 Swift 实现，未引入上游源码或运行时依赖。
