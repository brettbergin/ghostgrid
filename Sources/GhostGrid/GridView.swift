import AppKit
import GhostGridCore
import GhosttyTerminal

/// Holds every pane in a window and keeps them in a balanced, animated grid.
@MainActor
final class GridView: NSView {
    private let controllerFor: ControllerProvider
    private(set) var panes: [PaneView] = []
    private(set) weak var focused: PaneView?
    private var zoomed: PaneView?
    /// This window's arrangement (Pane > Layout); new windows start with the
    /// Settings default.
    private(set) var mode: GridLayout.Mode = GhostGridSettings.shared.defaultLayout
    /// Divider adjustments (resizable panes); nil: balanced. Weights that do
    /// not fit the pane count or mode are ignored by GridLayout.
    private(set) var weights: LayoutWeights?
    /// The grid's panes per row once a row was moved (nil: balanced). Like
    /// the weights, it goes back to balanced when the pane count or mode
    /// changes.
    private(set) var rows: [Int]?
    /// Rotate Layout: the split the window's shape would pick, turned.
    /// Kept across pane changes and layout modes.
    private(set) var rotated = false
    /// The weights come from the attention grid, not from a drag (so they
    /// are not saved with the session).
    private var weightsFromAttention = false
    /// A divider was dragged: attention leaves this window's sizes alone
    /// until Equalize Panes.
    private var attentionPaused = false
    private var lastLevels: [AttentionLevel] = []
    private var attentionTimer: Timer?
    /// The divider being dragged, the weights it started from, and where.
    private var resizing: (kind: Splitter.Kind, vertical: Bool, start: NSPoint, weights: LayoutWeights?)?
    /// The smallest a pane can be dragged to, in points.
    private let minimumPaneSize: CGFloat = 100
    /// A pane being dragged by its header, and where it was grabbed.
    private var dragging: (pane: PaneView, grab: CGPoint)?
    private weak var dropTarget: PaneView?
    /// The panes a drop on `dropTarget` would move aside, lit up.
    private var dropHighlight: [PaneView] = []

    private var settings: GhostGridSettings { .shared }

