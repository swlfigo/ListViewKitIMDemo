import ListViewKit
import UIKit

final class StickySectionViewController: UIViewController {
    private var allContacts: [ContactItem] = StickyContactFactory.makeInitialContacts(perSection: 200)
    private var sectionAnchors: [SectionHeaderAnchor] = []
    private var pinnedContacts: [ContactItem] = []

    private var showGlobalPinBar = true
    private var showPinnedSectionInList = true

    private let listView = StickyHeaderListView()
    private let stickyOverlayHeader = StickyOverlayHeaderView()
    private let globalPinBar = GlobalPinnedContactsBar()
    private let indexBar = AlphabetIndexBar()
    private let statsLabel = UILabel()

    private var lastDisplayedStickyID: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "分区悬停 & Pin (5200+)"
        view.backgroundColor = .systemBackground

        setupNav()
        setupViews()
        rebuildAndApply(animated: false)
    }

    private func setupNav() {
        let menu = UIMenu(title: "Pin / 悬停模式切换", children: [
            UIAction(
                title: "切换顶部固定 Pin 快捷条",
                image: UIImage(systemName: "pin.square")
            ) { [weak self] _ in
                guard let self else { return }
                self.showGlobalPinBar.toggle()
                self.view.setNeedsLayout()
                self.updateStickyHeaderPosition()
            },
            UIAction(
                title: "切换列表内「★ 已置顶」分区",
                image: UIImage(systemName: "star.square")
            ) { [weak self] _ in
                guard let self else { return }
                self.showPinnedSectionInList.toggle()
                self.rebuildAndApply(animated: true)
            },
            UIAction(
                title: "回到顶部",
                image: UIImage(systemName: "arrow.up.to.line")
            ) { [weak self] _ in
                self?.listView.scrollToRow(at: 0, at: .top, animated: true)
            }
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "选项",
            image: UIImage(systemName: "ellipsis.circle"),
            primaryAction: nil,
            menu: menu
        )
    }

    private func setupViews() {
        listView.backgroundColor = .systemBackground
        listView.preparationRange = .viewports(ahead: 1.0, behind: 0.5)
        listView.estimatedRowHeight = ContactRowView.rowHeight

        listView.rows { [weak self] in
            ListRow(SectionHeaderRowView.self)
                .when {
                    if case .sectionHeader = $0 { return true }
                    return false
                }
                .height { _, _ in SectionHeaderRowView.rowHeight }
                .configure { view, item, _ in
                    if case let .sectionHeader(header) = item {
                        view.configure(with: header)
                    }
                }

            ListRow(ContactRowView.self)
                .when {
                    if case .contact = $0 { return true }
                    return false
                }
                .height { _, _ in ContactRowView.rowHeight }
                .configure { [weak self] view, item, _ in
                    if case let .contact(contact) = item {
                        let baseID = contact.id.hasPrefix("pinned-")
                            ? String(contact.id.dropFirst("pinned-".count))
                            : contact.id
                        view.configure(with: contact) { [weak self] in
                            self?.togglePin(contactID: baseID)
                        }
                    }
                }
        }

        listView.onLayoutTick = { [weak self] in
            self?.updateStickyHeaderPosition()
        }

        globalPinBar.onSelectContact = { [weak self] contactID in
            self?.listView.scrollToRow(with: contactID, at: .middle, animated: true)
        }

        indexBar.onSelectKey = { [weak self] key in
            self?.jumpToSection(key: key)
        }

        statsLabel.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        statsLabel.textColor = .secondaryLabel
        statsLabel.textAlignment = .center
        statsLabel.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)

        view.addSubview(listView)
        view.addSubview(stickyOverlayHeader)
        view.addSubview(globalPinBar)
        view.addSubview(indexBar)
        view.addSubview(statsLabel)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        let statsH: CGFloat = 24
        let pinBarH: CGFloat = (showGlobalPinBar && !pinnedContacts.isEmpty) ? 52 : 0

        statsLabel.frame = CGRect(x: 0, y: safe.top, width: view.bounds.width, height: statsH)

        globalPinBar.isHidden = pinBarH == 0
        globalPinBar.frame = CGRect(x: 0, y: statsLabel.frame.maxY, width: view.bounds.width, height: pinBarH)

        let listTop = globalPinBar.frame.maxY
        listView.frame = CGRect(
            x: 0,
            y: listTop,
            width: view.bounds.width,
            height: max(0, view.bounds.height - safe.bottom - listTop)
        )

        let barW: CGFloat = 24
        let barH = min(listView.bounds.height - 24, 460)
        indexBar.frame = CGRect(
            x: view.bounds.width - barW - 4,
            y: listTop + (listView.bounds.height - barH) / 2,
            width: barW,
            height: barH
        )

        updateStickyHeaderPosition()
    }

    // MARK: - Data & Pin Mutations

    private func rebuildAndApply(animated: Bool) {
        let built = StickyContactFactory.buildList(
            from: allContacts,
            includePinnedSectionInList: showPinnedSectionInList
        )
        sectionAnchors = built.anchors
        pinnedContacts = built.pinnedContacts

        globalPinBar.configure(pinned: pinnedContacts)
        indexBar.setKeys(sectionAnchors.map(\.header.key))

        listView.apply(built.items, animated: animated)
        view.setNeedsLayout()
        updateStickyHeaderPosition()
    }

    private func togglePin(contactID: String) {
        guard let idx = allContacts.firstIndex(where: { $0.id == contactID }) else { return }
        allContacts[idx].isPinned.toggle()
        rebuildAndApply(animated: true)
    }

    private func jumpToSection(key: String) {
        guard let anchor = sectionAnchors.first(where: { $0.header.key == key }) else { return }
        listView.scrollToRow(at: anchor.rowIndex, at: .top, animated: false)
        updateStickyHeaderPosition()
    }

    // MARK: - Core Sticky Header Math (3-line Clamp + Push-away)

    private func updateStickyHeaderPosition() {
        let mountedCount = listView.visibleRowViews.count
        statsLabel.text = "共 \(allContacts.count) 人 · 26 分区 · 置顶 \(pinnedContacts.count) · 已挂载View \(mountedCount)"

        guard !sectionAnchors.isEmpty else {
            stickyOverlayHeader.isHidden = true
            return
        }

        let topY = listView.contentOffset.y + listView.adjustedContentInset.top
        let headerH = SectionHeaderRowView.rowHeight

        // 二分查找：最后一个 naturalY <= topY 的分区头
        var lo = 0
        var hi = sectionAnchors.count - 1
        var currentIdx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let rect = listView.rectForRow(at: sectionAnchors[mid].rowIndex)
            if rect.minY <= topY {
                currentIdx = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }

        // 顶部弹性下拉超过第 0 行时隐藏悬浮层，露出内嵌分区头本身
        guard currentIdx >= 0 else {
            stickyOverlayHeader.isHidden = true
            return
        }

        let currentAnchor = sectionAnchors[currentIdx]
        let nextAnchor = (currentIdx + 1 < sectionAnchors.count) ? sectionAnchors[currentIdx + 1] : nil

        // 3 行核心夹紧公式：正常吸在 listView 顶部(y=0)，下一个分区头顶上来时顺滑推走
        var overlayY: CGFloat = 0
        if let next = nextAnchor {
            let nextTopInViewport = listView.rectForRow(at: next.rowIndex).minY - topY
            overlayY = min(0, nextTopInViewport - headerH)
        }

        stickyOverlayHeader.isHidden = false
        if lastDisplayedStickyID != currentAnchor.header.id {
            lastDisplayedStickyID = currentAnchor.header.id
            stickyOverlayHeader.configure(with: currentAnchor.header)
        }

        stickyOverlayHeader.frame = CGRect(
            x: 0,
            y: listView.frame.minY + overlayY,
            width: view.bounds.width,
            height: headerH
        )
        // 裁剪避免上推过程溢出到顶部 Pin Bar 之上
        let clippedTop = max(0, -overlayY)
        stickyOverlayHeader.layer.mask = makeMaskLayer(width: view.bounds.width, height: headerH, clipTop: clippedTop)
    }

    private func makeMaskLayer(width: CGFloat, height: CGFloat, clipTop: CGFloat) -> CALayer? {
        guard clipTop > 0 else { return nil }
        let mask = CALayer()
        mask.backgroundColor = UIColor.black.cgColor
        mask.frame = CGRect(x: 0, y: clipTop, width: width, height: max(0, height - clipTop))
        return mask
    }
}

