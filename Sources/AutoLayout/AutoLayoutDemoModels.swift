import Foundation

enum AutoLayoutRowItem: Identifiable, Hashable, Sendable {
    case topLoading(id: String, text: String, isLoading: Bool)
    case card(AutoLayoutFeedItem)

    var id: String {
        switch self {
        case let .topLoading(id, _, _): id
        case let .card(item): item.id
        }
    }
}

struct AutoLayoutFeedItem: Identifiable, Hashable, Sendable {
    enum MediaStyle: Hashable, Sendable {
        case none
        case wideBanner(title: String, hex: UInt32)
        case tallPreview(title: String, hex: UInt32)
    }

    let id: String
    let index: Int
    let author: String
    let subtitle: String
    let tags: [String]
    var body: String
    let media: MediaStyle
    var isExpanded: Bool
    var likeCount: Int
    var isLiked: Bool
}

enum AutoLayoutDemoFactory {
    private static let authors = [
        ("林清 · iOS 团队", "刚刚 · Auto Layout Self-Sizing"),
        ("周扬 · 引擎架构", "3 分钟前 · ListViewKit 原型测高"),
        ("陈墨 · 交互体验", "12 分钟前 · 动态展开动画"),
        ("苏晚 · AI 客户端", "28 分钟前 · 复用与缓存验证")
    ]

    private static let tagPool = [
        ["AutoLayout", "Self-Sizing"],
        ["ListViewKit", "零手算高度", "缓存命中"],
        ["iOS 17+", "120Hz", "UIStackView"],
        ["展开动画", "动态约束"]
    ]

    private static let bodies = [
        "这条卡片完全没有写 .height { ... } 闭包，全部交给 ListViewKit 内置的隐藏 prototype 视图 + systemLayoutSizeFitting 自动撑大！",
        "点击下方的「展开全文」按钮，会修改 UILabel 的 numberOfLines，并调用 listView.invalidateLayout(forRowsWith: [id], animated: true)。你可以观察到下方所有卡片平滑让位，而无需自己算一行 frame。\n\n同时注意看顶部的「AutoLayout 测量次数」统计：首次滑过时每条 Row 只会触发一次 context.purpose == .measurement，往回滚动时直接命中 Fenwick Tree 高度缓存，测量次数不会再增加！\n\n这说明在常规复杂信息流卡片场景下，完全可以放心用 Auto Layout / SnapKit 写界面，只有在极高频 33ms AI 流式吐字气泡上才需要按需切手动算高。",
        "多图/无图动态约束复用演示：有些卡片带 16:9 横幅，有些带更高预览图，有些完全无图。在 configure() 中通过显式切换 isHidden / 约束常量，确保同一个隐藏 prototype 测完一条后不会串高度到下一条。",
        "旋转屏幕测试（模拟器按 ⌘ + ← / →）：宽度变化后，ListViewKit 会自动标脏屏幕外高度，仅同步重测眼前这几条 Auto Layout 卡片并锁定阅读锚点。"
    ]

    static func makeItems(range: ClosedRange<Int>) -> [AutoLayoutFeedItem] {
        var result: [AutoLayoutFeedItem] = []
        result.reserveCapacity(range.count)

        for i in range {
            let authorInfo = authors[abs(i) % authors.count]
            let tags = tagPool[abs(i) % tagPool.count]
            let body = "#\(i) " + bodies[abs(i) % bodies.count]

            let media: AutoLayoutFeedItem.MediaStyle
            if abs(i) % 5 == 0 {
                media = .tallPreview(title: "4:3 动态高度媒资块 #\(i)", hex: 0x7C3AED)
            } else if abs(i) % 3 == 0 {
                media = .wideBanner(title: "16:9 横幅卡片块 #\(i)", hex: 0x2563EB)
            } else {
                media = .none
            }

            result.append(
                AutoLayoutFeedItem(
                    id: "al-\(i)",
                    index: i,
                    author: authorInfo.0,
                    subtitle: authorInfo.1,
                    tags: tags,
                    body: body,
                    media: media,
                    isExpanded: false,
                    likeCount: (abs(i) * 13) % 98 + 1,
                    isLiked: false
                )
            )
        }
        return result
    }

    static func makeItems(count: Int = 2_000) -> [AutoLayoutFeedItem] {
        guard count > 0 else { return [] }
        return makeItems(range: 1 ... count)
    }
}
