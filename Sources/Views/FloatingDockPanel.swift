import AppKit
import SwiftUI

final class NonActivatingDockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingDockController {
    private let store: DockStore
    private let onOpenConfigurator: (_ focusSegmentID: UUID?, _ openSuggestions: Bool) -> Void
    private let onCustomizeItem: (_ key: String, _ defaultName: String, _ accentColor: CodableColor) -> Void
    private let panel: NonActivatingDockPanel
    private let hostingView: NSHostingView<AnyView>

    private var screenObserver: NSObjectProtocol?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var spaceCheckTimer: Timer?
    private var dragWatchTimer: Timer?
    private var springLoadTimer: Timer?
    private var springLoadPendingKey: String?
    private var isInternalPanelDrag: Bool = false
    private var isAutoHiddenAway: Bool = false
    private var lastExpandedPanelFrame: NSRect = .zero

    init(
        store: DockStore,
        onOpenConfigurator: @escaping (_ focusSegmentID: UUID?, _ openSuggestions: Bool) -> Void,
        onCustomizeItem: @escaping (_ key: String, _ defaultName: String, _ accentColor: CodableColor) -> Void
    ) {
        self.store = store
        self.onOpenConfigurator = onOpenConfigurator
        self.onCustomizeItem = onCustomizeItem

        self.panel = NonActivatingDockPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.hostingView = NSHostingView(rootView: AnyView(EmptyView()))
        configurePanel()

        let rootView = DockBarView(
            store: store,
            onOpenConfigurator: onOpenConfigurator,
            onCustomizeItem: onCustomizeItem,
            onSizeChanged: { [weak self] in
                DispatchQueue.main.async {
                    self?.layoutPanel(animated: true)
                }
            }
        )
        self.hostingView.rootView = AnyView(rootView)
        self.hostingView.translatesAutoresizingMaskIntoConstraints = false
        self.panel.contentView = self.hostingView

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.layoutPanel(animated: false)
            }
        }

        setupMouseMonitors()
        startSpaceMonitor()
        layoutPanel(animated: false)
        panel.orderFrontRegardless()
    }

    func cleanup() {
        spaceCheckTimer?.invalidate()
        spaceCheckTimer = nil
        dragWatchTimer?.invalidate()
        dragWatchTimer = nil
        cancelSpringLoad()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
        panel.orderOut(nil)
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .fullScreenAuxiliary,
            .ignoresCycle
        ]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false
    }

    func setVisible(_ visible: Bool) {
        store.isDockVisible = visible
        if visible {
            isAutoHiddenAway = false
            layoutPanel(animated: false)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    func layoutPanel(animated: Bool) {
        guard store.isDockVisible else { return }
        guard let screen = targetScreen() else { return }

        hostingView.layoutSubtreeIfNeeded()
        var fitting = hostingView.fittingSize
        fitting.width = max(fitting.width, 200)
        fitting.height = max(fitting.height, 84)

        let visibleFrame = screen.visibleFrame
        let maxW = visibleFrame.width - 24
        let maxH = visibleFrame.height - 24
        let width = min(fitting.width, maxW)
        let height = min(fitting.height, maxH)
        let offset = CGFloat(store.settings.edgeOffset)

        let origin: NSPoint
        switch store.settings.dockPosition {
        case .bottomFloating:
            let x = visibleFrame.midX - (width / 2)
            let y = visibleFrame.minY + offset
            origin = NSPoint(x: round(x), y: round(y))

        case .topFloating:
            let x = visibleFrame.midX - (width / 2)
            let y = visibleFrame.maxY - height - offset
            origin = NSPoint(x: round(x), y: round(y))

        case .leftFloating:
            let x = visibleFrame.minX + offset
            let y = visibleFrame.midY - (height / 2)
            origin = NSPoint(x: round(x), y: round(y))

        case .rightFloating:
            let x = visibleFrame.maxX - width - offset
            let y = visibleFrame.midY - (height / 2)
            origin = NSPoint(x: round(x), y: round(y))
        }

        let targetFrame = NSRect(origin: origin, size: NSSize(width: round(width), height: round(height)))
        lastExpandedPanelFrame = targetFrame

        // Never animate NSWindow.setFrame across expand/minimize — the transparent panel stays
        // pre-sized to the dock's natural bounding box (clicks pass right through alpha=0 regions),
        // letting Core Animation / SwiftUI run the expand/minimize morph purely on the GPU at 120fps!
        let sizeChanged = abs(panel.frame.width - targetFrame.width) > 1
            || abs(panel.frame.height - targetFrame.height) > 1
            || abs(panel.frame.origin.x - targetFrame.origin.x) > 1
            || abs(panel.frame.origin.y - targetFrame.origin.y) > 1

        if sizeChanged {
            panel.setFrame(targetFrame, display: true)
        }

        applyAutoHideVisibility()
    }

    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first ?? NSScreen.main
    }

    /// Computes the actual visual body rect of the expanded dock (excluding the transparent top hover tooltip space).
    private func visualExpandedDockRect(on screen: NSScreen) -> NSRect {
        let baseFrame: NSRect
        if lastExpandedPanelFrame.width > 120 && lastExpandedPanelFrame.height > 60 {
            baseFrame = lastExpandedPanelFrame
        } else {
            let visible = screen.visibleFrame
            let offset = CGFloat(store.settings.edgeOffset)
            let estHeight = CGFloat(store.settings.iconSize) + (store.settings.showSegmentLabels ? 56 : 32)
            switch store.settings.dockPosition {
            case .bottomFloating:
                baseFrame = NSRect(x: visible.minX + 120, y: visible.minY + offset, width: max(400, visible.width - 240), height: estHeight + 34)
            case .topFloating:
                baseFrame = NSRect(x: visible.minX + 120, y: visible.maxY - estHeight - 34 - offset, width: max(400, visible.width - 240), height: estHeight + 34)
            case .leftFloating:
                baseFrame = NSRect(x: visible.minX + offset, y: visible.minY + 120, width: estHeight + 24, height: max(400, visible.height - 240))
            case .rightFloating:
                baseFrame = NSRect(x: visible.maxX - estHeight - 24 - offset, y: visible.minY + 120, width: estHeight + 24, height: max(400, visible.height - 240))
            }
        }

        // Trim transparent hover-tooltip margin on horizontal docks so windows right above the pods aren't flagged.
        if !store.settings.dockPosition.isVertical {
            let trimmedHeight = max(48, baseFrame.height - 30)
            return NSRect(x: baseFrame.minX + 8, y: baseFrame.minY + 4, width: max(80, baseFrame.width - 16), height: trimmedHeight)
        }
        return baseFrame.insetBy(dx: 4, dy: 4)
    }

    // MARK: - Window Space Detection & Reservation

    private func startSpaceMonitor() {
        spaceCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateWindowSpace()
            }
        }
        // Lightweight pointer-state watcher so spring-loaded drag hover works reliably even during
        // Finder/Chrome/Slack modal NSDraggingSessions that suppress global .leftMouseDragged events.
        dragWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let leftDown = (NSEvent.pressedMouseButtons & 1) != 0
                if leftDown {
                    if !self.isInternalPanelDrag {
                        self.handleDragHover(mouseLocation: NSEvent.mouseLocation)
                    }
                } else {
                    self.isInternalPanelDrag = false
                    if self.store.isDraggingExternalItem || self.store.dragHoveredBundleID != nil {
                        self.cancelSpringLoad()
                        self.store.isDraggingExternalItem = false
                        self.store.dragHoveredBundleID = nil
                        self.store.springLoadedBundleID = nil
                        self.evaluateWindowSpace()
                    }
                }
            }
        }
    }

    private func activeInteractiveRect() -> NSRect {
        if store.isEffectivelyMinimized {
            let f = panel.frame
            let pillW: CGFloat = store.settings.dockPosition.isVertical ? 52 : min(240, f.width)
            let pillH: CGFloat = store.settings.dockPosition.isVertical ? min(200, f.height) : 52
            switch store.settings.dockPosition {
            case .bottomFloating:
                return NSRect(x: f.midX - pillW / 2, y: f.minY, width: pillW, height: pillH)
            case .topFloating:
                return NSRect(x: f.midX - pillW / 2, y: f.maxY - pillH, width: pillW, height: pillH)
            case .leftFloating:
                return NSRect(x: f.minX, y: f.midY - pillH / 2, width: pillW, height: pillH)
            case .rightFloating:
                return NSRect(x: f.maxX - pillW, y: f.midY - pillH / 2, width: pillW, height: pillH)
            }
        }
        return panel.frame.insetBy(dx: -16, dy: -16)
    }

    func evaluateWindowSpace() {
        guard store.isDockVisible, let screen = targetScreen() else { return }

        let visualRect = visualExpandedDockRect(on: screen)
        let mouseLocation = NSEvent.mouseLocation
        let mouseInDock = activeInteractiveRect().contains(mouseLocation)
        let nearEdge = isMouseNearDockEdge(mouseLocation, screen: screen)

        switch store.settings.spaceBehavior {
        case .alwaysFloating:
            if store.isAutoDodging {
                store.isAutoDodging = false
                store.isPeekingOverlappingWindow = false
            }
            setPanelLevel(.floating)

        case .behindWindows:
            if store.isAutoDodging {
                store.isAutoDodging = false
                store.isPeekingOverlappingWindow = false
            }
            if store.isDraggingExternalItem || mouseInDock || nearEdge || store.isEffectivelyMinimized {
                setPanelLevel(.floating)
            } else {
                let overlapping = WindowSpaceManager.hasOverlappingAppWindow(withAppKitRect: visualRect)
                setPanelLevel(overlapping ? .normal : .floating)
            }

        case .reserveSpace:
            if WindowSpaceManager.isAccessibilityTrusted {
                if store.isAutoDodging {
                    store.isAutoDodging = false
                    store.isPeekingOverlappingWindow = false
                }
                setPanelLevel(.floating)
                if !store.isEffectivelyMinimized {
                    WindowSpaceManager.enforceReservedSpace(
                        dockVisualAppKitRect: visualRect,
                        position: store.settings.dockPosition,
                        screen: screen
                    )
                }
            } else {
                // Gracefully fall back to Smart Dodge until Accessibility permission is granted.
                applySmartDodge(visualRect: visualRect, mouseInDock: mouseInDock, nearEdge: nearEdge)
            }

        case .smartDodge:
            applySmartDodge(visualRect: visualRect, mouseInDock: mouseInDock, nearEdge: nearEdge)
        }
    }

    private func applySmartDodge(visualRect: NSRect, mouseInDock: Bool, nearEdge: Bool) {
        setPanelLevel(.floating)
        let overlapping = WindowSpaceManager.hasOverlappingAppWindow(withAppKitRect: visualRect)

        if store.isAutoDodging != overlapping {
            store.isAutoDodging = overlapping
            if !overlapping {
                store.isPeekingOverlappingWindow = false
            }
        }

        // If peeking over an overlapping window, tuck smoothly back once mouse leaves the dock area
        if store.isAutoDodging && store.isPeekingOverlappingWindow && !mouseInDock && !nearEdge {
            store.isPeekingOverlappingWindow = false
        }
    }

    private func setPanelLevel(_ level: NSWindow.Level) {
        if panel.level != level {
            panel.level = level
        }
    }

    // MARK: - Mouse, Drag-Hover, Spring-Loading & Auto-Hide Monitors

    private func setupMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            Task { @MainActor [weak self] in
                self?.handlePointerEvent(type: type, mouseLocation: NSEvent.mouseLocation, isLocal: false)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            let isInDockPanel = (event.window === self?.panel)
            Task { @MainActor [weak self] in
                self?.handlePointerEvent(type: type, mouseLocation: NSEvent.mouseLocation, isLocal: isInDockPanel)
            }
            return event
        }
    }

    private func handlePointerEvent(type: NSEvent.EventType, mouseLocation: NSPoint, isLocal: Bool) {
        if type == .leftMouseDown {
            isInternalPanelDrag = isLocal
            return
        }

        if type == .leftMouseUp {
            isInternalPanelDrag = false
            cancelSpringLoad()
            if store.isDraggingExternalItem {
                // Slight delay so any direct drop handler finishes cleanly before re-tucking
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self else { return }
                    if NSEvent.pressedMouseButtons == 0 {
                        self.store.isDraggingExternalItem = false
                        self.store.dragHoveredBundleID = nil
                        self.store.springLoadedBundleID = nil
                        self.evaluateWindowSpace()
                    }
                }
            }
            return
        }

        if type == .leftMouseDragged {
            if !isInternalPanelDrag {
                handleDragHover(mouseLocation: mouseLocation)
            }
            return
        }

        handleMouseMoved(mouseLocation)
    }

    private func handleDragHover(mouseLocation: NSPoint) {
        guard store.isDockVisible, let screen = targetScreen() else { return }
        let hitZone = activeInteractiveRect().insetBy(dx: -24, dy: -20)
        let nearEdge = isMouseNearDockEdge(mouseLocation, screen: screen)
        let overExpandedDock = panel.frame.insetBy(dx: -16, dy: -16).contains(mouseLocation)

        if hitZone.contains(mouseLocation) || nearEdge {
            if !store.isDraggingExternalItem {
                store.isDraggingExternalItem = true
            }
            if isAutoHiddenAway {
                isAutoHiddenAway = false
                applyAutoHideVisibility()
            }
            setPanelLevel(.floating)
            panel.orderFrontRegardless()
        } else if store.isDraggingExternalItem && !overExpandedDock {
            cancelSpringLoad()
            store.isDraggingExternalItem = false
            store.dragHoveredBundleID = nil
            store.springLoadedBundleID = nil
            evaluateWindowSpace()
            return
        }

        // Spring-loaded hover detection over individual app icons & pinned links (works for ANY dragged content!)
        guard !store.isEffectivelyMinimized, panel.frame.contains(mouseLocation) else {
            cancelSpringLoad()
            store.dragHoveredBundleID = nil
            return
        }

        let localBottomLeft = panel.convertPoint(fromScreen: mouseLocation)
        let localTopLeft = CGPoint(x: localBottomLeft.x, y: panel.frame.height - localBottomLeft.y)

        if let matchedApp = store.appIconFrames.first(where: { $0.value.insetBy(dx: -4, dy: -6).contains(localTopLeft) }) {
            let bundleID = matchedApp.key
            if store.dragHoveredBundleID != bundleID {
                store.dragHoveredBundleID = bundleID
                scheduleSpringLoad(key: "app:\(bundleID)") { [weak self] in
                    self?.store.springLoadActivateApp(bundleID: bundleID)
                }
            }
        } else if let matchedLink = store.linkIconFrames.first(where: { $0.value.insetBy(dx: -4, dy: -6).contains(localTopLeft) }) {
            let linkID = matchedLink.key
            let linkKey = "link:\(linkID.uuidString)"
            if store.dragHoveredBundleID != linkKey {
                store.dragHoveredBundleID = linkKey
                scheduleSpringLoad(key: linkKey) { [weak self] in
                    self?.store.springLoadOpenLink(linkID: linkID)
                }
            }
        } else {
            cancelSpringLoad()
            store.dragHoveredBundleID = nil
        }
    }

    private func scheduleSpringLoad(key: String, action: @escaping @MainActor () -> Void) {
        if springLoadPendingKey == key { return }
        cancelSpringLoad()
        springLoadPendingKey = key
        // Matches macOS native Dock spring-load dwell (~0.55s)
        springLoadTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.springLoadPendingKey == key else { return }
                self.springLoadPendingKey = nil
                self.springLoadTimer = nil
                action()
            }
        }
    }

    private func cancelSpringLoad() {
        springLoadTimer?.invalidate()
        springLoadTimer = nil
        springLoadPendingKey = nil
    }

    private func handleMouseMoved(_ mouseLocation: NSPoint) {
        if store.isDraggingExternalItem && NSEvent.pressedMouseButtons == 0 {
            cancelSpringLoad()
            store.isDraggingExternalItem = false
            store.dragHoveredBundleID = nil
            store.springLoadedBundleID = nil
        }

        evaluateAutoHide(mouseLocation: mouseLocation)

        guard store.isDockVisible, let screen = targetScreen() else { return }
        let mouseInDock = activeInteractiveRect().contains(mouseLocation)
        let nearEdge = isMouseNearDockEdge(mouseLocation, screen: screen)

        if store.settings.spaceBehavior == .behindWindows {
            if mouseInDock || nearEdge {
                setPanelLevel(.floating)
            }
        } else if (store.settings.spaceBehavior == .smartDodge || (store.settings.spaceBehavior == .reserveSpace && !WindowSpaceManager.isAccessibilityTrusted)) {
            if store.isAutoDodging && store.isPeekingOverlappingWindow && !mouseInDock && !nearEdge {
                store.isPeekingOverlappingWindow = false
            }
        }
    }

    private func isMouseNearDockEdge(_ mouseLocation: NSPoint, screen: NSScreen) -> Bool {
        let visibleFrame = screen.visibleFrame
        let hotZone: CGFloat = 24
        switch store.settings.dockPosition {
        case .bottomFloating:
            return mouseLocation.y <= visibleFrame.minY + hotZone &&
                mouseLocation.x >= visibleFrame.minX && mouseLocation.x <= visibleFrame.maxX
        case .topFloating:
            return mouseLocation.y >= visibleFrame.maxY - hotZone &&
                mouseLocation.x >= visibleFrame.minX && mouseLocation.x <= visibleFrame.maxX
        case .leftFloating:
            return mouseLocation.x <= visibleFrame.minX + hotZone &&
                mouseLocation.y >= visibleFrame.minY && mouseLocation.y <= visibleFrame.maxY
        case .rightFloating:
            return mouseLocation.x >= visibleFrame.maxX - hotZone &&
                mouseLocation.y >= visibleFrame.minY && mouseLocation.y <= visibleFrame.maxY
        }
    }

    private func evaluateAutoHide(mouseLocation: NSPoint) {
        guard store.isDockVisible else { return }
        if !store.settings.autoHide {
            if isAutoHiddenAway {
                isAutoHiddenAway = false
                applyAutoHideVisibility()
            }
            return
        }

        guard let screen = targetScreen() else { return }
        let expandedPanelFrame = panel.frame.insetBy(dx: -18, dy: -18)
        let nearEdge = isMouseNearDockEdge(mouseLocation, screen: screen)

        let shouldShow = nearEdge || (!isAutoHiddenAway && expandedPanelFrame.contains(mouseLocation))
        let newHidden = !shouldShow
        if newHidden != isAutoHiddenAway {
            isAutoHiddenAway = newHidden
            applyAutoHideVisibility()
        }
    }

    private func applyAutoHideVisibility() {
        let shouldHide = store.settings.autoHide && isAutoHiddenAway && !store.isDraggingExternalItem
        let targetAlpha: CGFloat = shouldHide ? 0.0 : 1.0
        panel.ignoresMouseEvents = (targetAlpha == 0.0)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28 * store.settings.animationScale
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = targetAlpha
        }
    }
}