// MARK: - Top Global Pinned Contacts Bar

private final class GlobalPinnedContactsBar: UIView {
    var onSelectContact: ((String) -> Void)?

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let prefixLabel = UILabel()
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true

        stackView.axis = .horizontal
        stackView.spacing = 8
        stackView.alignment = .center

        prefixLabel.font = .systemFont(ofSize: 12, weight: .bold)
        prefixLabel.textColor = .systemOrange
        prefixLabel.text = "📌 固定 Pin:"

        separator.backgroundColor = .separator

        addSubview(scrollView)
        scrollView.addSubview(stackView)
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func configure(pinned: [ContactItem]) {
        for v in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        stackView.addArrangedSubview(prefixLabel)

        for contact in pinned {
            var config = UIButton.Configuration.tinted()
            config.title = contact.name
            config.cornerStyle = .capsule
            config.baseForegroundColor = .systemOrange
            config.baseBackgroundColor = .systemOrange
            config.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 12.5, weight: .semibold)
                return out
            }
            let btn = UIButton(configuration: config)
            let targetID = contact.id
            btn.addAction(UIAction { [weak self] _ in
                self?.onSelectContact?(targetID)
            }, for: .touchUpInside)
            stackView.addArrangedSubview(btn)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        let size = stackView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        stackView.frame = CGRect(x: 14, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        scrollView.contentSize = CGSize(width: size.width + 28, height: bounds.height)
        let px = 1.0 / (window?.screen.scale ?? 2.0)
        separator.frame = CGRect(x: 0, y: bounds.height - px, width: bounds.width, height: px)
    }
}

