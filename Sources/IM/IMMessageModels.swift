import UIKit

// MARK: - IM Row Model

enum IMRowItem: Identifiable, Hashable, Sendable {
    case loadingBanner(id: String, text: String, isLoading: Bool)
    case dateDivider(id: String, title: String)
    case message(IMMessage)

    var id: String {
        switch self {
        case let .loadingBanner(id, _, _): id
        case let .dateDivider(id, _): id
        case let .message(msg): msg.id
        }
    }
}

struct IMMessage: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case text
        case codeSnippet(language: String)
        case card(title: String, subtitle: String, accentHex: UInt32)
    }

    let id: String
    let seq: Int
    let senderName: String
    let isOutgoing: Bool
    var text: String
    let timeText: String
    let kind: Kind
    var revision: Int = 0
}

// MARK: - Multi-Width Exact Height Cache

@MainActor
final class IMHeightCache {
    private struct Key: Hashable {
        let id: String
        let widthBucket: Int
        let revision: Int
    }

    private var storage: [Key: CGFloat] = [:]

    func height(for item: IMRowItem, width: CGFloat) -> CGFloat {
        let bucket = Int(width.rounded())
        let rev: Int = switch item {
        case let .message(m): m.revision
        case .dateDivider, .loadingBanner: 0
        }
        let key = Key(id: item.id, widthBucket: bucket, revision: rev)
        if let cached = storage[key] {
            return cached
        }
        let computed = computeHeight(for: item, width: width)
        storage[key] = computed
        return computed
    }

    func removeAll() {
        storage.removeAll(keepingCapacity: true)
    }

    private func computeHeight(for item: IMRowItem, width: CGFloat) -> CGFloat {
        switch item {
        case .loadingBanner:
            return 44
        case .dateDivider:
            return 34
        case let .message(msg):
            return IMMessageBubbleRowView.measureHeight(for: msg, containerWidth: width)
        }
    }
}

// MARK: - Mock 20,000-Message Paginated Repository

final class MockIMRepository: Sendable {
    let totalMessages: Int

    private static let senders = [
        "Alice · iOS 架构",
        "Bob · 引擎组",
        "Carol · AI Agent",
        "David · 后端",
        "Eva · 设计系统"
    ]

    private static let sampleParagraphs = [
        "收到，我这边刚测完 10,000 条数据下 Fenwick Tree 的单行更新耗时，平均不到 0.05ms。",
        "以前用 UITableView 下拉加载历史聊天记录，因为 estimatedRowHeight 不准，每次插在数组头部都会先闪跳一下再弹回去，非常影响手感。",
        "现在 ListViewKit 开启 maintainsVisibleContentPosition 以后，头部 prepend 历史消息会同步计算锚点位移并补偿 contentOffset，哪怕你正在惯性滑动也不会刹停。",
        "长文本测试：现代 AI 聊天流式返回时，如果每来一个 token 就 reloadData 或者走全量 Auto Layout 重排，几千字之后必然掉帧。最佳实践是 33ms 节流合批 + 按段落拆分 + 精确高度缓存（带上 width 和 revision）。\n\n另外旋转屏幕时，只需要立刻重算当前视口内的十几行并锁住锚点，屏幕外几千行标成 pending 延迟分片算即可。",
        "OK，已合并到 main 分支，待会跑一下横竖屏切换和快速回顶压测。",
        "刚刚在 iPhone 17 模拟器上看了下内存占用：虽然列表里加载了几千条消息，但实际挂载在视图树上的 ListRowView 永远只有十几个，复用池非常干净。"
    ]

    private static let codeSnippets: [(String, String)] = [
        ("swift", """
        // 头部插入历史消息并保持原位零闪跳
        listView.maintainsVisibleContentPosition = true
        listView.apply(historyRows + currentRows, animated: false)
        """),
        ("swift", """
        // 3 行核心公式实现通讯录级 Sticky Header
        var pinnedY = max(header.naturalY, topY)
        if let next = nextHeader {
            pinnedY = min(pinnedY, next.naturalY - header.height)
        }
        """)
    ]

