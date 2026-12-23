import UIKit

/// 专为 IM / 历史消息列表设计的下拉加载控件：
/// 1. 滑到最顶部继续下拉时随进度展开，超过阈值后触觉反馈提示「松开加载」；
/// 2. 松手后顶部悬停展示转圈 loading；
/// 3. 数据到达时通过 `endRefreshingBeforePrepend()` 在同一帧无动画复位 `contentInset.top`
///    并同步补偿 `contentOffset.y`，避免收起动画与头部插数据打架造成闪跳。
@MainActor
final class PullToLoadHistoryControl: UIView {
    enum State {
        case idle
        case pulling(progress: CGFloat)
        case readyToTrigger
        case loading
        case noMoreData
    }

    static let headerHeight: CGFloat = 54
    private let triggerDistance: CGFloat = 58

    var onTrigger: (() -> Void)?
    var batchCountText: String = "300" {
        didSet { updateTextForCurrentState() }
    }

    private weak var scrollView: UIScrollView?
    private var state: State = .idle
    private var addedTopInset: CGFloat = 0
    private var wasDragging = false
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)

    private let ringLayer = CAShapeLayer()
    private let label = UILabel()
    private var isSpinning = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        isUserInteractionEnabled = false

        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.strokeColor = UIColor.systemBlue.cgColor
        ringLayer.lineWidth = 2.2
        ringLayer.lineCap = .round
        ringLayer.strokeStart = 0
        ringLayer.strokeEnd = 0

        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = .secondaryLabel
        label.textAlignment = .left

        layer.addSublayer(ringLayer)
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func attach(to scrollView: UIScrollView) {
        self.scrollView = scrollView
        scrollView.alwaysBounceVertical = true
        scrollView.addSubview(self)
        updateLayout()
    }

    func setHasMoreData(_ hasMore: Bool) {
        if !hasMore {
            stopSpinning()
            state = .noMoreData
            updateTextForCurrentState()
        } else if case .noMoreData = state {
            state = .idle
            updateTextForCurrentState()
        }
    }

    /// 每次 ListView / ScrollView 布局或滚动时调用
    func handleScrollUpdate() {
        guard let sv = scrollView else { return }
        updateLayout()

        if case .noMoreData = state { return }
        if case .loading = state {
            wasDragging = sv.isDragging
            return
        }

        let baseTopInset = sv.adjustedContentInset.top - addedTopInset
        let pullDistance = -(sv.contentOffset.y + baseTopInset)

        if sv.isDragging {
            if pullDistance >= triggerDistance {
                if case .readyToTrigger = state {
                    // already ready
                } else {
                    impactFeedback.impactOccurred()
                    state = .readyToTrigger
                    updateVisuals(progress: 1.0)
                }
            } else if pullDistance > 2 {
                let progress = min(1.0, max(0, pullDistance / triggerDistance))
                state = .pulling(progress: progress)
                updateVisuals(progress: progress)
            } else {
                state = .idle
                updateVisuals(progress: 0)
            }
        } else if wasDragging {
            // 刚松手：如果松手前处于 readyToTrigger，则进入 loading 并触发回调
            if case .readyToTrigger = state {
                beginLoading()
            } else {
                state = .idle
                updateVisuals(progress: 0)
            }
        }

        wasDragging = sv.isDragging
    }

    /// 结束 loading 并在**同一帧无动画**收回顶部悬停 inset，为紧接着的头部插入数据做好零闪跳准备
    func endLoadingWithoutJump() {
        guard let sv = scrollView else { return }
        stopSpinning()
        if addedTopInset > 0 {
            let delta = addedTopInset
            let minAllowedOffsetY = -(sv.adjustedContentInset.top - delta)
            addedTopInset = 0
            UIView.performWithoutAnimation {
                var inset = sv.contentInset
                inset.top = max(0, inset.top - delta)
                sv.contentInset = inset
                // 仅当停留在顶部 loading 负偏移区时收回到 0；若用户已向下滚动则保持原偏移一像素不动
                if sv.contentOffset.y < minAllowedOffsetY {
                    sv.contentOffset.y = minAllowedOffsetY
                }
            }
        }
        state = .idle
        updateVisuals(progress: 0)
    }

    // MARK: - Private

    private func beginLoading() {
        guard let sv = scrollView else { return }
        state = .loading
        updateVisuals(progress: 1.0)
        startSpinning()

        let h = Self.headerHeight
        if addedTopInset == 0 {
            addedTopInset = h
            UIView.animate(withDuration: 0.22, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                var inset = sv.contentInset
                inset.top += h
                sv.contentInset = inset
            }
        }
        onTrigger?()
    }

    private func updateLayout() {
        guard let sv = scrollView else { return }
        let width = sv.bounds.width
        let newFrame = CGRect(x: 0, y: -Self.headerHeight, width: width, height: Self.headerHeight)
        if frame != newFrame {
            frame = newFrame
            setNeedsLayout()
        }
    }

    private func updateVisuals(progress: CGFloat) {
        updateTextForCurrentState()
        if case .loading = state {
            ringLayer.isHidden = false
            ringLayer.strokeStart = 0.08
            ringLayer.strokeEnd = 0.80
        } else if case .noMoreData = state {
            ringLayer.isHidden = true
        } else if progress > 0.05 {
            ringLayer.isHidden = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ringLayer.strokeStart = 0
            ringLayer.strokeEnd = progress * 0.85
            CATransaction.commit()
        } else {
            ringLayer.isHidden = true
        }
        setNeedsLayout()
    }

    private func updateTextForCurrentState() {
        switch state {
        case .idle:
            label.text = "下拉加载 \(batchCountText) 条历史数据"
        case .pulling:
            label.text = "下拉加载 \(batchCountText) 条历史数据"
        case .readyToTrigger:
            label.text = "松开立即插入 \(batchCountText) 条历史数据"
        case .loading:
            label.text = "正在加载 \(batchCountText) 条历史数据…"
        case .noMoreData:
            label.text = "已加载全部历史数据"
        }
        setNeedsLayout()
    }

    private func startSpinning() {
        guard !isSpinning else { return }
        isSpinning = true
        let anim = CABasicAnimation(keyPath: "transform.rotation.z")
        anim.fromValue = 0
        anim.toValue = CGFloat.pi * 2
        anim.duration = 0.8
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        ringLayer.add(anim, forKey: "pull-spin")
    }

    private func stopSpinning() {
        guard isSpinning else { return }
        isSpinning = false
        ringLayer.removeAnimation(forKey: "pull-spin")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let ringSize: CGFloat = 18
        let textSize = label.sizeThatFits(CGSize(width: bounds.width - 64, height: 22))
        let showRing = !ringLayer.isHidden
        let gap: CGFloat = showRing ? 8 : 0
        let totalW = (showRing ? ringSize : 0) + gap + textSize.width
        let startX = max(16, (bounds.width - totalW) / 2)

        ringLayer.bounds = CGRect(x: 0, y: 0, width: ringSize, height: ringSize)
        ringLayer.position = CGPoint(x: startX + ringSize / 2, y: bounds.midY)
        ringLayer.path = UIBezierPath(ovalIn: ringLayer.bounds.insetBy(dx: 1.5, dy: 1.5)).cgPath

        label.frame = CGRect(
            x: startX + (showRing ? ringSize + gap : 0),
            y: (bounds.height - textSize.height) / 2,
            width: textSize.width,
            height: textSize.height
        )
    }
}