    /// Space between panes (Settings > Grid).
    var gap: CGFloat { CGFloat(settings.gap) }
    /// Grid changes (add, zoom, rebalance) use the Settings animation style;
    /// frames and terminal content share one curve so the text stays locked
    /// to its box. nil: animations off.
    private var springCurve: CubicBezier? { settings.animation.curve }
    var springDuration: TimeInterval { settings.animation.duration * GridView.slowdown }
    private func timing(_ curve: CubicBezier) -> CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: Float(curve.x1), Float(curve.y1), Float(curve.x2), Float(curve.y2))
    }
    /// Closing: fast start, soft landing, no overshoot (instant when off).
    var closeDuration: TimeInterval { settings.animation == .off ? 0 : 0.22 * GridView.slowdown }

    /// GHOSTGRID_SLOW_ANIMATIONS=8 plays every animation 8x slower, for tuning.
    static let slowdown: TimeInterval = ProcessInfo.processInfo
        .environment["GHOSTGRID_SLOW_ANIMATIONS"].flatMap(TimeInterval.init).map { max($0, 1) } ?? 1
    private let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)

    /// Looked up once per new pane, so a shell installed while the app
    /// runs shows up in the next menu.
    private var shells: [ShellChoice] {
        ShellCatalog.resolve(home: NSHomeDirectory()) { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var onEmpty: (() -> Void)?
    /// Broadcast typing on or off (Shell > Broadcast Input).
    var onBroadcastChange: ((Bool) -> Void)?

    /// Keys typed in the focused pane go to every other pane too. Never
    /// saved with the session: a restored window types into one pane.
    var broadcasting = false {
        didSet {
            guard broadcasting != oldValue else { return }
            panes.forEach { $0.isBroadcasting = broadcasting }
            onBroadcastChange?(broadcasting)
        }
    }
    /// Something worth saving changed (panes, focus, zoom, a folder).
    var onChange: (() -> Void)?
    var onTitleChange: ((String) -> Void)?
    /// A pane's badge appeared or cleared (the tab's badge follows).
    var onActivityChange: (() -> Void)?
    /// A pane dragged by its header is at a screen point: true when a tab
    /// there would take it (so it is not dropped in this grid).
    var onPaneDragOver: ((PaneView, NSPoint) -> Bool)?
    /// A pane dragged by its header was let go at a screen point: true when
    /// it moved to another tab.
    var onPaneDrop: ((PaneView, NSPoint) -> Bool)?

    /// This grid's tab is the one showing in its window. A tab in the
    /// background keeps its shells running, but its grid is hidden, its
    /// terminals stop drawing and its attention grid waits.
    var isShowing = true {
        didSet {
            guard isShowing != oldValue else { return }
            isHidden = !isShowing
            apply(targetFrames(), animated: false)
            if isShowing {
                lastLevels = []
                updateAttention()
            }
        }
    }

    /// Each pane's badge and when it appeared, in grid order.
    var activities: [(activity: PaneActivity?, at: Date?)] {
        panes.map { ($0.activity, $0.activityAt) }
    }

    /// The focused pane's title, for the window title.
    var title: String { focused?.title ?? "" }

    /// Gives keyboard focus back to the focused pane (its tab came to the
    /// front), which also clears what it was showing you.
    func focusCurrent() {
        let pane = focused ?? panes.last
        pane?.focus()
        pane?.tabDidShow()
    }

    init(controllerFor: @escaping ControllerProvider) {
        self.controllerFor = controllerFor
        super.init(frame: .zero)
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged), name: GhostGridSettings.didChange, object: nil,
        )
    }

    /// A new gap or animation style applies to open grids right away.
    @objc private func settingsChanged() {
        if !settings.attentionGrid, weightsFromAttention {
            weights = nil
            weightsFromAttention = false
        }
        lastLevels = []
        apply(targetFrames(), animated: true)
        updateAttention()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attentionTimer?.invalidate()
        attentionTimer = nil
        guard window != nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateAttention() }
        }
        RunLoop.main.add(timer, forMode: .common)
        attentionTimer = timer
    }

    // MARK: - Attention grid

    /// Re-weighs the panes by attention (Settings > Grid), moving only when
    /// some pane's level changed, with a soft ease rather than the spring.
    private func updateAttention() {
        guard settings.attentionGrid, isShowing, !attentionPaused, zoomed == nil, dragging == nil, resizing == nil,
              panes.count > 1
        else { return }
        let levels = panes.map { $0.attentionLevel() }
        guard levels != lastLevels else { return }
        lastLevels = levels
        let new = AttentionGrid.weights(for: levels, mode: mode, rows: rows)
        guard new != weights else { return }
        weights = new
        weightsFromAttention = true
        apply(targetFrames(), animated: true, gentle: true)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // Window resizes track the grid directly; only pane changes animate.
        apply(targetFrames(), animated: false)
    }

    // MARK: - Panes

    /// Adds a pane. With `chooseShell` false it starts the remembered shell
    /// right away (falling back to the menu when there is none); with true
    /// it always shows the menu.
    func addPane(chooseShell: Bool = false, directory: String? = nil) {
        let shells = shells
        let remembered = ShellCatalog.remembered(settings.lastShell, in: shells)
        let startShell = chooseShell || !settings.newPaneUsesLastShell ? nil : remembered
        let pane = PaneView(
            controllerFor: controllerFor,
            workingDirectory: directory ?? focused?.workingDirectory,
            shells: shells,
            shell: startShell,
            preferred: remembered,
            offerApps: startShell == nil && settings.offerAppsAfterZsh,
        )
        wire(pane)

        // Launch out of the pane it was opened from (or the window's centre),
        // as a small card that springs out to its own cell.
        let parent = focused.map { $0.layer?.presentation()?.frame ?? $0.frame } ?? bounds
        zoomed = nil
        weights = nil // a new pane: back to balanced
        rows = nil
        weightsFromAttention = false
        lastLevels = []
        panes.append(pane)
        let targets = targetFrames()
        let target = targets[panes.count - 1]
        let start = CGSize(width: target.width * 0.3, height: target.height * 0.3)
        pane.frame = CGRect(
            x: parent.midX - start.width / 2, y: parent.midY - start.height / 2,
            width: start.width, height: start.height,
        )
        pane.alphaValue = 0
        addSubview(pane, positioned: .above, relativeTo: nil)

        apply(targets, animated: true)
        pane.focus()
        onChange?()
        // After focus, so it plays over the focus border animation.
        pane.flashArrival(duration: springDuration + 0.3)
    }

    func closeFocused() {
        guard let focused else { return }
        remove(focused)
    }

    private func wire(_ pane: PaneView) {
        pane.onShellPicked = { [weak self] shell in
            self?.settings.lastShell = shell.name
            self?.onChange?()
        }
        pane.onFocus = { [weak self] in self?.paneDidFocus($0) }
        pane.onTitleChange = { [weak self] pane in
            guard let self, pane === focused else { return }
            onTitleChange?(pane.title)
        }
        pane.onWorkingDirectoryChange = { [weak self] _ in self?.onChange?() }
        pane.onSessionChange = { [weak self] _ in self?.onChange?() }
        pane.onAttentionChange = { [weak self] _ in self?.updateAttention() }
        pane.onActivityChange = { [weak self] _ in self?.onActivityChange?() }
        pane.onHeaderDrag = { [weak self] pane, phase, point in self?.headerDrag(pane, phase, point) }
        pane.onExit = { [weak self] in self?.remove($0) }
        pane.onCloseRequest = { [weak self] in self?.remove($0) }
        pane.isBroadcasting = broadcasting
        pane.onInput = { [weak self] source, input in
            guard let self else { return }
            let targets = Broadcast.targets(
                from: panes.firstIndex(of: source), running: panes.map { $0.terminal != nil }, enabled: broadcasting,
            )
            for index in targets { panes[index].replay(input) }
        }
    }

    // MARK: - Session

    /// This grid as a saved tab: the panes worth saving, in grid order
    /// (those running a shell; a pane still showing its menu is skipped),
    /// with focus, zoom and layout. The name and color belong to the tab.
    func snapshot() -> Session.Tab {
        var saved: [Session.Pane] = []
        var focusedIndex: Int?
        var zoomedIndex: Int?
        for pane in panes {
            guard let shell = pane.shell else { continue }
            if pane === focused { focusedIndex = saved.count }
            if pane === zoomed { zoomedIndex = saved.count }
            saved.append(.init(shell: shell.name, workingDirectory: pane.workingDirectory,
                               sessionID: settings.keepShellsRunning ? pane.sessionID : nil))
        }
        // Weights only make sense for the full pane set; a pane still in its
        // menu is not saved, so they would not fit.
        let complete = saved.count == panes.count
        let kept = complete && !weightsFromAttention ? weights : nil
        return Session.Tab(
            panes: saved, focused: focusedIndex, zoomed: zoomedIndex, layout: mode, weights: kept,
            rows: complete ? rows : nil, rotated: rotated ? true : nil,
        )
    }

    /// Rebuilds a saved tab's panes, without animation. A saved shell
    /// that is no longer installed gets the shell menu instead.
    func restore(_ tab: Session.Tab) {
        let shells = shells
        for saved in tab.panes {
            let shell = shells.first { $0.name == saved.shell && $0.isInstalled }
            let pane = PaneView(
                controllerFor: controllerFor,
                workingDirectory: saved.workingDirectory,
                shells: shells,
                shell: shell,
                preferred: ShellCatalog.remembered(settings.lastShell, in: shells),
                sessionID: shell == nil ? nil : saved.sessionID,
            )
            wire(pane)
            panes.append(pane)
            addSubview(pane)
        }
        zoomed = tab.zoomed.map { panes[$0] }
        mode = tab.layout ?? .grid
        weights = tab.weights
        rows = tab.rows
        rotated = tab.rotated ?? false
        apply(targetFrames(), animated: false)
        (tab.focused.map { panes[$0] } ?? panes.last)?.focus()
    }

    /// Ends every pane's shell (the window is closing for good, or
    /// ghostgrid is quitting without keeping shells).
    func endAllShells() {
        panes.forEach { $0.endShell() }
    }

    /// Takes `pane` out of this grid with its shell still running: it is
    /// moving to another tab. The last pane leaving empties the tab.
    func detach(_ pane: PaneView) {
        guard let index = panes.firstIndex(of: pane) else { return }
        panes.remove(at: index)
        pane.removeFromSuperview()
        pane.isDropTarget = false
        weights = nil
        rows = nil
        weightsFromAttention = false
        lastLevels = []
        if zoomed === pane { zoomed = nil }
        if focused === pane { focused = nil }
        onChange?()
        guard !panes.isEmpty else {
            onEmpty?()
            return
        }
        apply(targetFrames(), animated: true)
        panes[max(0, index - 1)].focus()
    }

    /// Takes in a pane from another tab (see detach), at the end of the
    /// grid, and focuses it.
    func adopt(_ pane: PaneView) {
        wire(pane)
        pane.isFocusedPane = false
        zoomed = nil
        weights = nil
        rows = nil
        weightsFromAttention = false
        lastLevels = []
        panes.append(pane)
        addSubview(pane, positioned: .above, relativeTo: nil)
        apply(targetFrames(), animated: true)
        pane.focus()
        onChange?()
    }

    private func remove(_ pane: PaneView) {
        guard let index = panes.firstIndex(of: pane) else { return }
        pane.endShell()
        panes.remove(at: index)
        weights = nil // one pane fewer: back to balanced
        rows = nil
        weightsFromAttention = false
        lastLevels = []
        if zoomed === pane { zoomed = nil }

        pane.shrinkContent(by: 0.84, duration: closeDuration, curve: ease)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = closeDuration
            context.timingFunction = ease
            context.allowsImplicitAnimation = true
            let frame = pane.frame
            pane.animator().frame = frame.insetBy(dx: frame.width * 0.08, dy: frame.height * 0.08)
            pane.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { pane.removeFromSuperview() }
        }

        onChange?()
        guard !panes.isEmpty else {
            onEmpty?()
            return
        }
        apply(targetFrames(), animated: true)
        panes[max(0, index - 1)].focus()
    }

    // MARK: - Focus and zoom

    func focusNext(_ step: Int) {
        guard let focused, let index = panes.firstIndex(of: focused), panes.count > 1 else { return }
        let next = (index + step + panes.count) % panes.count
        if zoomed != nil { zoomed = panes[next]; apply(targetFrames(), animated: true) }
        panes[next].focus()
    }

    func focus(_ direction: GridLayout.Direction) {
        guard zoomed == nil, let focused, let index = panes.firstIndex(of: focused) else { return }
        let frames = GridLayout.frames(count: panes.count, in: bounds, gap: gap, mode: mode, weights: weights, rows: rows, rotated: rotated)
        if let next = GridLayout.neighbor(of: index, in: frames, direction: direction) {
            panes[next].focus()
        }
    }

    /// Focuses the pane at `index` (grid order); while zoomed, zooms it.
    func focusPane(at index: Int) {
        guard panes.indices.contains(index) else { return }
        if zoomed != nil {
            zoomed = panes[index]
            apply(targetFrames(), animated: true)
        }
        panes[index].focus()
    }

    func toggleZoom() {
        guard let focused, panes.count > 1 else { return }
        zoomed = zoomed == nil ? focused : nil
        apply(targetFrames(), animated: true)
        focused.focus()
        onChange?()
    }

    // MARK: - Reordering and layouts

    /// Moves the focused pane onto its neighbour in `direction` (see
    /// GridLayout.move: into a row of another shape, its row goes with it);
    /// focus moves with the pane.
    func swapFocused(_ direction: GridLayout.Direction) {
        guard zoomed == nil, let focused, let index = panes.firstIndex(of: focused) else { return }
        let frames = GridLayout.frames(count: panes.count, in: bounds, gap: gap, mode: mode, weights: weights, rows: rows, rotated: rotated)
        guard let other = GridLayout.neighbor(of: index, in: frames, direction: direction) else { return }
        movePane(index, onto: other)
    }

    /// Moves the focused pane to the first slot: the big one in Main + Stack.
    func makeFocusedMain() {
        guard let focused, let index = panes.firstIndex(of: focused), index != 0 else { return }
        swapPanes(index, 0)
    }

    private func swapPanes(_ a: Int, _ b: Int) {
        panes.swapAt(a, b)
        apply(targetFrames(), animated: true)
        focused?.focus()
        onChange?()
    }

    private func rearrangement(_ from: Int, onto to: Int) -> GridLayout.Rearrangement {
        GridLayout.move(from, onto: to, count: panes.count, mode: mode, rows: rows, weights: weights)
    }

    private func movePane(_ from: Int, onto to: Int) {
        let move = rearrangement(from, onto: to)
        if move.rows != rows {
            // The sizes moved with the rows: attention re-weighs from here.
            lastLevels = []
        }
        panes = move.order.map { panes[$0] }
        rows = move.rows
        weights = move.weights
        apply(targetFrames(), animated: true)
        focused?.focus()
        onChange?()
    }

    /// Pane > Rotate Layout (Cmd+Ctrl+R): stack the panes in a wide window
    /// (side by side in a tall one), or back.
    func toggleRotation() {
        rotated.toggle()
        apply(targetFrames(), animated: true)
        focused?.focus()
        onChange?()
    }

    func setMode(_ new: GridLayout.Mode) {
        guard new != mode else { return }
        mode = new
        weights = nil
        rows = nil
        weightsFromAttention = false
        lastLevels = []
        apply(targetFrames(), animated: true)
        onChange?()
    }

    /// Drag a pane by its header and drop it on another to move it there
    /// (see movePane). The pane follows the pointer; what it would move
    /// aside lights up: the pane under it, or that pane's whole row.
    /// Dragged onto a tab in any window's tab bar, the pane moves to that
    /// tab instead (onPaneDragOver / onPaneDrop).
    private func headerDrag(_ pane: PaneView, _ phase: PaneHeaderView.DragPhase, _ windowPoint: NSPoint) {
        guard zoomed == nil, let index = panes.firstIndex(of: pane) else { return }
        let point = convert(windowPoint, from: nil)
        let screen = window?.convertPoint(toScreen: windowPoint)
        switch phase {
        case .began:
            dragging = (pane, CGPoint(x: point.x - pane.frame.minX, y: point.y - pane.frame.minY))
            addSubview(pane, positioned: .above, relativeTo: nil)
            pane.animator().alphaValue = 0.92
        case .moved:
            guard let dragging else { return }
            pane.setFrameOrigin(NSPoint(x: point.x - dragging.grab.x, y: point.y - dragging.grab.y))
            let overTab = screen.map { onPaneDragOver?(pane, $0) == true } ?? false
            let target = overTab ? nil : GridLayout.index(at: point, in: targetFrames(), excluding: index).map { panes[$0] }
            if target !== dropTarget {
                dropTarget = target
                let lit = target.flatMap { panes.firstIndex(of: $0) }
                    .map { rearrangement(index, onto: $0).displaced.map { panes[$0] } } ?? []
                for pane in dropHighlight where !lit.contains(pane) { pane.isDropTarget = false }
                for pane in lit { pane.isDropTarget = true }
                dropHighlight = lit
            }
        case .ended:
            dragging = nil
            pane.animator().alphaValue = 1
            let target = dropTarget.flatMap { panes.firstIndex(of: $0) }
            dropHighlight.forEach { $0.isDropTarget = false }
            dropHighlight = []
            dropTarget = nil
            // Moved to another tab: it is no longer this grid's.
            if let screen, onPaneDrop?(pane, screen) == true { return }
            if let target {
                movePane(index, onto: target)
            } else {
                apply(targetFrames(), animated: true) // spring back
            }
        }
    }

    // MARK: - Resizing (drag the gap between panes)

    /// Pane > Equalize Panes (Cmd+Ctrl+=), or a double-click on a divider.
    func equalize() {
        let wasPaused = attentionPaused
        attentionPaused = false
        lastLevels = []
        guard weights != nil else {
            if wasPaused { updateAttention() }
            return
        }
        weights = nil
        weightsFromAttention = false
        apply(targetFrames(), animated: true)
        onChange?()
    }

    private var splitters: [Splitter] {
        guard zoomed == nil, dragging == nil else { return [] }
        return GridLayout.splitters(count: panes.count, in: bounds, gap: gap, mode: mode, weights: weights, rows: rows, rotated: rotated)
    }

    private func splitter(at point: NSPoint) -> Splitter? {
        splitters.first { $0.rect.contains(point) }
    }

    /// Dividers win over the panes they overlap (they are wider than a
    /// small gap), so the edge of a pane can be grabbed.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let superview, splitter(at: convert(point, from: superview)) != nil { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        for divider in splitters {
            let vertical = divider.rect.height > divider.rect.width
            addCursorRect(divider.rect, cursor: vertical ? .resizeLeftRight : .resizeUpDown)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let divider = splitter(at: point) else { return super.mouseDown(with: event) }
        if event.clickCount == 2 {
            equalize()
            return
        }
        resizing = (divider.kind, divider.rect.height > divider.rect.width, point, weights)
        // Your sizes win over the attention grid until Equalize Panes.
        attentionPaused = true
        weightsFromAttention = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let resizing else { return super.mouseDragged(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        let delta = resizing.vertical ? point.x - resizing.start.x : point.y - resizing.start.y
        weights = GridLayout.drag(
            resizing.kind, by: delta, count: panes.count, in: bounds, gap: gap, mode: mode,
            weights: resizing.weights, rows: rows, rotated: rotated, minimum: minimumPaneSize,
        )
        apply(targetFrames(), animated: false)
    }

    override func mouseUp(with event: NSEvent) {
        guard resizing != nil else { return super.mouseUp(with: event) }
        resizing = nil
        window?.invalidateCursorRects(for: self)
        onChange?()
    }

    private func paneDidFocus(_ pane: PaneView) {
        defer { onChange?() }
        focused = pane
        for candidate in panes {
            candidate.isFocusedPane = candidate === pane
        }
        onTitleChange?(pane.title)
    }

    // MARK: - Layout

    private func targetFrames() -> [CGRect] {
        let grid = GridLayout.frames(count: panes.count, in: bounds, gap: gap, mode: mode, weights: weights, rows: rows, rotated: rotated)
        guard let zoomed, let zoomIndex = panes.firstIndex(of: zoomed) else { return grid }
        // A zoomed pane takes the whole window; the rest keep their cells.
        var frames = grid
        frames[zoomIndex] = bounds.insetBy(dx: gap, dy: gap)
        return frames
    }

    /// The attention grid's soft move: slower, no overshoot.
    private static let gentleCurve = CubicBezier(0.4, 0, 0.2, 1)

    private func apply(_ frames: [CGRect], animated requested: Bool, gentle: Bool = false) {
        guard frames.count == panes.count else { return }
        window?.invalidateCursorRects(for: self)
        // Animations off in Settings: set frames directly. (Going through
        // animator() would still animate, with AppKit's default duration.)
        let curve = requested ? (gentle && springCurve != nil ? Self.gentleCurve : springCurve) : nil
        let duration = gentle ? 0.6 * GridView.slowdown : springDuration
        let animated = curve != nil
        let update = {
            for (pane, frame) in zip(self.panes, frames) {
                let visible = self.zoomed == nil || pane === self.zoomed
                let target = animated ? pane.animator() : pane
                target.frame = frame
                target.alphaValue = visible ? 1 : 0
            }
        }

        // The zoomed pane draws above its neighbours while it grows.
        if let zoomed { addSubview(zoomed, positioned: .above, relativeTo: nil) }
        for pane in panes {
            pane.terminal?.setSurfaceVisible(isShowing && (zoomed == nil || pane === zoomed))
        }

        guard let curve else {
            update()
            return
        }
        for (pane, frame) in zip(panes, frames) {
            // Start from what is on screen, in case an animation is running.
            let current = pane.layer?.presentation()?.bounds.size ?? pane.frame.size
            pane.animateContent(from: current, to: frame.size, duration: duration, curve: curve)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = timing(curve)
            context.allowsImplicitAnimation = true
            update()
        }
    }
}
