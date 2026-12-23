import ListViewKit
import UIKit

/// Pure Auto Layout (NSLayoutConstraint / UIStackView) self-sizing row.
/// No manual frame or height calculation anywhere — ListViewKit sizes it via systemLayoutSizeFitting.
final class AutoLayoutCardRowView: ListRowView {
    var onToggleExpand: (() -> Void)?
    var onToggleLike: (() -> Void)?

    private let cardContainer = UIView()
    private let rootStack = UIStackView()

    // Header
    private let headerStack = UIStackView()
    private let avatarView = UIView()
    private let avatarLabel = UILabel()
    private let titleStack = UIStackView()
    private let authorLabel = UILabel()
    private let subtitleLabel = UILabel()

    // Tags row
    private let tagsStack = UIStackView()

    // Body
    private let bodyLabel = UILabel()
    private let expandButton = UIButton(type: .system)

    // Optional media block (dynamic height constraint)
    private let mediaBox = UIView()
    private let mediaLabel = UILabel()
    private var mediaHeightConstraint: NSLayoutConstraint!

    // Footer
    private let footerStack = UIStackView()
    private let likeButton = UIButton(type: .system)
    private let hintLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGroupedBackground
        setupUI()
        setupConstraints()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        onToggleExpand = nil
        onToggleLike = nil
        bodyLabel.numberOfLines = 3
        mediaBox.isHidden = true
        mediaHeightConstraint.constant = 0
    }

    func configure(
        with item: AutoLayoutFeedItem,
        isMeasuring: Bool,
        onToggleExpand: @escaping () -> Void,
        onToggleLike: @escaping () -> Void
    ) {
        // 1. 无论测量还是真实展示，都必须配置影响高度的内容与约束状态
        authorLabel.text = item.author
        subtitleLabel.text = item.subtitle
        avatarLabel.text = String(item.author.prefix(1))

        rebuildTags(item.tags)

        bodyLabel.text = item.body
        bodyLabel.numberOfLines = item.isExpanded ? 0 : 3
        let needsExpand = item.body.count > 75 || item.body.contains("\n")
        expandButton.isHidden = !needsExpand
        if needsExpand {
            expandButton.setTitle(item.isExpanded ? "收起内容 ▲" : "展开全文 ▼", for: .normal)
        }

        switch item.media {
        case .none:
            mediaBox.isHidden = true
            mediaHeightConstraint.constant = 0
        case let .wideBanner(title, hex):
            mediaBox.isHidden = false
            mediaHeightConstraint.constant = 110
            mediaBox.backgroundColor = UIColor(rgbHex: hex).withAlphaComponent(0.14)
            mediaLabel.textColor = UIColor(rgbHex: hex)
            mediaLabel.text = "🖼 \(title)（AutoLayout 高度 110pt）"
        case let .tallPreview(title, hex):
            mediaBox.isHidden = false
            mediaHeightConstraint.constant = 164
            mediaBox.backgroundColor = UIColor(rgbHex: hex).withAlphaComponent(0.14)
            mediaLabel.textColor = UIColor(rgbHex: hex)
            mediaLabel.text = "🎞 \(title)（AutoLayout 高度 164pt）"
        }

        hintLabel.text = "纯 AutoLayout 撑大 · ID \(item.id)"

        // 2. 演示最佳实践：context.purpose == .measurement 阶段跳过交互回调绑定/昂贵副作用
        if isMeasuring {
            self.onToggleExpand = nil
            self.onToggleLike = nil
            likeButton.setTitle("赞 \(item.likeCount)", for: .normal)
            return
        }

        self.onToggleExpand = onToggleExpand
        self.onToggleLike = onToggleLike
        let heart = item.isLiked ? "heart.fill" : "heart"
        likeButton.setImage(UIImage(systemName: heart), for: .normal)
        likeButton.setTitle(" \(item.likeCount)", for: .normal)
        likeButton.tintColor = item.isLiked ? .systemPink : .secondaryLabel
    }

    // MARK: - Private Setup

    private func setupUI() {
        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.backgroundColor = .secondarySystemGroupedBackground
        cardContainer.layer.cornerRadius = 14
        cardContainer.layer.cornerCurve = .continuous

        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.axis = .vertical
        rootStack.spacing = 10
        rootStack.alignment = .fill

        headerStack.axis = .horizontal
        headerStack.spacing = 10
        headerStack.alignment = .center

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        avatarView.backgroundColor = .systemIndigo
        avatarView.layer.cornerRadius = 18
        avatarView.layer.cornerCurve = .continuous

        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.font = .systemFont(ofSize: 15, weight: .bold)
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center

        titleStack.axis = .vertical
        titleStack.spacing = 2
        authorLabel.font = .systemFont(ofSize: 14.5, weight: .semibold)
        authorLabel.textColor = .label
        subtitleLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel

        tagsStack.axis = .horizontal
        tagsStack.spacing = 6
        tagsStack.alignment = .center

        bodyLabel.font = .systemFont(ofSize: 14.5)
        bodyLabel.textColor = .label
        bodyLabel.numberOfLines = 3
        bodyLabel.lineBreakMode = .byWordWrapping
        bodyLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        expandButton.contentHorizontalAlignment = .leading
        expandButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        expandButton.addTarget(self, action: #selector(expandTapped), for: .touchUpInside)

        mediaBox.translatesAutoresizingMaskIntoConstraints = false
        mediaBox.layer.cornerRadius = 10
        mediaBox.layer.cornerCurve = .continuous
        mediaLabel.translatesAutoresizingMaskIntoConstraints = false
        mediaLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        mediaLabel.textAlignment = .center
        mediaLabel.numberOfLines = 0

        footerStack.axis = .horizontal
        footerStack.alignment = .center
        likeButton.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        likeButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)
        hintLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        hintLabel.textColor = .tertiaryLabel
        hintLabel.textAlignment = .right

        addSubview(cardContainer)
        cardContainer.addSubview(rootStack)

        avatarView.addSubview(avatarLabel)
        titleStack.addArrangedSubview(authorLabel)
        titleStack.addArrangedSubview(subtitleLabel)
        headerStack.addArrangedSubview(avatarView)
        headerStack.addArrangedSubview(titleStack)

        mediaBox.addSubview(mediaLabel)

        footerStack.addArrangedSubview(likeButton)
        footerStack.addArrangedSubview(UIView())
        footerStack.addArrangedSubview(hintLabel)

        let tagsWrapper = UIStackView(arrangedSubviews: [tagsStack, UIView()])
        tagsWrapper.axis = .horizontal

        rootStack.addArrangedSubview(headerStack)
        rootStack.addArrangedSubview(tagsWrapper)
        rootStack.addArrangedSubview(bodyLabel)
        rootStack.addArrangedSubview(expandButton)
        rootStack.addArrangedSubview(mediaBox)
        rootStack.addArrangedSubview(footerStack)
    }

    private func setupConstraints() {
        mediaHeightConstraint = mediaBox.heightAnchor.constraint(equalToConstant: 0)
        // 用略低于 required 的优先级避免 UIStackView 隐藏时出现约束冲突警告
        mediaHeightConstraint.priority = UILayoutPriority(999)

        let bottomConstraint = cardContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        bottomConstraint.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            cardContainer.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            cardContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            cardContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            bottomConstraint,

            rootStack.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 12),
            rootStack.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 14),
            rootStack.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -14),
            rootStack.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -12),

            avatarView.widthAnchor.constraint(equalToConstant: 36),
            avatarView.heightAnchor.constraint(equalToConstant: 36),
            avatarLabel.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor),
            avatarLabel.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),

            mediaHeightConstraint,
            mediaLabel.leadingAnchor.constraint(equalTo: mediaBox.leadingAnchor, constant: 12),
            mediaLabel.trailingAnchor.constraint(equalTo: mediaBox.trailingAnchor, constant: -12),
            mediaLabel.centerYAnchor.constraint(equalTo: mediaBox.centerYAnchor),
        ])
    }

    private func rebuildTags(_ tags: [String]) {
        for view in tagsStack.arrangedSubviews {
            tagsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for tag in tags {
            let pill = PaddingTagLabel()
            pill.text = tag
            tagsStack.addArrangedSubview(pill)
        }
    }

    @objc private func expandTapped() {
        onToggleExpand?()
    }

    @objc private func likeTapped() {
        onToggleLike?()
    }
}

private final class PaddingTagLabel: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .systemFont(ofSize: 11, weight: .semibold)
        textColor = .systemBlue
        backgroundColor = UIColor.systemBlue.withAlphaComponent(0.10)
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        return CGSize(width: base.width + 12, height: base.height + 6)
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 6, dy: 3))
    }
}

private extension UIColor {
    convenience init(rgbHex: UInt32) {
        let r = CGFloat((rgbHex >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgbHex >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgbHex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
