import ListViewKit
import UIKit

final class AutoLayoutObservableListView: ListView<AutoLayoutFeedItem> {
    var onLayoutTick: (() -> Void)?

    override func layoutContent() {
        super.layoutContent()
        onLayoutTick?()
    }
}

final class AutoLayoutFeedViewController: UIViewController {
    private var items: [AutoLayoutFeedItem] = AutoLayoutDemoFactory.makeItems(count: 2_000)
    private var nextPrependIndex = 0
    private var prototypeMeasureCount = 0

    private let listView = AutoLayoutObservableListView()
    private let statsHUD = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "AutoLayout 撑大 (2000)"
        view.backgroundColor = .systemGroupedBackground

        setupNav()
        setupViews()

        listView.apply(items, animated: false)
        updateHUD()
    }

    private func setupNav() {
        let menu = UIMenu(title: "AutoLayout 自适配测试", children: [
            UIAction(title: "头部插入 20 条（保持当前位置）", image: UIImage(systemName: "text.insert")) { [weak self] _ in
                self?.prependBatch(count: 20)
            },
            UIAction(title: "随机展开前 3 条卡片（带动画）", image: UIImage(systemName: "arrow.up.and.down.text.horizontal")) { [weak self] _ in
                self?.toggleExpandVisibleFirst()
            },
            UIAction(title: "清零测量计数器", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.prototypeMeasureCount = 0
                self?.updateHUD()
            }
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "测试",
            image: UIImage(systemName: "wand.and.stars"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setupViews() {
        statsHUD.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        statsHUD.textColor = .secondaryLabel
        statsHUD.backgroundColor = UIColor.secondarySystemGroupedBackground
        statsHUD.textAlignment = .center
        statsHUD.layer.cornerRadius = 10
        statsHUD.layer.cornerCurve = .continuous
        statsHUD.clipsToBounds = true

        listView.backgroundColor = .systemGroupedBackground
        listView.maintainsVisibleContentPosition = true
        listView.preparationRange = .viewports(ahead: 1.0, behind: 0.5)
        listView.estimatedRowHeight = 160
        listView.topInset = 6
        listView.bottomInset = 12

        // 关键：不写 .height { ... }！完全交给 ListViewKit 内置 Auto Layout Self-Sizing 撑大
        listView.rows { [weak self] in
            ListRow(AutoLayoutCardRowView.self)
                .estimatedHeight(160)
                .configure { [weak self] view, item, context in
                    let isMeasuring = (context.purpose == .measurement)
                    if isMeasuring {
                        self?.prototypeMeasureCount += 1
                    }
                    view.configure(
                        with: item,
                        isMeasuring: isMeasuring,
                        onToggleExpand: { [weak self] in
                            self?.toggleExpand(itemID: item.id)
                        },
                        onToggleLike: { [weak self] in
                            self?.toggleLike(itemID: item.id)
                        }
                    )
                }
        }

        listView.onLayoutTick = { [weak self] in
            self?.updateHUD()
        }

        view.addSubview(statsHUD)
        view.addSubview(listView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        statsHUD.frame = CGRect(x: 12, y: safe.top + 4, width: view.bounds.width - 24, height: 24)
        listView.frame = CGRect(
            x: 0,
            y: statsHUD.frame.maxY + 4,
            width: view.bounds.width,
            height: max(0, view.bounds.height - safe.bottom - (statsHUD.frame.maxY + 4))
        )
    }

    // MARK: - Actions

    private func toggleExpand(itemID: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[idx].isExpanded.toggle()
        let updated = items[idx]
        _ = listView.update(updated)
        // 通知 ListViewKit 用 Auto Layout 重新测量这一行，并平滑推开下方所有卡片
        listView.invalidateLayout(forRowsWith: [updated.id], animated: true)
        updateHUD()
    }

    private func toggleLike(itemID: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[idx].isLiked.toggle()
        items[idx].likeCount += items[idx].isLiked ? 1 : -1
        _ = listView.update(items[idx])
    }

    private func toggleExpandVisibleFirst() {
        let visible = listView.indicesForVisibleRows
        let targets = Array(visible.prefix(3))
        var changedIDs: [String] = []
        for idx in targets where items.indices.contains(idx) {
            items[idx].isExpanded.toggle()
            _ = listView.update(items[idx])
            changedIDs.append(items[idx].id)
        }
        if !changedIDs.isEmpty {
            listView.invalidateLayout(forRowsWith: changedIDs, animated: true)
        }
        updateHUD()
    }

    private func prependBatch(count: Int) {
        var batch: [AutoLayoutFeedItem] = []
        batch.reserveCapacity(count)
        for _ in 0 ..< count {
            nextPrependIndex -= 1
            batch.append(
                AutoLayoutFeedItem(
                    id: "al-prepend-\(nextPrependIndex)",
                    index: nextPrependIndex,
                    author: "历史插入 · AutoLayout",
                    subtitle: "头部 prepend 测试",
                    tags: ["Prepend", "Self-Sizing"],
                    body: "第 \(nextPrependIndex) 条头部插入的 Auto Layout 自适配卡片。即使没有手动算高，插入后当前屏幕内容依然锁死不闪跳。",
                    media: abs(nextPrependIndex) % 2 == 0
                        ? .wideBanner(title: "历史横幅 \(nextPrependIndex)", hex: 0x059669)
                        : .none,
                    isExpanded: false,
                    likeCount: 7,
                    isLiked: false
                )
            )
        }
        items.insert(contentsOf: batch, at: 0)
        listView.apply(items, animated: false)
        updateHUD()
    }

    private func updateHUD() {
        let visible = listView.indicesForVisibleRows
        let rangeText = visible.isEmpty ? "-" : "\(visible.first!)..\(visible.last!)"
        let mounted = listView.visibleRowViews.count
        statsHUD.text = "共 \(items.count) · 可见 \(rangeText) · 挂载 \(mounted) · AL测高次数 \(prototypeMeasureCount)"
    }
}
