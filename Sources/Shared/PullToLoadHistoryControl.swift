import UIKit

/// 通用历史消息加载控件，支持两种模式一键切换：
/// - `.seamlessAuto`（默认，Telegram/微信无感同款）：滑近顶部自动静默触发，不用松手再下拉，不改 contentInset，零回弹；
///   若滑得太快撞顶，顶部自然露出轻量转圈圆环，数据一到原地无感接上。
/// - `.manualPull`（手动下拉对比模式）：滑到顶后继续下拉松手触发，同一帧无动画收起 inset 避免闪跳。
@MainActor
final class PullToLoadHistoryControl: UIView {
    enum TriggerMode {
        case seamlessAuto
        case manualPull
    }

    enum State {
        case idle
        case pulling(progress: CGFloat)
        case readyToTrigger
        case loading
        case noMoreData
    }

    static let headerHeight: CGFloat = 52
    private let triggerDistance: CGFloat = 56

    var mode: TriggerMode = .seamlessAuto {
        didSet {
            if mode != oldValue {
                endLoadingWithoutJump()
                updateVisuals(progress: 0)
            }
        }
    }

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
        ringLayer.strokeStart = 0.08
        ringLayer.strokeEnd = 0.80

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
            updateVisuals(progress: 0)
        } else if case .noMoreData = state {
            state = .idle
            updateVisuals(progress: 0)
        }
    }

    /// 每次 ListView 滚动/布局时调用
    func handleScrollUpdate(allowAutoTrigger: Bool) {
        guard let sv = scrollView else { return }
        updateLayout()

        if case .noMoreData = state { return }
        if case .loading = state {
            wasDragging = sv.isDragging
            return
        }

        switch mode {
        case .seamlessAuto:
            // 无感模式：向上翻到距顶部 1 屏内自动触发，不锁 contentInset，不打断手指惯性滚动
            let preloadThreshold = max(360, sv.bounds.height * 0.9)
            if allowAutoTrigger,
               sv.contentSize.height > sv.bounds.height * 0.5,
               (sv.isDragging || sv.isDecelerating),
               sv.contentOffset.y < preloadThreshold {
                beginLoading(pinInset: false)
            } else {
                // 如果用户还没松手且用力拉到顶上方，展示轻巧提示
                let pullDistance = -(sv.contentOffset.y + sv.adjustedContentInset.top)
                if pullDistance > 8 {
                    let progress = min(1.0, pullDistance / triggerDistance)
                    state = .pulling(progress: progress)
                    updateVisuals(progress: progress)
                } else if case .pulling = state {
                    state = .idle
                    updateVisuals(progress: 0)
                }
            }

        case .manualPull:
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
                if case .readyToTrigger = state {
                    beginLoading(pinInset: true)
                } else {
                    state = .idle
                    updateVisuals(progress: 0)
                }
            }
        }

        wasDragging = sv.isDragging
    }

    /// 结束 loading 并在同一帧无动画复位 inset，为紧接着的头部插入数据做好零闪跳准备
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
                if sv.contentOffset.y < minAllowedOffsetY {
                    sv.contentOffset.y = minAllowedOffsetY
                }
            }
        }
        state = .idle
        updateVisuals(progress: 0)
    }

    // MARK: - Private

    private func beginLoading(pinInset: Bool) {
        guard let sv = scrollView else { return }
        state = .loading
        updateVisuals(progress: 1.0)
        startSpinning()

        if pinInset, addedTopInset == 0 {
            let h = Self.headerHeight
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
            label.text = mode == .seamlessAuto ? "" : "下拉加载 \(batchCountText) 条历史数据"
        case .pulling:
            label.text = mode == .seamlessAuto
                ? "正在准备加载 \(batchCountText) 条历史…"
                : "下拉加载 \(batchCountText) 条历史数据"
        case .readyToTrigger:
            label.text = "松开立即插入 \(batchCountText) 条历史数据"
        case .loading:
            label.text = "正在加载 \(batchCountText) 条历史…"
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
        let text = label.text ?? ""
        let textSize = text.isEmpty ? .zero : label.sizeThatFits(CGSize(width: bounds.width - 64, height: 22))
        let showRing = !ringLayer.isHidden
        let gap: CGFloat = (showRing && !text.isEmpty) ? 8 : 0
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
