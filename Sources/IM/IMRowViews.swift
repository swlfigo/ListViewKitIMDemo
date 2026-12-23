import ListViewKit
import UIKit

// MARK: - Telegram-Style Top History Loading Row

final class IMLoadingBannerRowView: ListRowView {
    private let ringLayer = CAShapeLayer()
    private let pillView = UIView()
    private let label = UILabel()
    private var isSpinning = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        pillView.backgroundColor = UIColor.tertiarySystemFill
        pillView.layer.cornerRadius = 11
        pillView.layer.cornerCurve = .continuous

        label.font = .systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = .secondaryLabel
        label.textAlignment = .center

        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.strokeColor = UIColor.systemBlue.cgColor
        ringLayer.lineWidth = 2.2
        ringLayer.lineCap = .round
        ringLayer.strokeStart = 0.08
        ringLayer.strokeEnd = 0.80

        addSubview(pillView)
        pillView.addSubview(label)
        layer.addSublayer(ringLayer)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopSpinning()
    }

    func configure(text: String, isLoading: Bool) {
        if isLoading {
            pillView.isHidden = true
            ringLayer.isHidden = false
            startSpinning()
        } else if !text.isEmpty {
            stopSpinning()
            ringLayer.isHidden = true
            pillView.isHidden = false
            label.text = text
        } else {
            // 有更多历史但尚未触发时：像 Telegram 一样保持轻巧的静默旋转圆环占位，避免突兀文字
            pillView.isHidden = true
            ringLayer.isHidden = false
            startSpinning()
        }
        setNeedsLayout()
    }

    private func startSpinning() {
        guard !isSpinning else { return }
        isSpinning = true
        let anim = CABasicAnimation(keyPath: "transform.rotation.z")
        anim.fromValue = 0
        anim.toValue = CGFloat.pi * 2
        anim.duration = 0.85
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        ringLayer.add(anim, forKey: "tg-spin")
    }

    private func stopSpinning() {
        guard isSpinning else { return }
        isSpinning = false
        ringLayer.removeAnimation(forKey: "tg-spin")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let ringSize: CGFloat = 20
        ringLayer.bounds = CGRect(x: 0, y: 0, width: ringSize, height: ringSize)
        ringLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ringLayer.path = UIBezierPath(ovalIn: ringLayer.bounds.insetBy(dx: 1.5, dy: 1.5)).cgPath

        if !pillView.isHidden {
            let textSize = label.sizeThatFits(CGSize(width: bounds.width - 48, height: 22))
            let pillW = textSize.width + 22
            pillView.frame = CGRect(
                x: (bounds.width - pillW) / 2,
                y: (bounds.height - 22) / 2,
                width: pillW,
                height: 22
            )
            label.frame = pillView.bounds
        }
    }
}

// MARK: - Date Divider Row

final class IMDateDividerRowView: ListRowView {
    private let pill = UIView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pill.backgroundColor = .tertiarySystemFill
        pill.layer.cornerRadius = 10
        pill.layer.cornerCurve = .continuous

        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabel
        label.textAlignment = .center

        addSubview(pill)
        pill.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func configure(title: String) {
        label.text = title
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = label.sizeThatFits(CGSize(width: bounds.width - 40, height: 22))
        let pillW = size.width + 20
        let pillH: CGFloat = 22
        pill.frame = CGRect(
            x: (bounds.width - pillW) / 2,
            y: (bounds.height - pillH) / 2,
            width: pillW,
            height: pillH
        )
        label.frame = pill.bounds
    }
}

// MARK: - Message Bubble Row (Manual Frame Layout for 120Hz)

final class IMMessageBubbleRowView: ListRowView {
    private static let horizontalMargin: CGFloat = 14
    private static let verticalPadding: CGFloat = 5
    private static let bubblePaddingH: CGFloat = 12
    private static let bubblePaddingV: CGFloat = 9
    private static let senderHeight: CGFloat = 16
    private static let footerHeight: CGFloat = 14
    private static let cardBannerHeight: CGFloat = 46
    private static let codeHeaderHeight: CGFloat = 20

