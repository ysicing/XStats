// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CryptoKit
import Foundation

@MainActor
enum CalendarSeasonalContent {
  // 月历定时刷新时复用最近一张图，翻月或换画风不会累计图片。
  private static var lastArtwork: (url: URL, image: NSImage?)?

  struct Poem {
    let verse: String
    let source: String

    init(_ verse: String, _ source: String) {
      self.verse = verse
      self.source = source
    }
  }

  static let artworkAttribution = URL(
    string:
      "https://github.com/gentpan/jieqi.dev/blob/eca6cd19d700d8661b526a4278d0f1d8bded968c/ARTWORK-LICENSE.md"
  )!

  static func artworkURL(
    for highlight: CalendarAlmanacHighlight, style: CalendarPreferences.AlmanacArtworkStyle
  ) -> URL? {
    artworkURL(named: highlight.name, date: highlight.date, style: style)
  }

  static func monthArtworkURL(
    for day: CalendarDay, features: Set<CalendarFeature>, preferences: CalendarPreferences
  ) -> URL? {
    guard preferences.almanacContent.showsArtwork else { return nil }
    return artworkURL(
      named: day.subtitle(features: features), date: day.date,
      style: preferences.almanacArtworkStyle)
  }

  private static func artworkURL(
    named name: String, date: Date, style: CalendarPreferences.AlmanacArtworkStyle
  ) -> URL? {
    let content = contentName(for: name)
    guard let id = artworkIDs[content] else { return nil }
    let style = artworkStyle(style, content: content, date: date)
    return Bundle.module.url(
      forResource: id, withExtension: "webp", subdirectory: "CalendarArtwork/\(style.rawValue)")
  }

  static func artwork(at url: URL) -> NSImage? {
    if let lastArtwork, lastArtwork.url == url { return lastArtwork.image }
    let image = NSImage(contentsOf: url)
    lastArtwork = (url, image)
    return image
  }

  static func artworkStyle(
    _ preference: CalendarPreferences.AlmanacArtworkStyle, for highlight: CalendarAlmanacHighlight
  ) -> CalendarPreferences.AlmanacArtworkStyle {
    artworkStyle(preference, content: contentName(for: highlight.name), date: highlight.date)
  }

  private static func artworkStyle(
    _ preference: CalendarPreferences.AlmanacArtworkStyle, content: String, date: Date
  ) -> CalendarPreferences.AlmanacArtworkStyle {
    guard preference == .random else { return preference }
    let year = CalendarEngine.gregorian().component(.year, from: date)
    // 按节令与年份确定画风，清明假期与节气共用同一画面，重绘和重开也不会换图。
    let seed = "\(year):\(content)"
    let digest = SHA256.hash(data: Data(seed.utf8))
    let styles = CalendarPreferences.AlmanacArtworkStyle.illustrationStyles
    let index = digest.withUnsafeBytes { Int($0[0]) % styles.count }
    return styles[index]
  }

  static func poem(for highlight: CalendarAlmanacHighlight) -> Poem? {
    poems[contentName(for: highlight.name)]
  }

  private static func contentName(for name: String) -> String {
    // 共用插画的日期也共用随机种子，同一假期或时令内不会换图。
    switch name {
    case "清明节": "清明"
    case "冬至节", "一九": "冬至"
    case "北方小年", "南方小年": "小年"
    case "龙头节": "龙抬头"
    case "初伏", "中伏", "末伏": "三伏"
    case "入梅", "出梅": "梅雨"
    case "二九", "四九", "五九", "六九", "七九", "八九", "九九": "三九"
    case "平安夜": "圣诞节"
    default: name
    }
  }

  private static let artworkIDs = [
    "立春": "term-lichun", "雨水": "term-yushui", "惊蛰": "term-jingzhe", "春分": "term-chunfen",
    "清明": "term-qingming", "谷雨": "term-guyu", "立夏": "term-lixia", "小满": "term-xiaoman",
    "芒种": "term-mangzhong", "夏至": "term-xiazhi", "小暑": "term-xiaoshu", "大暑": "term-dashu",
    "立秋": "term-liqiu", "处暑": "term-chushu", "白露": "term-bailu", "秋分": "term-qiufen",
    "寒露": "term-hanlu", "霜降": "term-shuangjiang", "立冬": "term-lidong", "小雪": "term-xiaoxue",
    "大雪": "term-daxue", "冬至": "term-dongzhi", "小寒": "term-xiaohan", "大寒": "term-dahan",
    "元旦": "new-year", "除夕": "new-years-eve", "春节": "spring-festival", "元宵节": "lantern-festival",
    "妇女节": "womens-day", "劳动节": "labour-day", "青年节": "youth-day", "儿童节": "childrens-day",
    "端午节": "dragon-boat", "七夕节": "qixi", "教师节": "teachers-day", "中秋节": "mid-autumn",
    "国庆节": "national-day", "重阳节": "double-ninth", "腊八节": "laba",
    "龙抬头": "dragon-head", "小年": "little-new-year", "上巳节": "shangsi",
    "中元节": "zhongyuan", "三伏": "dog-days", "三九": "nine-cold", "梅雨": "plum-rain",
    "情人节": "valentines-day", "复活节": "easter", "万圣节": "halloween",
    "感恩节": "thanksgiving", "圣诞节": "christmas",
    "世界卫生日": "world-health-day", "世界地球日": "earth-day", "世界读书日": "world-book-day",
    "世界环境日": "world-environment-day", "国际和平日": "international-day-of-peace",
    "植树节": "arbor-day", "建党节": "party-founding-day", "建军节": "army-day",
  ]

