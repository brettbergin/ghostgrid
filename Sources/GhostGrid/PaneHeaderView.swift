import AppKit
import GhostGridCore

/// The slim bar at the top of a pane: shell, folder, git branch, and on
/// the right the activity badge (Settings > Panes).
@MainActor
final class PaneHeaderView: NSView {
    static let height: CGFloat = 24

    private let shellLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let branchIcon = NSImageView()
    private let branchLabel = NSTextField(labelWithString: "")
    let badge = ActivityBadgeView()
    /// The X at the right end: closes this pane (like Close Pane, Cmd+W).
    let closeButton = PaneCloseButton()

    var isFocused = false { didSet { restyle() } }
    /// Broadcast typing is on: the header turns red and says so.
    var isBroadcasting = false { didSet { restyle() } }
    private let broadcastLabel = NSTextField(labelWithString: "BROADCAST")

    enum DragPhase { case began, moved, ended }
    /// A click on the header (focuses the pane).
    var onPress: (() -> Void)?
    /// The close X was clicked.
    var onClose: (() -> Void)? {
        get { closeButton.onClick }
        set { closeButton.onClick = newValue }
    }
    /// Dragging the header, in window coordinates (swaps panes on drop).
    var onDrag: ((DragPhase, NSPoint) -> Void)?
    private var pressAt: NSPoint?
    private var isDragging = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = Palette.card.withAlphaComponent(0.85).cgColor
        let divider = CALayer()
        divider.backgroundColor = Palette.idle.cgColor
        divider.name = "divider"
        layer?.addSublayer(divider)

        for label in [shellLabel, pathLabel, branchLabel] {
            label.font = Palette.mono(11)
            label.lineBreakMode = .byTruncatingHead
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        shellLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        branchIcon.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "branch")
        branchIcon.symbolConfiguration = .init(pointSize: 10, weight: .medium)

        let left = NSStackView(views: [shellLabel, pathLabel, branchIcon, branchLabel])
        left.spacing = 6
        left.setCustomSpacing(3, after: branchIcon)
        broadcastLabel.font = .monospacedSystemFont(ofSize: 10, weight: .bold)
        broadcastLabel.textColor = Palette.card
        let row = NSStackView(views: [left, NSView(), broadcastLabel, badge, closeButton])
        row.spacing = 8
        row.setCustomSpacing(6, after: badge)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 5)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        restyle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressAt = event.locationInWindow
        isDragging = false
        onPress?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressAt else { return }
        let point = event.locationInWindow
        if !isDragging {
            // A few points of travel before a click becomes a drag.
            guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
            isDragging = true
            NSCursor.closedHand.push()
            onDrag?(.began, start)
        }
        onDrag?(.moved, point)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            NSCursor.pop()
            onDrag?(.ended, event.locationInWindow)
        }
        pressAt = nil
        isDragging = false
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func layout() {
        super.layout()
        layer?.sublayers?.first { $0.name == "divider" }?.frame =
            CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
    }

    func update(shell: String?, directory: String?, branch: String?) {
        shellLabel.stringValue = shell ?? "new pane"
        pathLabel.stringValue = directory.map { PathDisplay.short($0, home: NSHomeDirectory()) } ?? ""
        branchLabel.stringValue = branch ?? ""
        branchIcon.isHidden = branch == nil
        branchLabel.isHidden = branch == nil
    }

    /// Redraws in the current colors (Settings > Accent color changed).
    func refreshColors() {
        restyle()
    }

    private func restyle() {
        broadcastLabel.isHidden = !isBroadcasting
        if isBroadcasting {
            layer?.backgroundColor = Palette.failure.withAlphaComponent(isFocused ? 0.95 : 0.75).cgColor
            for label in [shellLabel, pathLabel, branchLabel] { label.textColor = Palette.card }
            branchIcon.contentTintColor = Palette.card
            closeButton.restingTint = Palette.card
            return
        }
        layer?.backgroundColor = Palette.card.withAlphaComponent(0.85).cgColor
        shellLabel.textColor = isFocused ? Palette.focus : Palette.subtext
        pathLabel.textColor = isFocused ? Palette.text : Palette.subtext
        branchLabel.textColor = Palette.subtext
        branchIcon.contentTintColor = Palette.subtext
        closeButton.restingTint = Palette.subtext
    }
}

/// A small X that closes its pane: at the right end of the pane header,
/// or alone in the pane's top-right corner when headers are off. Brightens
/// with a soft red backing under the pointer.
@MainActor
final class PaneCloseButton: NSButton {
    static let side: CGFloat = 18

    var onClick: (() -> Void)?
    /// The X's color when the pointer is elsewhere.
    var restingTint = Palette.subtext { didSet { restyle() } }
    private var hovering = false { didSet { if hovering != oldValue { restyle() } } }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        bezelStyle = .regularSquare
        isBordered = false
        title = ""
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Pane")
        imagePosition = .imageOnly
        symbolConfiguration = .init(pointSize: 9, weight: .bold)
        toolTip = "Close Pane"
        setAccessibilityLabel("Close Pane")
        wantsLayer = true
        layer?.cornerRadius = 4
        target = self
        action = #selector(clicked)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side),
            heightAnchor.constraint(equalToConstant: Self.side),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// One click closes the pane even when its window is not key.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    @objc private func clicked() { onClick?() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with _: NSEvent) { hovering = true }
    override func mouseExited(with _: NSEvent) { hovering = false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovering = false
    }

    private func restyle() {
        contentTintColor = hovering ? Palette.text : restingTint
        layer?.backgroundColor = hovering ? Palette.failure.withAlphaComponent(0.35).cgColor : nil
    }
}

/// A small pill for something that happened in a pane you were not
/// looking at: a bell, or a long command finishing (green) or failing (red).
@MainActor
final class ActivityBadgeView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")

    var activity: PaneActivity? {
        didSet {
            guard activity != oldValue else { return }
            render()
            if activity != nil, oldValue == nil { pop() }
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        icon.symbolConfiguration = .init(pointSize: 9, weight: .bold)
        let stack = NSStackView(views: [icon, label])
        stack.spacing = 3
        stack.edgeInsets = NSEdgeInsets(top: 1, left: 6, bottom: 1, right: 7)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: 16),
        ])
        render()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func render() {
        isHidden = activity == nil
        guard let activity else { return }
        let (symbol, color): (String, NSColor) = switch activity {
        case .bell: ("bell.fill", Palette.bell)
        case .finished where activity.failed: ("xmark", Palette.failure)
        case .finished: ("checkmark", Palette.success)
        }
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: activity.label)
        icon.contentTintColor = Palette.card
        label.stringValue = activity.label
        label.textColor = Palette.card
        layer?.backgroundColor = color.cgColor
    }

    /// A quick grow-and-settle so a new badge catches the eye.
    private func pop() {
        guard let layer else { return }
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = [0.6, 1.15, 1]
        animation.keyTimes = [0, 0.6, 1]
        animation.duration = 0.3
        layer.add(animation, forKey: "ghostgrid.badge.pop")
    }
}
