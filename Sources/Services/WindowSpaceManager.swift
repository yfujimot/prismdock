import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
enum WindowSpaceManager {
    private static let ignoredOwners: Set<String> = [
        "PrismDock",
        "Dock",
        "Window Server",
        "Control Center",
        "Notification Center",
        "Spotlight",
        "Wallpaper"
    ]

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func appKitRectToCGRect(_ rect: NSRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let cgY = primaryHeight - rect.maxY
        return CGRect(x: rect.minX, y: cgY, width: rect.width, height: rect.height)
    }

    /// Detects whether any other visible, normal-layer app window overlaps the given AppKit rect.
    static func hasOverlappingAppWindow(withAppKitRect dockVisualRect: NSRect) -> Bool {
        let dockCGRect = appKitRectToCGRect(dockVisualRect)
        let selfPID = ProcessInfo.processInfo.processIdentifier

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID != selfPID else {
                continue
            }

            if let ownerName = info[kCGWindowOwnerName as String] as? String,
               ignoredOwners.contains(ownerName) {
                continue
            }

            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let x = boundsDict["X"] as? Double,
                  let y = boundsDict["Y"] as? Double,
                  let width = boundsDict["Width"] as? Double,
                  let height = boundsDict["Height"] as? Double else {
                continue
            }

            // Ignore tiny floating toolbars/helpers
            if width < 140 || height < 90 {
                continue
            }

            let windowRect = CGRect(x: x, y: y, width: width, height: height)
            if windowRect.intersects(dockCGRect) {
                return true
            }
        }

        return false
    }

    /// Gently keeps regular app windows clear of PrismDock's reserved band when Reserve Space mode is active.
    /// Never moves windows while the user is actively dragging/resizing (mouse button pressed).
    static func enforceReservedSpace(
        dockVisualAppKitRect: NSRect,
        position: DockPosition,
        screen: NSScreen
    ) {
        guard isAccessibilityTrusted else { return }
        guard NSEvent.pressedMouseButtons == 0 else { return }

        let dockCGRect = appKitRectToCGRect(dockVisualAppKitRect)
        let visibleCGRect = appKitRectToCGRect(screen.visibleFrame)
        let margin: CGFloat = 6
        let selfPID = ProcessInfo.processInfo.processIdentifier

        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != selfPID
        }

        for app in runningApps {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var windowsRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
            guard err == .success, let windows = windowsRef as? [AXUIElement] else { continue }

            for window in windows {
                // Skip fullscreen or non-standard utility windows
                if isFullScreen(window) { continue }
                if let subrole = stringAttribute(window, kAXSubroleAttribute as CFString),
                   subrole != (kAXStandardWindowSubrole as String) {
                    continue
                }

                guard let pos = pointAttribute(window, kAXPositionAttribute as CFString),
                      let size = sizeAttribute(window, kAXSizeAttribute as CFString) else {
                    continue
                }

                let winRect = CGRect(origin: pos, size: size)
                // Only adjust windows primarily on this screen
                guard visibleCGRect.intersects(winRect) else { continue }
                guard winRect.intersects(dockCGRect.insetBy(dx: -2, dy: -2)) else { continue }

                var newOrigin = pos
                var newSize = size
                var changed = false

                switch position {
                case .bottomFloating:
                    let maxAllowedBottom = dockCGRect.minY - margin
                    if winRect.maxY > maxAllowedBottom {
                        let availableHeight = max(240, maxAllowedBottom - visibleCGRect.minY)
                        if winRect.height <= availableHeight {
                            newOrigin.y = max(visibleCGRect.minY, maxAllowedBottom - winRect.height)
                        } else {
                            newOrigin.y = visibleCGRect.minY
                            newSize.height = availableHeight
                        }
                        changed = true
                    }

                case .topFloating:
                    let minAllowedTop = dockCGRect.maxY + margin
                    if winRect.minY < minAllowedTop {
                        let availableHeight = max(240, visibleCGRect.maxY - minAllowedTop)
                        newOrigin.y = minAllowedTop
                        if winRect.height > availableHeight {
                            newSize.height = availableHeight
                        }
                        changed = true
                    }

                case .leftFloating:
                    let minAllowedLeft = dockCGRect.maxX + margin
                    if winRect.minX < minAllowedLeft {
                        let availableWidth = max(320, visibleCGRect.maxX - minAllowedLeft)
                        newOrigin.x = minAllowedLeft
                        if winRect.width > availableWidth {
                            newSize.width = availableWidth
                        }
                        changed = true
                    }

                case .rightFloating:
                    let maxAllowedRight = dockCGRect.minX - margin
                    if winRect.maxX > maxAllowedRight {
                        let availableWidth = max(320, maxAllowedRight - visibleCGRect.minX)
                        if winRect.width <= availableWidth {
                            newOrigin.x = max(visibleCGRect.minX, maxAllowedRight - winRect.width)
                        } else {
                            newOrigin.x = visibleCGRect.minX
                            newSize.width = availableWidth
                        }
                        changed = true
                    }
                }

                if changed {
                    if abs(newOrigin.x - pos.x) > 1 || abs(newOrigin.y - pos.y) > 1 {
                        setPointAttribute(window, kAXPositionAttribute as CFString, newOrigin)
                    }
                    if abs(newSize.width - size.width) > 1 || abs(newSize.height - size.height) > 1 {
                        setSizeAttribute(window, kAXSizeAttribute as CFString, newSize)
                    }
                }
            }
        }
    }

    // MARK: - AXUIElement Helpers

    private static func isFullScreen(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &value)
        return err == .success && (value as? Bool) == true
    }

    private static func stringAttribute(_ element: AXUIElement, _ attr: CFString) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private static func pointAttribute(_ element: AXUIElement, _ attr: CFString) -> CGPoint? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr, &value)
        guard err == .success, let raw = value, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let axValue = raw as! AXValue
        var pt = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &pt) ? pt : nil
    }

    private static func sizeAttribute(_ element: AXUIElement, _ attr: CFString) -> CGSize? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr, &value)
        guard err == .success, let raw = value, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let axValue = raw as! AXValue
        var sz = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &sz) ? sz : nil
    }

    private static func setPointAttribute(_ element: AXUIElement, _ attr: CFString, _ point: CGPoint) {
        var pt = point
        if let val = AXValueCreate(.cgPoint, &pt) {
            AXUIElementSetAttributeValue(element, attr, val)
        }
    }

    private static func setSizeAttribute(_ element: AXUIElement, _ attr: CFString, _ size: CGSize) {
        var sz = size
        if let val = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(element, attr, val)
        }
    }
}