// MARK: - Right-Side A-Z Index Bar

private final class AlphabetIndexBar: UIControl {
    var onSelectKey: ((String) -> Void)?

    private var keys: [String] = []
    private var labels: [UILabel] = []
    private var lastKey: String?
    private let feedback = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.72)
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func setKeys(_ newKeys: [String]) {
        guard keys != newKeys else { return }
        keys = newKeys
        labels.forEach { $0.removeFromSuperview() }
        labels = newKeys.map { key in
            let l = UILabel()
            l.text = key
            l.font = .systemFont(ofSize: 10, weight: .bold)
            l.textColor = .systemBlue
            l.textAlignment = .center
            addSubview(l)
            return l
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !labels.isEmpty else { return }
        let padV: CGFloat = 6
        let h = max(1, (bounds.height - padV * 2) / CGFloat(labels.count))
        for (i, label) in labels.enumerated() {
            label.frame = CGRect(x: 0, y: padV + CGFloat(i) * h, width: bounds.width, height: h)
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        feedback.prepare()
        lastKey = nil
        handleTouch(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        handleTouch(touch)
        return true
    }

    private func handleTouch(_ touch: UITouch) {
        guard !keys.isEmpty else { return }
        let y = touch.location(in: self).y
        let padV: CGFloat = 6
        let ratio = max(0, min(0.999, (y - padV) / max(1, bounds.height - padV * 2)))
        let idx = Int(ratio * CGFloat(keys.count))
        let key = keys[idx]
        if key != lastKey {
            lastKey = key
            feedback.selectionChanged()
            onSelectKey?(key)
        }
    }
}
