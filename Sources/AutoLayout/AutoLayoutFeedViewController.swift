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
    private let totalInDB = 10_000
    /// 默认初始展示最后 80 条（#9921 ~ #10000），滑到顶部即可直接下拉一次性插入一大批历史卡片
    private var oldestLoadedIndex = 9_921
    private var items: [AutoLayoutFeedItem] = AutoLayoutDemoFactory.makeItems(range: 9_921 ... 10_000)
    private var pullBatchSize = 300
    private var isLoadingHistory = false
    private var prototypeMeasureCount = 0
    private var lastBatchTip = "无感自动头插300条"
    private var hasInitialScrolled = false

    private let listView = AutoLayoutObservableListView()
    private let pullControl = PullToLoadHistoryControl()
    private let statsHUD = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "AutoLayout 撑大"
        view.backgroundColor = .systemGroupedBackground

        setupNav()
        setupViews()

        listView.apply(items, animated: false)
        pullControl.setHasMoreData(oldestLoadedIndex > 1)
        updateHUD()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasInitialScrolled, !items.isEmpty {
            hasInitialScrolled = true
            // 默认停在底部最新卡片，方便向上翻触发无感头插（和 IM 方向一致）
            listView.scrollToBottom(animated: false)
        }
    }

    private func setupNav() {
        let menu = UIMenu(title: "AutoLayout 加载模式 & 测试", children: [
            UIAction(title: "无感模式（默认：滑近顶自动头插）", image: UIImage(systemName: "sparkles")) { [weak self] _ in
                self?.setTriggerMode(.seamlessAuto)
            },
            UIAction(title: "手动下拉模式（对比：拉到顶松手触发）", image: UIImage(systemName: "hand.draw")) { [weak self] _ in
                self?.setTriggerMode(.manualPull)
            },
            UIAction(title: "每次头插 300 条历史（默认）", image: UIImage(systemName: "arrow.down.circle")) { [weak self] _ in
                self?.setPullBatchSize(300)
            },
            UIAction(title: "每次头插 1,000 条历史（大批量）", image: UIImage(systemName: "arrow.down.circle.fill")) { [weak self] _ in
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
            title: "模式",
            image: UIImage(systemName: "wand.and.stars"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setTriggerMode(_ mode: PullToLoadHistoryControl.TriggerMode) {
        pullControl.mode = mode
        lastBatchTip = mode == .seamlessAuto
            ? "无感自动插\(pullBatchSize)条"
            : "手动下拉插\(pullBatchSize)条"
        updateHUD()
    }

    private func setPullBatchSize(_ size: Int) {
        pullBatchSize = size
        pullControl.batchCountText = "\(size)"
        setTriggerMode(pullControl.mode)
    }

    private func resetData() {
        pullControl.endLoadingWithoutJump()
        isLoadingHistory = false
        prototypeMeasureCount = 0
        oldestLoadedIndex = 9_921
        items = AutoLayoutDemoFactory.makeItems(range: 9_921 ... totalInDB)
        pullControl.setHasMoreData(true)
        setTriggerMode(pullControl.mode)
        listView.apply(items, animated: false)
        listView.layoutIfNeeded()
        listView.scrollToBottom(animated: false)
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
        // 关键：Auto Layout 自适配模式下同样开启 maintainsVisibleContentPosition，头部一次性插几百条后原地不动
        listView.maintainsVisibleContentPosition = true
        listView.preparationRange = .viewports(ahead: 1.0, behind: 0.5)
        listView.estimatedRowHeight = 160
        listView.topInset = 6
        listView.bottomInset = 12

        pullControl.batchCountText = "\(pullBatchSize)"
        pullControl.attach(to: listView)
        pullControl.onTrigger = { [weak self] in
            self?.triggerPullLoadHistory()
        }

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
            guard let self else { return }
            self.pullControl.handleScrollUpdate(allowAutoTrigger: self.hasInitialScrolled)
            self.updateHUD()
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

    private func triggerPullLoadHistory() {
        guard !isLoadingHistory, oldestLoadedIndex > 1 else {
            pullControl.endLoadingWithoutJump()
            return
        }
        isLoadingHistory = true
        let anchorIndex = oldestLoadedIndex
        let startIndex = max(1, anchorIndex - pullBatchSize)
        updateHUD()

        // 模拟网络拉取一大批历史数据（0.45s），后台构造后主线程一次性插入头部，并保持原卡片纹丝不动
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.45) { [weak self] in
            let batch = AutoLayoutDemoFactory.makeItems(range: startIndex ... (anchorIndex - 1))
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingHistory = false
                // 1. 先无动画收起顶部 loading 悬停 inset 并回补 offset
                self.pullControl.endLoadingWithoutJump()
                // 2. 同一帧一次性插入一大批 AutoLayout 卡片到头部，保持原位不跳
                self.items.insert(contentsOf: batch, at: 0)
                self.oldestLoadedIndex = startIndex
                self.pullControl.setHasMoreData(self.oldestLoadedIndex > 1)
                self.lastBatchTip = "头插+\(batch.count) · 仍停#\(anchorIndex)"

                self.listView.apply(self.items, animated: false)
                self.updateHUD()
            }
        }
    }

    private func updateHUD() {
        let mounted = listView.visibleRowViews.count
        statsHUD.text = "共\(items.count) · 挂载\(mounted) · AL测高\(prototypeMeasureCount) · \(lastBatchTip)"
    }
}
