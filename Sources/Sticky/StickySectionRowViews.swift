import ListViewKit
import UIKit

// MARK: - Inline Section Header Row

final class SectionHeaderRowView: ListRowView {
    static let rowHeight: CGFloat = 36

    private let bgView = UIView()
    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        bgView.backgroundColor = .secondarySystemBackground

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = .label

        countLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        countLabel.textColor = .secondaryLabel
        countLabel.textAlignment = .right

        separator.backgroundColor = .separator

        addSubview(bgView)
        addSubview(titleLabel)
        addSubview(countLabel)
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func configure(with header: SectionHeaderItem) {
        titleLabel.text = header.title
        titleLabel.textColor = header.isPinnedSection ? .systemOrange : .label
        countLabel.text = "\(header.count) 人"
        bgView.backgroundColor = header.isPinnedSection
            ? UIColor.systemOrange.withAlphaComponent(0.10)
            : .secondarySystemBackground
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bgView.frame = bounds
        titleLabel.frame = CGRect(x: 16, y: 0, width: bounds.width - 110, height: bounds.height)
        countLabel.frame = CGRect(x: bounds.width - 96, y: 0, width: 66, height: bounds.height)
        let px = 1.0 / (window?.screen.scale ?? 2.0)
        separator.frame = CGRect(x: 0, y: bounds.height - px, width: bounds.width, height: px)
    }
}

// MARK: - Floating Sticky Overlay Header View

final class StickyOverlayHeaderView: UIView {
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let badgeView = UIView()
    private let badgeLabel = UILabel()
    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        badgeView.layer.cornerRadius = 4
        badgeView.layer.cornerCurve = .continuous
        badgeLabel.font = .systemFont(ofSize: 10, weight: .bold)
        badgeLabel.text = "PINNED"
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center

        titleLabel.font = .systemFont(ofSize: 13.5, weight: .bold)
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        countLabel.textColor = .secondaryLabel
        countLabel.textAlignment = .right

        separator.backgroundColor = .separator

        addSubview(blurView)
        addSubview(titleLabel)
        addSubview(badgeView)
        badgeView.addSubview(badgeLabel)
        addSubview(countLabel)
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func configure(with header: SectionHeaderItem) {
        titleLabel.text = header.title
        titleLabel.textColor = header.isPinnedSection ? .systemOrange : .label
        badgeView.backgroundColor = header.isPinnedSection ? .systemOrange : .systemBlue
        badgeLabel.text = header.isPinnedSection ? "置顶区" : "悬停中"
        countLabel.text = "\(header.count) 人"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blurView.frame = bounds
        let titleSize = titleLabel.sizeThatFits(CGSize(width: bounds.width - 160, height: bounds.height))
        titleLabel.frame = CGRect(x: 16, y: 0, width: titleSize.width, height: bounds.height)
        badgeView.frame = CGRect(x: titleLabel.frame.maxX + 8, y: (bounds.height - 18) / 2, width: 44, height: 18)
        badgeLabel.frame = badgeView.bounds
        countLabel.frame = CGRect(x: bounds.width - 96, y: 0, width: 66, height: bounds.height)
        let px = 1.0 / (window?.screen.scale ?? 2.0)
        separator.frame = CGRect(x: 0, y: bounds.height - px, width: bounds.width, height: px)
    }
}

// MARK: - Contact Row View

final class ContactRowView: ListRowView {
    static let rowHeight: CGFloat = 66

    var onTogglePin: (() -> Void)?

    private let avatarView = UIView()
    private let avatarLabel = UILabel()
    private let nameLabel = UILabel()
    private let roleLabel = UILabel()
    private let statusLabel = UILabel()
    private let pinButton = UIButton(type: .system)
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        avatarView.layer.cornerRadius = 21
        avatarView.layer.cornerCurve = .continuous
        avatarLabel.font = .systemFont(ofSize: 16, weight: .bold)
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center

        nameLabel.font = .systemFont(ofSize: 15.5, weight: .semibold)
        nameLabel.textColor = .label

        roleLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        roleLabel.textColor = .secondaryLabel

        statusLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        statusLabel.textColor = .tertiaryLabel

        pinButton.addTarget(self, action: #selector(pinTapped), for: .touchUpInside)

        separator.backgroundColor = .separator

        addSubview(avatarView)
        avatarView.addSubview(avatarLabel)
        addSubview(nameLabel)
        addSubview(roleLabel)
        addSubview(statusLabel)
        addSubview(pinButton)
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        onTogglePin = nil
    }

    func configure(with contact: ContactItem, onTogglePin: @escaping () -> Void) {
        self.onTogglePin = onTogglePin
        let r = CGFloat((contact.avatarHex >> 16) & 0xFF) / 255.0
        let g = CGFloat((contact.avatarHex >> 8) & 0xFF) / 255.0
        let b = CGFloat(contact.avatarHex & 0xFF) / 255.0
        avatarView.backgroundColor = UIColor(red: r, green: g, blue: b, alpha: 1.0)
        avatarLabel.text = String(contact.name.prefix(1))

        nameLabel.text = contact.name
        roleLabel.text = contact.role
        statusLabel.text = contact.status

        let iconName = contact.isPinned ? "pin.fill" : "pin"
        pinButton.setImage(UIImage(systemName: iconName), for: .normal)
        pinButton.tintColor = contact.isPinned ? .systemOrange : .tertiaryLabel
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let avatarSize: CGFloat = 42
        avatarView.frame = CGRect(x: 16, y: (bounds.height - avatarSize) / 2, width: avatarSize, height: avatarSize)
        avatarLabel.frame = avatarView.bounds

        let rightMargin: CGFloat = 34 // leave room for A-Z index bar
        let pinW: CGFloat = 34
        pinButton.frame = CGRect(x: bounds.width - rightMargin - pinW, y: (bounds.height - 34) / 2, width: pinW, height: 34)

        let textX = avatarView.frame.maxX + 12
        let textW = max(80, pinButton.frame.minX - textX - 8)
        nameLabel.frame = CGRect(x: textX, y: 9, width: textW, height: 19)
        roleLabel.frame = CGRect(x: textX, y: 29, width: textW, height: 16)
        statusLabel.frame = CGRect(x: textX, y: 46, width: textW, height: 14)

        let px = 1.0 / (window?.screen.scale ?? 2.0)
        separator.frame = CGRect(x: textX, y: bounds.height - px, width: bounds.width - textX, height: px)
    }

    @objc private func pinTapped() {
        onTogglePin?()
    }
}
