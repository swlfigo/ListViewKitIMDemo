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
    private let historyPageSize = 100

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
    private let refreshControl = UIRefreshControl()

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

        loadInitialPage(count: 500)
    }

    deinit {
        streamTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup

    private func setupNavigationBar() {
        let menu = UIMenu(title: "压测与数据操作", children: [
            UIAction(title: "一次性加载 5,000 条压测", image: UIImage(systemName: "bolt.fill")) { [weak self] _ in
                self?.loadInitialPage(count: 5_000)
            },
            UIAction(title: "一次性加载 10,000 条压测", image: UIImage(systemName: "flame.fill")) { [weak self] _ in
                self?.loadInitialPage(count: 10_000)
            },
            UIAction(title: "重置为 500 条初始页", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.loadInitialPage(count: 500)
            },
            UIAction(title: "手动触发拉取 100 条历史", image: UIImage(systemName: "arrow.down.doc")) { [weak self] _ in
                self?.triggerLoadOlderHistory()
            }
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "压测",
            image: UIImage(systemName: "slider.horizontal.3"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setupListView() {
        listView.backgroundColor = .systemBackground
        listView.keyboardDismissMode = .interactive
        // 核心特性：头部插入历史消息时，自动锚定当前可视行并零闪跳补偿 contentOffset
        listView.maintainsVisibleContentPosition = true
        listView.preparationRange = .viewports(ahead: 1.5, behind: 0.75)
        listView.estimatedRowHeight = 84
        listView.topInset = 8
        listView.bottomInset = 12

        refreshControl.attributedTitle = NSAttributedString(
            string: "下拉加载更早 100 条历史消息",
            attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.secondaryLabel]
        )
        refreshControl.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        listView.refreshControl = refreshControl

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

        let page = repository.fetchPage(endingBeforeSeq: repository.totalMessages + 1, pageSize: count)
        loadedMessages = page.messages
        oldestLoadedSeq = page.oldestSeq
        nextNewSeq = repository.totalMessages + 1

        applyCurrentRows(animated: false)
        listView.layoutIfNeeded()
        listView.scrollToBottom(animated: false)
        isPinnedToBottom = true
        updateHUD()
    }

    @objc private func handlePullToRefresh() {
        triggerLoadOlderHistory()
    }

    private func triggerLoadOlderHistory() {
        guard !isLoadingHistory, oldestLoadedSeq > 1 else {
            refreshControl.endRefreshing()
            return
        }
        isLoadingHistory = true
        applyCurrentRows(animated: false)

        let targetEndSeq = oldestLoadedSeq
        let pageSize = historyPageSize
        let repo = repository

        // 模拟真实网络/数据库异步分页延迟（220ms），后台构造数据，主线程零闪跳头部插入
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.22) { [weak self] in
            let page = repo.fetchPage(endingBeforeSeq: targetEndSeq, pageSize: pageSize)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loadedMessages.insert(contentsOf: page.messages, at: 0)
                self.oldestLoadedSeq = page.oldestSeq
                self.isLoadingHistory = false
                self.refreshControl.endRefreshing()

                // 关键验证点：maintainsVisibleContentPosition = true，头部插入后屏幕当前内容纹丝不动
                self.applyCurrentRows(animated: false)
                self.updateHUD()
            }
        }
    }

    private func applyCurrentRows(animated: Bool) {
        let rows = MockIMRepository.buildRows(
            from: loadedMessages,
            hasMoreHistory: oldestLoadedSeq > 1,
            isLoadingHistory: isLoadingHistory,
            totalInDB: repository.totalMessages
        )
        listView.apply(rows, animated: animated)
    }

    // MARK: - Scroll State, Auto Pagination & HUD

    private func handleListLayoutDidUpdate() {
        let maxOffsetY = max(0, listView.contentSize.height - listView.bounds.height + listView.adjustedContentInset.bottom)
        let distanceToBottom = maxOffsetY - listView.contentOffset.y
        isPinnedToBottom = distanceToBottom < 48
        jumpBottomButton.isHidden = isPinnedToBottom

        // 接近顶部自动静默触发下一页历史加载（无需用力下拉也能丝滑翻完 20,000 条）
        if hasInitialScrolledToBottom,
           !isLoadingHistory,
           oldestLoadedSeq > 1,
           listView.isDragging || listView.isDecelerating,
           listView.contentOffset.y < 240 {
            triggerLoadOlderHistory()
        }

        updateHUD()
    }

    private func updateHUD() {
        let visible = listView.indicesForVisibleRows
        let rangeText = visible.isEmpty ? "-" : "\(visible.first!)..\(visible.last!)"
        let mountedCount = listView.visibleRowViews.count
        statsHUD.text = "已加载 \(loadedMessages.count)/\(repository.totalMessages) · 可见行 \(rangeText) · 已挂载View \(mountedCount)"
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
