import ListViewKit
import UIKit

/// Subclass of ListView exposing layout/scroll callbacks cleanly without overriding UIScrollViewDelegate internals.
final class IMChatListView: ListView<IMRowItem> {
    var onLayoutUpdate: (() -> Void)?

    override func layoutContent() {
        super.layoutContent()
        onLayoutUpdate?()
    }
}

final class IMChatViewController: UIViewController {
    private let repository = MockIMRepository(totalMessages: 20_000)
    private let heightCache = IMHeightCache()
    private let listView = IMChatListView()

    // Data state
    private var loadedMessages: [IMMessage] = []
    private var oldestLoadedSeq: Int = 20_001
    private var nextNewSeq: Int = 20_001
    private var isLoadingHistory = false
    private var hasInitialScrolledToBottom = false
    /// 每次下拉一次性往头部插入的历史条数（默认 300 条，可切 100 / 300 / 1000）
    private var pullBatchSize = 300
    private var lastBatchTip: String = "无感模式 · 滑近顶自动头插300条"

    private let pullControl = PullToLoadHistoryControl()

    // Telegram-style floating date pill (shows on scroll, fades out after 1.2s idle)
    private let floatingDatePill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let floatingDateLabel = UILabel()
    private var hideDatePillTask: Task<Void, Never>?
    private var lastScrollOffsetY: CGFloat = 0

    // Streaming AI reply simulation
    private var streamTask: Task<Void, Never>?
    private var streamingMessageID: String?
    private var streamRemainingWords: [String] = []
    private var isPinnedToBottom = true