  // 古典诗词保留中文原句，落款标注作者及篇名。
  private static let poems: [String: Poem] = [
    "立春": Poem("迟日江山丽，\n春风花草香。", "杜甫《绝句二首》"),
    "雨水": Poem("好雨知时节，\n当春乃发生。", "杜甫《春夜喜雨》"),
    "惊蛰": Poem("微雨众卉新，\n一雷惊蛰始。", "韦应物《观田家》"),
    "春分": Poem("胜日寻芳泗水滨，\n无边光景一时新。", "朱熹《春日》"),
    "清明": Poem("清明时节雨纷纷，\n路上行人欲断魂。", "杜牧《清明》"),
    "谷雨": Poem("春种一粒粟，\n秋收万颗子。", "李绅《悯农二首》"),
    "立夏": Poem("四月清和雨乍晴，\n南山当户转分明。", "司马光《客中初夏》"),
    "小满": Poem("梅子金黄杏子肥，\n麦花雪白菜花稀。", "范成大《四时田园杂兴》"),
    "芒种": Poem("黄梅时节家家雨，\n青草池塘处处蛙。", "赵师秀《约客》"),
    "夏至": Poem("懒摇白羽扇，\n裸袒青林中。", "李白《夏日山中》"),
    "小暑": Poem("小荷才露尖尖角，\n早有蜻蜓立上头。", "杨万里《小池》"),
    "大暑": Poem("接天莲叶无穷碧，\n映日荷花别样红。", "杨万里《晓出净慈寺送林子方》"),
    "立秋": Poem("银烛秋光冷画屏，\n轻罗小扇扑流萤。", "杜牧《秋夕》"),
    "处暑": Poem("明月别枝惊鹊，\n清风半夜鸣蝉。", "辛弃疾《西江月·夜行黄沙道中》"),
    "白露": Poem("蒹葭苍苍，\n白露为霜。", "《诗经·秦风·蒹葭》"),
    "秋分": Poem("自古逢秋悲寂寥，\n我言秋日胜春朝。", "刘禹锡《秋词二首》"),
    "寒露": Poem("野旷天低树，\n江清月近人。", "孟浩然《宿建德江》"),
    "霜降": Poem("停车坐爱枫林晚，\n霜叶红于二月花。", "杜牧《山行》"),
    "立冬": Poem("寒夜客来茶当酒，\n竹炉汤沸火初红。", "杜耒《寒夜》"),
    "小雪": Poem("柴门闻犬吠，\n风雪夜归人。", "刘长卿《逢雪宿芙蓉山主人》"),
    "大雪": Poem("晚来天欲雪，\n能饮一杯无？", "白居易《问刘十九》"),
    "冬至": Poem("天时人事日相催，\n冬至阳生春又来。", "杜甫《小至》"),
    "小寒": Poem("墙角数枝梅，\n凌寒独自开。", "王安石《梅花》"),
    "大寒": Poem("千山鸟飞绝，\n万径人踪灭。", "柳宗元《江雪》"),
    "除夕": Poem("明年岂无年，\n心事恐蹉跎。", "苏轼《守岁》"),
    "春节": Poem("爆竹声中一岁除，\n春风送暖入屠苏。", "王安石《元日》"),
    "元宵节": Poem("东风夜放花千树。\n更吹落、星如雨。", "辛弃疾《青玉案·元夕》"),
    "端午节": Poem("节分端午自谁言，\n万古传闻为屈原。", "文秀《端午》"),
    "七夕节": Poem("两情若是久长时，\n又岂在朝朝暮暮。", "秦观《鹊桥仙》"),
    "中秋节": Poem("但愿人长久，\n千里共婵娟。", "苏轼《水调歌头》"),
    "重阳节": Poem("独在异乡为异客，\n每逢佳节倍思亲。", "王维《九月九日忆山东兄弟》"),
  ]
}
