import ListViewKit
import UIKit

final class AutoLayoutObservableListView: ListView<AutoLayoutRowItem> {
    var onLayoutTick: (() -> Void)?

    override func layoutContent() {
        super.layoutContent()
        onLayoutTick?()
    }
}

final class AutoLayoutFeedViewController: UIViewController {
    private let totalInDB = 10_000
    /// 默认初始展示最后 80 条（#9921 ~ #10000），停在底部，往上滑到顶部露出菊花即自动头插一大批历史卡片
    private var oldestLoadedIndex = 9_921
    private var cards: [AutoLayoutFeedItem] = AutoLayoutDemoFactory.makeItems(range: 9_921 ... 10_000)
    private var pullBatchSize = 300
    private var isLoadingHistory = false
    private var isScrollingToTopByStatusBar = false
    private var prototypeMeasureCount = 0
    private var lastBatchTip = "滑到顶见菊花即插300条"
    private var hasInitialScrolled = false

    private let listView = AutoLayoutObservableListView()
    private let statsHUD = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "AutoLayout 撑大"
        view.backgroundColor = .systemGroupedBackground

        setupNav()
        setupViews()

        applyCurrentRows(animated: false)
        updateHUD()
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

        if !hasInitialScrolled, !listView.content.isEmpty, listView.bounds.height > 0 {
            hasInitialScrolled = true
            listView.scrollToBottom(animated: false)
        }
    }

    private func setupNav() {
        let menu = UIMenu(title: "AutoLayout 历史加载 & 自适配测试", children: [
            UIAction(title: "每次到顶插 300 条历史（默认）", image: UIImage(systemName: "arrow.down.circle")) { [weak self] _ in
                self?.setPullBatchSize(300)
            },
            UIAction(title: "每次到顶插 1,000 条历史（大批量）", image: UIImage(systemName: "arrow.down.circle.fill")) { [weak self] _ in
                self?.setPullBatchSize(1_000)
            },
            UIAction(title: "展开当前屏幕前 3 条卡片（带动画）", image: UIImage(systemName: "arrow.up.and.down.text.horizontal")) { [weak self] _ in
                self?.toggleExpandVisibleFirst()
            },
            UIAction(title: "重置为 80 条并回到底部", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.resetData()
            }
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "测试",
            image: UIImage(systemName: "wand.and.stars"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setPullBatchSize(_ size: Int) {
        pullBatchSize = size
        lastBatchTip = "滑到顶见菊花即插\(size)条"
        updateHUD()
    }

    private func resetData() {
        isLoadingHistory = false
        prototypeMeasureCount = 0
        oldestLoadedIndex = 9_921
        cards = AutoLayoutDemoFactory.makeItems(range: 9_921 ... totalInDB)
        lastBatchTip = "滑到顶见菊花即插\(pullBatchSize)条"
        hasInitialScrolled = false
        applyCurrentRows(animated: false)
        listView.layoutIfNeeded()
        listView.scrollToBottom(animated: false)
        hasInitialScrolled = true
        updateHUD()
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
        listView.delegate = self
        // 关键：Auto Layout 自适配模式下同样开启 maintainsVisibleContentPosition，滑到顶菊花插几百条后原地不动
        listView.maintainsVisibleContentPosition = true
        listView.preparationRange = .viewports(ahead: 1.0, behind: 0.5)
        listView.estimatedRowHeight = 160
        listView.topInset = 6
        listView.bottomInset = 12

        // 卡片完全不写 .height { ... }！走 ListViewKit 内置 Auto Layout Self-Sizing
        listView.rows { [weak self] in
            ListRow(IMLoadingBannerRowView.self)
                .when {
                    if case .topLoading = $0 { return true }
                    return false
                }
                .height { _, _ in 44 }
                .configure { view, item, _ in
                    if case let .topLoading(_, text, isLoading) = item {
                        view.configure(text: text, isLoading: isLoading)
                    }
                }

            ListRow(AutoLayoutCardRowView.self)
                .when {
                    if case .card = $0 { return true }
                    return false
                }
                .estimatedHeight(160)
                .configure { [weak self] view, row, context in
                    guard case let .card(item) = row else { return }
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
            self?.handleListLayoutTick()
        }

        view.addSubview(statsHUD)
        view.addSubview(listView)
    }

    // MARK: - Top Spinner Auto-Trigger (WeChat / Telegram Style)

    private func handleListLayoutTick() {
        checkTopSpinnerTriggerIfNeeded()
        updateHUD()
    }

    private func checkTopSpinnerTriggerIfNeeded() {
        // 只要正常滑到顶部让第 0 行菊花露进屏幕，无需往下硬拖，立刻自动加载并锁原位头插
        // 关键：点击状态栏 scrollsToTop 动画飞行途中禁止提前触发，等停稳在顶部再触发一次，防止被系统滚顶动画二次拽回 y=0
        guard hasInitialScrolled,
              !isLoadingHistory,
              !isScrollingToTopByStatusBar,
              oldestLoadedIndex > 1,
              listView.indicesForVisibleRows.first == 0 else {
            return
        }
        triggerLoadOlderHistory()
    }

    private func triggerLoadOlderHistory() {
        guard !isLoadingHistory, oldestLoadedIndex > 1 else { return }
        isLoadingHistory = true
        let anchorIndex = oldestLoadedIndex
        let startIndex = max(1, anchorIndex - pullBatchSize)
        lastBatchTip = "顶部菊花加载中(+\(anchorIndex - startIndex))…"
        updateHUD()

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) { [weak self] in
            let batch = AutoLayoutDemoFactory.makeItems(range: startIndex ... (anchorIndex - 1))
            DispatchQueue.main.async {
                guard let self else { return }
                if !self.listView.isDragging, !self.listView.isDecelerating {
                    self.listView.cancelCurrentScrolling()
                }
                self.cards.insert(contentsOf: batch, at: 0)
                self.oldestLoadedIndex = startIndex
                self.isLoadingHistory = false
                self.lastBatchTip = "已插+\(batch.count) · 仍停#\(anchorIndex)"

                self.applyCurrentRows(animated: false)
                self.updateHUD()
            }
        }
    }

    private func applyCurrentRows(animated: Bool) {
        var rows: [AutoLayoutRowItem] = []
        rows.reserveCapacity(cards.count + 1)

        if oldestLoadedIndex > 1 {
            // 关键：每次加载后更换第 0 行菊花的 ID，确保 ListViewKit 精准锁死原卡片（如 #9921）而不误锁第 0 行
            rows.append(.topLoading(id: "al-loading-\(oldestLoadedIndex)", text: "", isLoading: true))
        } else {
            rows.append(.topLoading(id: "al-loading-done", text: "已加载全部 \(totalInDB) 条 AutoLayout 卡片", isLoading: false))
        }
        rows.append(contentsOf: cards.map { .card($0) })
        listView.apply(rows, animated: animated)
    }

    // MARK: - Card Actions

    private func toggleExpand(itemID: String) {
        guard let idx = cards.firstIndex(where: { $0.id == itemID }) else { return }
        cards[idx].isExpanded.toggle()
        let updated = cards[idx]
        _ = listView.update(.card(updated))
        listView.invalidateLayout(forRowsWith: [updated.id], animated: true)
        updateHUD()
    }

    private func toggleLike(itemID: String) {
        guard let idx = cards.firstIndex(where: { $0.id == itemID }) else { return }
        cards[idx].isLiked.toggle()
        cards[idx].likeCount += cards[idx].isLiked ? 1 : -1
        _ = listView.update(.card(cards[idx]))
    }

    private func toggleExpandVisibleFirst() {
        let visible = listView.indicesForVisibleRows
        var changedIDs: [String] = []
        for rowIdx in visible where listView.content.indices.contains(rowIdx) {
            guard case let .card(card) = listView.content[rowIdx],
                  let cardIdx = cards.firstIndex(where: { $0.id == card.id }) else { continue }
            cards[cardIdx].isExpanded.toggle()
            _ = listView.update(.card(cards[cardIdx]))
            changedIDs.append(card.id)
            if changedIDs.count >= 3 { break }
        }
        if !changedIDs.isEmpty {
            listView.invalidateLayout(forRowsWith: changedIDs, animated: true)
        }
        updateHUD()
    }

    private func updateHUD() {
        let mounted = listView.visibleRowViews.count
        statsHUD.text = "共\(cards.count) · 挂载\(mounted) · AL测高\(prototypeMeasureCount) · \(lastBatchTip)"
    }
}

extension AutoLayoutFeedViewController: UIScrollViewDelegate {
    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        isScrollingToTopByStatusBar = true
        return true
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        isScrollingToTopByStatusBar = false
        checkTopSpinnerTriggerIfNeeded()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isScrollingToTopByStatusBar = false
    }
}
