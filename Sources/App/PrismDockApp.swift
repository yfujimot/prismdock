import AppKit
import SwiftUI

@main
struct PrismDockMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: DockStore!
    private var dockController: FloatingDockController!
    private var statusItem: NSStatusItem!
    private var configuratorWindow: NSWindow?
    private var iconCustomizerWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = DockStore()
        dockController = FloatingDockController(
            store: store,
            onOpenConfigurator: { [weak self] focusSegmentID, openSuggestions in
                self?.openConfigurator(focusSegmentID: focusSegmentID, openSuggestions: openSuggestions)
            },
            onCustomizeItem: { [weak self] key, defaultName, accentColor in
                self?.openIconCustomizer(itemKey: key, defaultName: defaultName, accentColor: accentColor)
            }
        )
        setupMenuBarItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        dockController?.cleanup()
        store?.cleanup()
    }

    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: "PrismDock")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "PrismDock — Segmented Liquid Glass Dock"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        populateMenu(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateMenu(menu)
    }

    private func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let titleItem = NSMenuItem(title: "PrismDock — \(LicenseManager.shared.status.badgeText)", action: #selector(openLicenseAction), keyEquivalent: "")
        titleItem.target = self
        menu.addItem(titleItem)

        menu.addItem(NSMenuItem.separator())

        let minimizeItem = NSMenuItem(
            title: store.isEffectivelyMinimized ? "Restore Floating Dock" : "Minimize to Compact Button",
            action: #selector(toggleMinimizeAction),
            keyEquivalent: "m"
        )
        minimizeItem.target = self
        menu.addItem(minimizeItem)

        let toggleItem = NSMenuItem(
            title: store.isDockVisible ? "Hide Floating Dock" : "Show Floating Dock",
            action: #selector(toggleDockVisibility),
            keyEquivalent: "d"
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let configureItem = NSMenuItem(
            title: "Configure Segments, Tags & Space…",
            action: #selector(openConfiguratorAction),
            keyEquivalent: ","
        )
        configureItem.target = self
        menu.addItem(configureItem)

        let suggestionsItem = NSMenuItem(
            title: "Add Segment from Suggestions…",
            action: #selector(openSuggestionsAction),
            keyEquivalent: "n"
        )
        suggestionsItem.target = self
        menu.addItem(suggestionsItem)

        menu.addItem(NSMenuItem.separator())

        let spaceMenu = NSMenu()
        for mode in WindowSpaceBehavior.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectSpaceBehavior(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = store.settings.spaceBehavior == mode ? .on : .off
            spaceMenu.addItem(item)
        }
        let spaceRoot = NSMenuItem(title: "Window Space Mode", action: nil, keyEquivalent: "")
        spaceRoot.submenu = spaceMenu
        menu.addItem(spaceRoot)

        let surfaceMenu = NSMenu()
        for mode in SegmentBackgroundMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectBackgroundMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = store.settings.backgroundMode == mode ? .on : .off
            surfaceMenu.addItem(item)
        }
        let surfaceRoot = NSMenuItem(title: "Segment Surface Mode", action: nil, keyEquivalent: "")
        surfaceRoot.submenu = surfaceMenu
        menu.addItem(surfaceRoot)

        let positionMenu = NSMenu()
        for pos in DockPosition.allCases {
            let item = NSMenuItem(title: pos.title, action: #selector(selectDockPosition(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = pos.rawValue
            item.state = store.settings.dockPosition == pos ? .on : .off
            positionMenu.addItem(item)
        }
        let positionRoot = NSMenuItem(title: "Dock Position", action: nil, keyEquivalent: "")
        positionRoot.submenu = positionMenu
        menu.addItem(positionRoot)

        let refreshItem = NSMenuItem(
            title: "Refresh Apps & Sessions",
            action: #selector(refreshAppsAction),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit PrismDock",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleMinimizeAction() {
        store.toggleMinimized()
    }

    @objc private func toggleDockVisibility() {
        dockController.setVisible(!store.isDockVisible)
    }

    @objc private func openConfiguratorAction() {
        openConfigurator(focusSegmentID: nil, openSuggestions: false)
    }

    @objc private func openLicenseAction() {
        openConfigurator(focusSegmentID: nil, openSuggestions: false, initialTab: .license)
    }

    @objc private func openSuggestionsAction() {
        openConfigurator(focusSegmentID: nil, openSuggestions: true)
    }

    @objc private func selectSpaceBehavior(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = WindowSpaceBehavior(rawValue: raw) else { return }
        store.settings.spaceBehavior = mode
        store.commitMutation()
        dockController.evaluateWindowSpace()
    }

    @objc private func selectBackgroundMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = SegmentBackgroundMode(rawValue: raw) else { return }
        store.settings.backgroundMode = mode
        store.commitMutation()
    }

    @objc private func selectDockPosition(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let pos = DockPosition(rawValue: raw) else { return }
        store.settings.dockPosition = pos
        store.commitMutation()
        dockController.layoutPanel(animated: true)
    }

    @objc private func refreshAppsAction() {
        IconCache.shared.clear()
        store.refreshInstalledApps()
        store.refreshLiveState()
        dockController.layoutPanel(animated: true)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    func openConfigurator(
        focusSegmentID: UUID?,
        openSuggestions: Bool,
        initialTab: ConfiguratorTab = .segments
    ) {
        let rootView = ConfiguratorView(
            store: store,
            initialSegmentID: focusSegmentID,
            openSuggestions: openSuggestions,
            initialTab: initialTab
        )

        if let existing = configuratorWindow {
            existing.contentView = NSHostingView(rootView: rootView)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PrismDock — Segments, Tags & Space"
        window.titlebarAppearsTransparent = false
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: rootView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        configuratorWindow = window
    }

    func openIconCustomizer(itemKey: String, defaultName: String, accentColor: CodableColor) {
        let rootView = ItemIconCustomizerView(
            store: store,
            itemKey: itemKey,
            defaultName: defaultName,
            defaultColor: accentColor,
            onClose: { [weak self] in
                self?.iconCustomizerWindow?.close()
            }
        )

        if let existing = iconCustomizerWindow {
            existing.contentView = NSHostingView(rootView: rootView)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Customize Icon & Label"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: rootView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        iconCustomizerWindow = window
    }
}