    private static let bodyFont = UIFont.systemFont(ofSize: 15)
    private static let codeFont = UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

    private let senderLabel = UILabel()
    private let bubbleView = UIView()
    private let cardBanner = UIView()
    private let cardAccentBar = UIView()
    private let cardTitleLabel = UILabel()
    private let cardSubtitleLabel = UILabel()
    private let codeHeaderLabel = UILabel()
    private let bodyLabel = UILabel()
    private let timeLabel = UILabel()

    private var currentMessage: IMMessage?

    override init(frame: CGRect) {
        super.init(frame: frame)

        senderLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        senderLabel.textColor = .secondaryLabel

        bubbleView.layer.cornerRadius = 16
        bubbleView.layer.cornerCurve = .continuous

        cardBanner.layer.cornerRadius = 10
        cardBanner.layer.cornerCurve = .continuous
        cardBanner.backgroundColor = UIColor.black.withAlphaComponent(0.06)

        cardAccentBar.layer.cornerRadius = 2
        cardTitleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        cardSubtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)

        codeHeaderLabel.font = .monospacedSystemFont(ofSize: 10.5, weight: .bold)

        bodyLabel.numberOfLines = 0
        bodyLabel.lineBreakMode = .byWordWrapping

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)

        addSubview(senderLabel)
        addSubview(bubbleView)
        bubbleView.addSubview(cardBanner)
        cardBanner.addSubview(cardAccentBar)
        cardBanner.addSubview(cardTitleLabel)
        cardBanner.addSubview(cardSubtitleLabel)
        bubbleView.addSubview(codeHeaderLabel)
        bubbleView.addSubview(bodyLabel)
        bubbleView.addSubview(timeLabel)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        currentMessage = nil
    }

    func configure(with message: IMMessage) {
        currentMessage = message
        senderLabel.text = message.senderName
        senderLabel.isHidden = message.isOutgoing
        timeLabel.text = message.timeText

        let isOut = message.isOutgoing
        switch message.kind {
        case .text:
            cardBanner.isHidden = true
            codeHeaderLabel.isHidden = true
            bubbleView.backgroundColor = isOut ? .systemBlue : .secondarySystemBackground
            bodyLabel.font = Self.bodyFont
            bodyLabel.textColor = isOut ? .white : .label
            timeLabel.textColor = isOut ? UIColor.white.withAlphaComponent(0.75) : .tertiaryLabel
        case let .codeSnippet(language):
            cardBanner.isHidden = true
            codeHeaderLabel.isHidden = false
            codeHeaderLabel.text = "CODE · \(language.uppercased())"
            codeHeaderLabel.textColor = UIColor(red: 0.58, green: 0.80, blue: 1.0, alpha: 1.0)
            bubbleView.backgroundColor = UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
            bodyLabel.font = Self.codeFont
            bodyLabel.textColor = UIColor(red: 0.90, green: 0.93, blue: 0.98, alpha: 1.0)
            timeLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        case let .card(title, subtitle, accentHex):
            cardBanner.isHidden = false
            codeHeaderLabel.isHidden = true
            bubbleView.backgroundColor = isOut ? .systemBlue : .secondarySystemBackground
            cardBanner.backgroundColor = isOut
                ? UIColor.white.withAlphaComponent(0.16)
                : UIColor.label.withAlphaComponent(0.05)
            cardAccentBar.backgroundColor = UIColor(rgbHex: accentHex)
            cardTitleLabel.text = title
            cardSubtitleLabel.text = subtitle
            cardTitleLabel.textColor = isOut ? .white : .label
            cardSubtitleLabel.textColor = isOut ? UIColor.white.withAlphaComponent(0.82) : .secondaryLabel
            bodyLabel.font = Self.bodyFont
            bodyLabel.textColor = isOut ? .white : .label
            timeLabel.textColor = isOut ? UIColor.white.withAlphaComponent(0.75) : .tertiaryLabel
        }

        bodyLabel.text = message.text
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let message = currentMessage else { return }

        let maxBubbleW = Self.maxBubbleWidth(for: bounds.width)
        let innerMaxW = max(60, maxBubbleW - Self.bubblePaddingH * 2)
        let textFont = Self.font(for: message.kind)
        let textRect = Self.measureText(message.text, font: textFont, maxWidth: innerMaxW)

        var contentW = max(textRect.width, 76)
        if case .card = message.kind {
            contentW = max(contentW, min(innerMaxW, 230))
        } else if case .codeSnippet = message.kind {
            contentW = innerMaxW
        }

        let bubbleW = min(maxBubbleW, ceil(contentW) + Self.bubblePaddingH * 2)
        var y = Self.verticalPadding

        if !message.isOutgoing {
            senderLabel.frame = CGRect(x: Self.horizontalMargin + 4, y: y, width: maxBubbleW, height: Self.senderHeight)
            y += Self.senderHeight + 2
        }

        var innerY = Self.bubblePaddingV
        let innerW = bubbleW - Self.bubblePaddingH * 2

        if case .card = message.kind {
            cardBanner.frame = CGRect(x: Self.bubblePaddingH, y: innerY, width: innerW, height: Self.cardBannerHeight)
            cardAccentBar.frame = CGRect(x: 8, y: 8, width: 4, height: Self.cardBannerHeight - 16)
            cardTitleLabel.frame = CGRect(x: 18, y: 7, width: innerW - 26, height: 17)
            cardSubtitleLabel.frame = CGRect(x: 18, y: 25, width: innerW - 26, height: 15)
            innerY += Self.cardBannerHeight + 7
        } else if case .codeSnippet = message.kind {
            codeHeaderLabel.frame = CGRect(x: Self.bubblePaddingH, y: innerY, width: innerW, height: Self.codeHeaderHeight)
            innerY += Self.codeHeaderHeight + 4
        }

        let textH = ceil(textRect.height)
        bodyLabel.frame = CGRect(x: Self.bubblePaddingH, y: innerY, width: innerW, height: textH)
        innerY += textH + 5

        timeLabel.frame = CGRect(x: Self.bubblePaddingH, y: innerY, width: innerW, height: Self.footerHeight)
        timeLabel.textAlignment = .right
        innerY += Self.footerHeight + Self.bubblePaddingV

        let bubbleX = message.isOutgoing
            ? bounds.width - Self.horizontalMargin - bubbleW
            : Self.horizontalMargin
        bubbleView.frame = CGRect(x: bubbleX, y: y, width: bubbleW, height: innerY)
    }

    static func measureHeight(for message: IMMessage, containerWidth: CGFloat) -> CGFloat {
        let maxBubbleW = maxBubbleWidth(for: containerWidth)
        let innerMaxW = max(60, maxBubbleW - bubblePaddingH * 2)
        let textRect = measureText(message.text, font: font(for: message.kind), maxWidth: innerMaxW)

        var total = verticalPadding * 2
        if !message.isOutgoing {
            total += senderHeight + 2
        }
        total += bubblePaddingV * 2
        if case .card = message.kind {
            total += cardBannerHeight + 7
        } else if case .codeSnippet = message.kind {
            total += codeHeaderHeight + 4
        }
        total += ceil(textRect.height) + 5 + footerHeight
        return ceil(total)
    }

    private static func maxBubbleWidth(for containerWidth: CGFloat) -> CGFloat {
        let usable = max(200, containerWidth - horizontalMargin * 2)
        return min(usable * 0.80, 520)
    }

    private static func font(for kind: IMMessage.Kind) -> UIFont {
        switch kind {
        case .codeSnippet: codeFont
        case .text, .card: bodyFont
        }
    }

    private static func measureText(_ text: String, font: UIFont, maxWidth: CGFloat) -> CGSize {
        let ns = text as NSString
        let rect = ns.boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        return rect.size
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