    // UI Chrome
    private let statsHUD = UILabel()
    private let jumpBottomButton = UIButton(type: .system)
    private let composerBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let inputField = UITextField()
    private let streamButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .system)

    private var keyboardHeight: CGFloat = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "IM 海量分页聊天"
        view.backgroundColor = .systemBackground

        setupNavigationBar()
        setupListView()
        setupHUD()
        setupComposer()
        setupKeyboardNotifications()

        loadInitialPage(count: 80)
    }

    deinit {
        streamTask?.cancel()
        hideDatePillTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup

    private func setupNavigationBar() {
        let menu = UIMenu(title: "历史加载模式 & 压测", children: [
            UIAction(
                title: "无感模式（默认：滑近顶自动头插，不松手）",
                image: UIImage(systemName: "sparkles")
            ) { [weak self] _ in
                self?.setTriggerMode(.seamlessAuto)
            },
            UIAction(
                title: "手动下拉模式（对比：拉到顶松手触发）",
                image: UIImage(systemName: "hand.draw")
            ) { [weak self] _ in
                self?.setTriggerMode(.manualPull)
            },
            UIAction(
                title: "每次头插 300 条历史（默认）",
                image: UIImage(systemName: "arrow.down.circle")
            ) { [weak self] _ in
                self?.setPullBatchSize(300)
            },
            UIAction(
                title: "每次头插 1,000 条历史（大批量）",
                image: UIImage(systemName: "arrow.down.circle.fill")
            ) { [weak self] _ in
                self?.setPullBatchSize(1_000)
            },
            UIAction(title: "一次性灌入 5,000 条压测", image: UIImage(systemName: "bolt.fill")) { [weak self] _ in
                self?.loadInitialPage(count: 5_000)
            },
            UIAction(title: "重置为 80 条（方便快速测顶）", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.loadInitialPage(count: 80)
            }
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "模式",
            image: UIImage(systemName: "slider.horizontal.3"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setTriggerMode(_ mode: PullToLoadHistoryControl.TriggerMode) {
        pullControl.mode = mode
        lastBatchTip = mode == .seamlessAuto
            ? "无感模式 · 滑近顶自动插\(pullBatchSize)条"
            : "手动下拉模式 · 拉顶松手插\(pullBatchSize)条"
        updateHUD()
    }

    private func setPullBatchSize(_ size: Int) {
        pullBatchSize = size
        pullControl.batchCountText = "\(size)"
        setTriggerMode(pullControl.mode)
    }

    private func setupListView() {
        listView.backgroundColor = .systemBackground
        listView.keyboardDismissMode = .interactive
        // 核心特性：头部一次性插入大量历史消息时，自动锚定当前可视行并零闪跳补偿 contentOffset
        listView.maintainsVisibleContentPosition = true
        listView.preparationRange = .viewports(ahead: 1.5, behind: 0.75)
        listView.estimatedRowHeight = 84
        listView.topInset = 8
        listView.bottomInset = 12

        pullControl.batchCountText = "\(pullBatchSize)"
        pullControl.attach(to: listView)
        pullControl.onTrigger = { [weak self] in
            self?.triggerLoadOlderHistory()
        }

        listView.rows { [weak self] in
            ListRow(IMLoadingBannerRowView.self)
                .when {
                    if case .loadingBanner = $0 { return true }
                    return false
                }
                .height { _, _ in 44 }
                .configure { view, item, _ in
                    if case let .loadingBanner(_, text, isLoading) = item {
                        view.configure(text: text, isLoading: isLoading)
                    }
                }

            ListRow(IMDateDividerRowView.self)
                .when {
                    if case .dateDivider = $0 { return true }
                    return false
                }
                .height { _, _ in 34 }
                .configure { view, item, _ in
                    if case let .dateDivider(_, title) = item {
                        view.configure(title: title)
                    }
                }

            ListRow(IMMessageBubbleRowView.self)
                .when {
                    if case .message = $0 { return true }
                    return false
                }
                .estimatedHeight(88)
                .height { [weak self] item, context in
                    self?.heightCache.height(for: item, width: context.width) ?? 88
                }
                .configure { view, item, _ in
                    if case let .message(msg) = item {
                        view.configure(with: msg)
                    }
                }
        }

        listView.onLayoutUpdate = { [weak self] in
            self?.handleListLayoutDidUpdate()
        }

        view.addSubview(listView)
    }

    private func setupHUD() {
        statsHUD.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        statsHUD.textColor = .secondaryLabel
        statsHUD.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)
        statsHUD.textAlignment = .center
        statsHUD.layer.cornerRadius = 12
        statsHUD.layer.cornerCurve = .continuous
        statsHUD.clipsToBounds = true
        view.addSubview(statsHUD)

        // Telegram-style floating date pill
        floatingDatePill.layer.cornerRadius = 13
        floatingDatePill.layer.cornerCurve = .continuous
        floatingDatePill.clipsToBounds = true
        floatingDatePill.alpha = 0
        floatingDatePill.isUserInteractionEnabled = false
        floatingDateLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        floatingDateLabel.textColor = .label
        floatingDateLabel.textAlignment = .center
        floatingDatePill.contentView.addSubview(floatingDateLabel)
        view.addSubview(floatingDatePill)

        var config = UIButton.Configuration.filled()
        config.title = "回到底部"
        config.image = UIImage(systemName: "arrow.down")
        config.imagePadding = 5
        config.cornerStyle = .capsule
        config.baseBackgroundColor = .systemBlue
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
        jumpBottomButton.configuration = config
        jumpBottomButton.isHidden = true
        jumpBottomButton.addTarget(self, action: #selector(scrollToBottomTapped), for: .touchUpInside)
        view.addSubview(jumpBottomButton)
    }

    private func setupComposer() {
        inputField.placeholder = "输入消息，或点右侧体验 AI 流式吐字..."
        inputField.borderStyle = .roundedRect
        inputField.font = .systemFont(ofSize: 15)
        inputField.returnKeyType = .send
        inputField.addTarget(self, action: #selector(sendMessageTapped), for: .editingDidEndOnExit)

        streamButton.setImage(UIImage(systemName: "sparkles"), for: .normal)
        streamButton.tintColor = .systemPurple
        streamButton.addTarget(self, action: #selector(toggleStreamingDemo), for: .touchUpInside)

        sendButton.setImage(UIImage(systemName: "paperplane.fill"), for: .normal)
        sendButton.tintColor = .systemBlue
        sendButton.addTarget(self, action: #selector(sendMessageTapped), for: .touchUpInside)

        composerBar.contentView.addSubview(inputField)
        composerBar.contentView.addSubview(streamButton)
        composerBar.contentView.addSubview(sendButton)
        view.addSubview(composerBar)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        let composerH: CGFloat = 54
        let bottomOffset = keyboardHeight > 0 ? keyboardHeight : safe.bottom

        composerBar.frame = CGRect(
            x: 0,
            y: view.bounds.height - bottomOffset - composerH,
            width: view.bounds.width,
            height: composerH
        )

        let btnW: CGFloat = 36
        sendButton.frame = CGRect(x: composerBar.bounds.width - btnW - 10, y: 9, width: btnW, height: 36)
        streamButton.frame = CGRect(x: sendButton.frame.minX - btnW - 4, y: 9, width: btnW, height: 36)
        inputField.frame = CGRect(x: 12, y: 9, width: streamButton.frame.minX - 20, height: 36)

        statsHUD.frame = CGRect(
            x: 12,
            y: safe.top + 4,
            width: view.bounds.width - 24,
            height: 24
        )

        listView.frame = CGRect(
            x: 0,
            y: statsHUD.frame.maxY + 4,
            width: view.bounds.width,
            height: max(0, composerBar.frame.minY - (statsHUD.frame.maxY + 4))
        )

        layoutFloatingDatePill()

        let jumpSize = jumpBottomButton.sizeThatFits(CGSize(width: 160, height: 36))
        jumpBottomButton.frame = CGRect(
            x: view.bounds.width - jumpSize.width - 14,
            y: composerBar.frame.minY - jumpSize.height - 12,
            width: jumpSize.width,
            height: jumpSize.height
        )

        if !hasInitialScrolledToBottom, !listView.content.isEmpty, listView.bounds.height > 0 {
            hasInitialScrolledToBottom = true
            listView.scrollToBottom(animated: false)
        }
    }

    // MARK: - Pagination & History Prepend

    private func loadInitialPage(count: Int) {
        stopStreaming()
        heightCache.removeAll()
        isLoadingHistory = false
        hasInitialScrolledToBottom = false
        pullControl.endLoadingWithoutJump()

        let page = repository.fetchPage(endingBeforeSeq: repository.totalMessages + 1, pageSize: count)
        loadedMessages = page.messages
        oldestLoadedSeq = page.oldestSeq
        nextNewSeq = repository.totalMessages + 1
        pullControl.setHasMoreData(oldestLoadedSeq > 1)
        lastBatchTip = "最顶 #\(oldestLoadedSeq) · 下拉插 \(pullBatchSize) 条"

        applyCurrentRows(animated: false)
        listView.layoutIfNeeded()
        listView.scrollToBottom(animated: false)
        isPinnedToBottom = true
        updateHUD()
    }

    private func triggerLoadOlderHistory() {
        guard !isLoadingHistory, oldestLoadedSeq > 1 else {
            pullControl.endLoadingWithoutJump()
            return
        }
        isLoadingHistory = true
        let anchorSeqBefore = oldestLoadedSeq
        let batchSize = pullBatchSize
        let repo = repository
        updateHUD()

        // 模拟网络拉取一大批历史数据（0.45s），然后一次性插入数组头部并保持原位置零闪跳
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.45) { [weak self] in
            let page = repo.fetchPage(endingBeforeSeq: anchorSeqBefore, pageSize: batchSize)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingHistory = false

                // 关键两步在同一帧完成：
                // 1. 先无动画收起顶部 loading 悬停 inset 并回补 offset（当前画面纹丝不动）
                self.pullControl.endLoadingWithoutJump()
                // 2. 紧接着把一大批历史数据一次性插入头部，maintainsVisibleContentPosition 自动锁死原位置
                self.loadedMessages.insert(contentsOf: page.messages, at: 0)
                self.oldestLoadedSeq = page.oldestSeq
                self.pullControl.setHasMoreData(self.oldestLoadedSeq > 1)
                self.lastBatchTip = "已头插 +\(page.messages.count) 条 · 仍停在 #\(anchorSeqBefore)"

                self.applyCurrentRows(animated: false)
                self.updateHUD()
            }
        }
    }

    private func applyCurrentRows(animated: Bool) {
        let rows = MockIMRepository.buildRows(
            from: loadedMessages,
            hasMoreHistory: oldestLoadedSeq > 1,
            totalInDB: repository.totalMessages
        )
        listView.apply(rows, animated: animated)
    }

    // MARK: - Scroll State, Pull-to-Load & Floating Date Pill

    private func handleListLayoutDidUpdate() {
        pullControl.handleScrollUpdate(allowAutoTrigger: hasInitialScrolledToBottom)

        let maxOffsetY = max(0, listView.contentSize.height - listView.bounds.height + listView.adjustedContentInset.bottom)
        let distanceToBottom = maxOffsetY - listView.contentOffset.y
        isPinnedToBottom = distanceToBottom < 48
        jumpBottomButton.isHidden = isPinnedToBottom

        let currentOffsetY = listView.contentOffset.y
        let moved = abs(currentOffsetY - lastScrollOffsetY) > 1.0
        lastScrollOffsetY = currentOffsetY

        // 滚动时浮现日期胶囊，停止 1.2s 后淡出
        if hasInitialScrolledToBottom, moved, (listView.isDragging || listView.isDecelerating) {
            updateFloatingDatePill()
        }

        updateHUD()
    }

    private func updateFloatingDatePill() {
        guard let firstVisible = listView.indicesForVisibleRows.first,
              listView.content.indices.contains(firstVisible) else {
            return
        }
        // 向前找到最近的一条消息计算日期标签
        var labelText: String?
        for idx in stride(from: firstVisible, through: 0, by: -1) {
            switch listView.content[idx] {
            case let .dateDivider(_, title):
                labelText = title
            case let .message(msg):
                let daysAgo = max(0, (repository.totalMessages - msg.seq) / 60)
                labelText = daysAgo == 0 ? "今天" : "\(daysAgo) 天前"
            case .loadingBanner:
                continue
            }
            if labelText != nil { break }
        }
        guard let text = labelText else { return }

        if floatingDateLabel.text != text {
            floatingDateLabel.text = text
            layoutFloatingDatePill()
        }
        if floatingDatePill.alpha < 1 {
            UIView.animate(withDuration: 0.16) {
                self.floatingDatePill.alpha = 1
            }
        }
        hideDatePillTask?.cancel()
        hideDatePillTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            UIView.animate(withDuration: 0.25) {
                self.floatingDatePill.alpha = 0
            }
        }
    }

    private func layoutFloatingDatePill() {
        let size = floatingDateLabel.sizeThatFits(CGSize(width: view.bounds.width - 60, height: 26))
        let pillW = max(64, size.width + 24)
        floatingDatePill.frame = CGRect(
            x: (view.bounds.width - pillW) / 2,
            y: listView.frame.minY + 8,
            width: pillW,
            height: 26
        )
        floatingDateLabel.frame = floatingDatePill.contentView.bounds
    }

    private func updateHUD() {
        let mountedCount = listView.visibleRowViews.count
        statsHUD.text = "\(loadedMessages.count)/\(repository.totalMessages) · 挂载\(mountedCount) · \(lastBatchTip)"
    }

    // MARK: - Sending & Streaming Simulation

    @objc private func sendMessageTapped() {
        let raw = (inputField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = raw.isEmpty ? "测试新消息 #\(nextNewSeq)：验证底部 append 与自动跟随滚动。" : raw
        inputField.text = nil

        let msg = IMMessage(
            id: "msg-\(nextNewSeq)",
            seq: nextNewSeq,
            senderName: "我",
            isOutgoing: true,
            text: text,
            timeText: Self.currentTimeText(),
            kind: .text
        )
        nextNewSeq += 1
        loadedMessages.append(msg)
        listView.append(.message(msg))
        listView.scrollToBottom(animated: true)
        updateHUD()
    }

    @objc private func toggleStreamingDemo() {
        if streamTask != nil {
            stopStreaming()
            return
        }

        let seq = nextNewSeq
        nextNewSeq += 1
        let msg = IMMessage(
            id: "msg-stream-\(seq)",
            seq: seq,
            senderName: "PopAgent · 流式模拟",
            isOutgoing: false,
            text: "正在思考并流式输出",
            timeText: Self.currentTimeText(),
            kind: .text
        )
        loadedMessages.append(msg)
        streamingMessageID = msg.id
        listView.append(.message(msg))
        if isPinnedToBottom {
            listView.scrollToBottom(animated: true)
        }

        let fullText = """
        ……

        【流式动态增高测试开始】
        你可以现在试着往上滑看上面的历史消息，会发现：
        1. 底部这条消息每 33ms 仍在持续长高；
        2. 你当前阅读的历史消息位置完全纹丝不动，不会把你强行拉回底部；
        3. 如果你处于吸底状态，画面会顺滑跟着文字往下推进；
        4. 中途旋转屏幕，ListViewKit 会自动重算视口并锚定阅读位置！

        同时打开右上角「压测」可以一键灌入 10,000 条消息，再配合顶部的「已挂载 View 数量」观察复用池效果——即使数据达到万级，真正在内存里挂载的 View 依然只有十几个。
        """
        streamRemainingWords = fullText.map { String($0) }
        streamButton.tintColor = .systemRed

        streamTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self else { break }
                if !self.stepStreaming() {
                    break
                }
            }
        }
    }

    private func stepStreaming() -> Bool {
        guard let targetID = streamingMessageID,
              let idx = loadedMessages.lastIndex(where: { $0.id == targetID }),
              !streamRemainingWords.isEmpty else {
            stopStreaming()
            return false
        }

        let chunkSize = min(3, streamRemainingWords.count)
        let chunk = streamRemainingWords.prefix(chunkSize).joined()
        streamRemainingWords.removeFirst(chunkSize)

        let wasPinned = isPinnedToBottom
        loadedMessages[idx].text += chunk
        loadedMessages[idx].revision += 1

        let updated = loadedMessages[idx]
        _ = listView.update(.message(updated))
        listView.invalidateLayout(forRowWith: updated.id)

        if wasPinned {
            listView.scrollToBottom(animated: false)
        }
        updateHUD()
        return true
    }

    private func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        streamingMessageID = nil
        streamRemainingWords.removeAll()
        streamButton.tintColor = .systemPurple
    }

    @objc private func scrollToBottomTapped() {
        listView.scrollToBottom(animated: true)
    }

    // MARK: - Keyboard Handling

    private func setupKeyboardNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardChange(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval else {
            return
        }
        let inView = view.convert(frame, from: nil)
        let overlap = max(0, view.bounds.maxY - inView.minY)
        let wasPinned = isPinnedToBottom
        keyboardHeight = overlap

        UIView.animate(withDuration: duration) {
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
            if wasPinned {
                self.listView.scrollToBottom(animated: false)
            }
        }
    }

    private static func currentTimeText() -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }
}
