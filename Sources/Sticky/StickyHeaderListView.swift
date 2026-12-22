import ListViewKit
import UIKit

/// Subclass of ListView that reports layout ticks so the host can drive a zero-jitter Sticky Header overlay.
final class StickyHeaderListView: ListView<StickyListItem> {
    var onLayoutTick: (() -> Void)?

    override func layoutContent() {
        super.layoutContent()
        onLayoutTick?()
    }
}
