import Foundation

enum StickyListItem: Identifiable, Hashable, Sendable {
    case sectionHeader(SectionHeaderItem)
    case contact(ContactItem)

    var id: String {
        switch self {
        case let .sectionHeader(h): h.id
        case let .contact(c): c.id
        }
    }
}

struct SectionHeaderItem: Identifiable, Hashable, Sendable {
    let id: String
    let key: String
    let title: String
    let count: Int
    let isPinnedSection: Bool
}

struct ContactItem: Identifiable, Hashable, Sendable {
    let id: String
    let sectionKey: String
    let name: String
    let role: String
    let status: String
    let avatarHex: UInt32
    var isPinned: Bool
}

struct SectionHeaderAnchor: Sendable {
    let rowIndex: Int
    let header: SectionHeaderItem
}

enum StickyContactFactory {
    static let letters: [String] = (65 ... 90).compactMap { UnicodeScalar($0).map { String($0) } }

    private static let roles = [
        "iOS 渲染引擎工程师",
        "macOS 客户端架构师",
        "AI Agent 核心研发",
        "底层网络 & 协议专家",
        "交互动效设计师",
        "IM 存储与同步开发"
    ]

    private static let statuses = [
        "在线 · 正在调优 120Hz 滚动帧率",
        "忙碌 · 排查 Fenwick Tree 基准测试",
        "空闲 · 欢迎随时发起协作",
        "在线 · 验证横竖屏无缝锚点"
    ]

    private static let palette: [UInt32] = [
        0x2563EB, 0x7C3AED, 0xDB2777, 0xEA580C, 0x059669, 0x0891B2, 0x4F46E5
    ]

    /// Generates 26 sections x `perSection` contacts (~5,200 items by default).
    static func makeInitialContacts(perSection: Int = 200) -> [ContactItem] {
        var all: [ContactItem] = []
        all.reserveCapacity(letters.count * perSection)

        var globalIndex = 0
        for (secIdx, letter) in letters.enumerated() {
            for i in 1 ... perSection {
                globalIndex += 1
                let isPinned = (secIdx == 0 && i <= 2) || (secIdx == 1 && i == 1)
                let item = ContactItem(
                    id: "contact-\(letter)-\(i)",
                    sectionKey: letter,
                    name: "\(letter)-\(String(format: "%03d", i)) 成员",
                    role: roles[(globalIndex + secIdx) % roles.count],
                    status: statuses[globalIndex % statuses.count],
                    avatarHex: palette[(secIdx + i) % palette.count],
                    isPinned: isPinned
                )
                all.append(item)
            }
        }
        return all
    }

    static func buildList(
        from contacts: [ContactItem],
        includePinnedSectionInList: Bool
    ) -> (items: [StickyListItem], anchors: [SectionHeaderAnchor], pinnedContacts: [ContactItem]) {
        let pinned = contacts.filter(\.isPinned)
        var items: [StickyListItem] = []
        var anchors: [SectionHeaderAnchor] = []
        items.reserveCapacity(contacts.count + letters.count + pinned.count + 4)

        if includePinnedSectionInList, !pinned.isEmpty {
            let header = SectionHeaderItem(
                id: "sec-PIN",
                key: "★",
                title: "★ 已置顶（Pin）",
                count: pinned.count,
                isPinnedSection: true
            )
            anchors.append(SectionHeaderAnchor(rowIndex: items.count, header: header))
            items.append(.sectionHeader(header))
            for c in pinned {
                // Separate row id so pinned copy & alphabetical copy coexist cleanly.
                let copy = ContactItem(
                    id: "pinned-\(c.id)",
                    sectionKey: "★",
                    name: c.name,
                    role: c.role,
                    status: c.status,
                    avatarHex: c.avatarHex,
                    isPinned: true
                )
                items.append(.contact(copy))
            }
        }

        let grouped = Dictionary(grouping: contacts, by: \.sectionKey)
        for letter in letters {
            guard let group = grouped[letter], !group.isEmpty else { continue }
            let header = SectionHeaderItem(
                id: "sec-\(letter)",
                key: letter,
                title: "\(letter) 分区",
                count: group.count,
                isPinnedSection: false
            )
            anchors.append(SectionHeaderAnchor(rowIndex: items.count, header: header))
            items.append(.sectionHeader(header))
            for c in group {
                items.append(.contact(c))
            }
        }

        return (items, anchors, pinned)
    }
}