    init(totalMessages: Int = 20_000) {
        self.totalMessages = totalMessages
    }

    /// Fetch messages in `[lowerBound, upperBound)` (1-based sequence numbers).
    func fetchPage(endingBeforeSeq endSeq: Int, pageSize: Int) -> (messages: [IMMessage], oldestSeq: Int) {
        let clampedEnd = max(1, min(endSeq, totalMessages + 1))
        let startSeq = max(1, clampedEnd - pageSize)
        guard startSeq < clampedEnd else { return ([], startSeq) }

        var result: [IMMessage] = []
        result.reserveCapacity(clampedEnd - startSeq)

        for seq in startSeq ..< clampedEnd {
            result.append(makeMessage(seq: seq))
        }
        return (result, startSeq)
    }

    func makeMessage(seq: Int) -> IMMessage {
        let isOutgoing = (seq % 3 == 0)
        let sender = isOutgoing ? "我" : Self.senders[seq % Self.senders.count]
        let dayOffset = (totalMessages - seq) / 60
        let minute = (seq * 7) % 1440
        let timeText = String(format: "%02d:%02d", minute / 60, minute % 60)

        let kind: IMMessage.Kind
        let text: String

        if seq % 19 == 0 {
            let snippet = Self.codeSnippets[seq % Self.codeSnippets.count]
            kind = .codeSnippet(language: snippet.0)
            text = snippet.1
        } else if seq % 13 == 0 {
            let colors: [UInt32] = [0x2563EB, 0x059669, 0x7C3AED, 0xEA580C]
            kind = .card(
                title: "性能快照 #\(seq)",
                subtitle: "前 \(dayOffset) 天 · 精确缓存命中 · 零跳动校验",
                accentHex: colors[seq % colors.count]
            )
            text = "附带结构化卡片消息，演示不同高度混排与高速滑动复用。"
        } else {
            kind = .text
            let base = Self.sampleParagraphs[seq % Self.sampleParagraphs.count]
            if seq % 7 == 0 {
                text = "#\(seq) \(base)\n\n补充说明：这是一条双段变高测试消息（用于验证横竖屏切换与头部历史插入时的精确偏移补偿）。"
            } else {
                text = "#\(seq) \(base)"
            }
        }

        return IMMessage(
            id: "msg-\(seq)",
            seq: seq,
            senderName: sender,
            isOutgoing: isOutgoing,
            text: text,
            timeText: timeText,
            kind: kind,
            revision: 0
        )
    }

    /// Build rows with a native top loading row (index 0) and date dividers every 40 messages.
    /// 关键：每次 oldestSeq 变化时更新 top loading row 的 id，避免 ListViewKit 在头部插入后误锚定到第 0 行。
    static func buildRows(
        from messages: [IMMessage],
        oldestLoadedSeq: Int,
        hasMoreHistory: Bool,
        isLoadingHistory: Bool,
        totalInDB: Int
    ) -> [IMRowItem] {
        var rows: [IMRowItem] = []
        rows.reserveCapacity(messages.count + messages.count / 40 + 2)

        if hasMoreHistory {
            rows.append(
                .loadingBanner(
                    id: "top-loading-\(oldestLoadedSeq)",
                    text: isLoadingHistory ? "正在加载历史消息…" : "",
                    isLoading: true
                )
            )
        } else {
            rows.append(.loadingBanner(id: "top-loading-done", text: "已加载全部 \(totalInDB) 条历史消息", isLoading: false))
        }

        var lastBucket: Int?
        for msg in messages {
            let bucket = (msg.seq - 1) / 40
            if bucket != lastBucket {
                lastBucket = bucket
                let daysAgo = max(0, (totalInDB - msg.seq) / 60)
                let label = daysAgo == 0 ? "今天 · 第 \(msg.seq) 条附近" : "\(daysAgo) 天前 · 第 \(msg.seq) 条附近"
                rows.append(.dateDivider(id: "divider-\(bucket)", title: label))
            }
            rows.append(.message(msg))
        }
        return rows
    }
}
