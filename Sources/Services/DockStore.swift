import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class DockStore {
    var segments: [DockSegment] = []
    var settings: DockSettings = DockSettings()
    var installedApps: [InstalledAppInfo] = []
    var bucketedSegments: [BucketedSegment] = []
    var isDockVisible: Bool = true
    var isScanningApps: Bool = false
    var isUserMinimized: Bool = false
    var isAutoDodging: Bool = false
    var isPeekingOverlappingWindow: Bool = false
    var isDraggingExternalItem: Bool = false
    var dragHoveredBundleID: String? = nil
    var springLoadedBundleID: String? = nil
    var appIconFrames: [String: CGRect] = [:]
    var linkIconFrames: [UUID: CGRect] = [:]
    var customAppearances: [String: CustomItemAppearance] = [:]
    var iconRevision: Int = 0

    var isEffectivelyMinimized: Bool {
        if isDraggingExternalItem { return false }
        if isUserMinimized { return true }
        if isAutoDodging && !isPeekingOverlappingWindow { return true }
        return false
    }

    private var lastUsedTimestamps: [String: Date] = [:]
    private var installedAppsByBundleID: [String: InstalledAppInfo] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var sessionPollTimer: Timer?
    private var saveWorkItem: DispatchWorkItem?
    private let selfBundleID: String = Bundle.main.bundleIdentifier ?? "com.prismdock.app"

    private let configURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("PrismDock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }()

    init() {
        loadConfiguration()
        registerWorkspaceObservers()
        startSessionPolling()
        refreshInstalledApps()
        refreshLiveState()
    }

    func cleanup() {
        sessionPollTimer?.invalidate()
        sessionPollTimer = nil
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        persistNow()
    }

    // MARK: - Persistence

    private func loadConfiguration() {
        if let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(DockConfiguration.self, from: data) {
            self.segments = decoded.segments
            self.settings = decoded.settings
            self.lastUsedTimestamps = decoded.lastUsedTimestamps
            self.customAppearances = decoded.customAppearances
        } else {
            self.segments = SegmentSuggestions.starterSegments()
            self.settings = DockSettings()
            self.lastUsedTimestamps = [:]
            self.customAppearances = [:]
            scheduleSave()
        }
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.persistNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func persistNow() {
        let config = DockConfiguration(
            segments: segments,
            settings: settings,
            lastUsedTimestamps: lastUsedTimestamps,
            customAppearances: customAppearances
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: [.atomic])
        }
    }

    // MARK: - Workspace & Active Session Tracking

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]

        for name in notifications {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let activatedBundleID: String? = (name == NSWorkspace.didActivateApplicationNotification)
                    ? (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                    : nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let bundleID = activatedBundleID, bundleID != self.selfBundleID {
                        self.lastUsedTimestamps[bundleID] = Date()
                        self.scheduleSave()
                    }
                    self.refreshLiveState()
                }
            }
            workspaceObservers.append(token)
        }
    }

    private func startSessionPolling() {
        sessionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshLiveState()
            }
        }
    }

    func refreshInstalledApps() {
        guard !isScanningApps else { return }
        isScanningApps = true
        Task.detached(priority: .utility) {
            let scanned = AppScanner.scanInstalledApps()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.installedApps = scanned
                var map: [String: InstalledAppInfo] = [:]
                for app in scanned {
                    map[app.bundleIdentifier] = app
                    if self.lastUsedTimestamps[app.bundleIdentifier] == nil,
                       let spotlightDate = app.spotlightLastUsed {
                        self.lastUsedTimestamps[app.bundleIdentifier] = spotlightDate
                    }
                }
                self.installedAppsByBundleID = map
                self.isScanningApps = false
                self.refreshLiveState()
            }
        }
    }

    func refreshLiveState() {
        let runningApps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && app.bundleIdentifier != selfBundleID
        }
        let windowCountsByPID = AppScanner.activeOnScreenWindowCountsByPID()
        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        var appsByBundleID: [String: DockAppItem] = [:]

        // 1. Add all live running GUI apps
        for running in runningApps {
            guard let bundleID = running.bundleIdentifier, !bundleID.isEmpty else { continue }
            let installed = installedAppsByBundleID[bundleID]
            let name = running.localizedName ?? installed?.name ?? bundleID
            let bundleURL = running.bundleURL ?? installed?.bundleURL
            let category = installed?.category ?? readCategoryIfNeeded(url: bundleURL)
            let isFrontmost = (bundleID == frontmostBundleID) || running.isActive
            let winCount = windowCountsByPID[running.processIdentifier] ?? 0

            if isFrontmost {
                if lastUsedTimestamps[bundleID] == nil {
                    lastUsedTimestamps[bundleID] = Date()
                }
            } else if lastUsedTimestamps[bundleID] == nil {
                lastUsedTimestamps[bundleID] = installed?.spotlightLastUsed ?? running.launchDate ?? Date.distantPast
            }

            let lastUsed = lastUsedTimestamps[bundleID] ?? running.launchDate ?? .distantPast

            appsByBundleID[bundleID] = DockAppItem(
                bundleIdentifier: bundleID,
                name: name,
                bundleURL: bundleURL,
                category: category,
                isRunning: true,
                isFrontmost: isFrontmost,
                isHidden: running.isHidden,
                activeWindowCount: winCount,
                lastUsedDate: lastUsed,
                isPinned: false,
                processIdentifier: running.processIdentifier
            )
        }

        // 2. Include explicitly pinned apps from enabled segments (even if not currently running)
        let enabledSegments = segments.filter(\.isEnabled)
        for segment in enabledSegments {
            for pinnedID in segment.pinnedBundleIDs {
                if var existing = appsByBundleID[pinnedID] {
                    existing.isPinned = true
                    appsByBundleID[pinnedID] = existing
                } else if let info = resolveAppInfo(for: pinnedID) {
                    let lastUsed = lastUsedTimestamps[pinnedID] ?? info.spotlightLastUsed ?? .distantPast
                    appsByBundleID[pinnedID] = DockAppItem(
                        bundleIdentifier: pinnedID,
                        name: info.name,
                        bundleURL: info.bundleURL,
                        category: info.category,
                        isRunning: false,
                        isFrontmost: false,
                        isHidden: false,
                        activeWindowCount: 0,
                        lastUsedDate: lastUsed,
                        isPinned: true,
                        processIdentifier: nil
                    )
                }
            }
        }

        // 3. Bucket candidate apps into configured segments in priority order
        var buckets: [UUID: [DockAppItem]] = [:]
        for segment in enabledSegments {
            buckets[segment.id] = []
        }

        let nonCatchAllSegments = enabledSegments.filter { !$0.isCatchAll }
        let catchAllSegment = enabledSegments.first { $0.isCatchAll }

        for app in appsByBundleID.values {
            var matchedSegmentID: UUID?

            // Priority A: Explicit pin / manual assignment
            if let pinnedSegment = enabledSegments.first(where: { $0.pinnedBundleIDs.contains(app.bundleIdentifier) }) {
                matchedSegmentID = pinnedSegment.id
            }

            // Priority B: Configured non-catch-all rules in segment priority order
            if matchedSegmentID == nil {
                for segment in nonCatchAllSegments {
                    if segment.excludedBundleIDs.contains(app.bundleIdentifier) {
                        continue
                    }
                    if segment.rules.matches(app: app) {
                        matchedSegmentID = segment.id
                        break
                    }
                }
            }

            // Priority C: Catch-all segment
            if matchedSegmentID == nil, let fallback = catchAllSegment {
                if !fallback.excludedBundleIDs.contains(app.bundleIdentifier) {
                    matchedSegmentID = fallback.id
                }
            }

            if let targetID = matchedSegmentID {
                buckets[targetID, default: []].append(app)
            }
        }

        // Trash is a Finder destination rather than a normal NSRunningApplication.
        // Keep a first-class item in the catch-all, or first enabled segment.
        let trashID = "com.apple.finder.trash"
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
        let trashSegment = enabledSegments.first(where: { $0.pinnedBundleIDs.contains(trashID) })
            ?? catchAllSegment
            ?? enabledSegments.first
        if let trashSegment {
            buckets[trashSegment.id, default: []].append(DockAppItem(
                bundleIdentifier: trashID,
                name: "Trash",
                bundleURL: trashURL,
                category: "system-utility",
                isRunning: false,
                isFrontmost: false,
                isHidden: false,
                activeWindowCount: 0,
                lastUsedDate: .distantPast,
                isPinned: trashSegment.pinnedBundleIDs.contains(trashID),
                processIdentifier: nil,
                isTrash: true
            ))
        }

        // 4. Sort items inside each segment according to active sessions & last-used mode
        var result: [BucketedSegment] = []
        for segment in enabledSegments {
            let rawApps = buckets[segment.id] ?? []
            let sortedLinks = segment.pinnedLinks.sorted { lhs, rhs in
                if settings.sortMode == .alphabetical {
                    return displayName(for: lhs).localizedCaseInsensitiveCompare(displayName(for: rhs)) == .orderedAscending
                }
                return lhs.lastUsedDate > rhs.lastUsedDate
            }
            if rawApps.isEmpty && sortedLinks.isEmpty && !settings.showEmptySegments {
                continue
            }
            let sortedApps = sortApps(rawApps, mode: settings.sortMode)
            result.append(BucketedSegment(segment: segment, apps: sortedApps, links: sortedLinks))
        }

        // 5. Optional dynamic segment prioritization by active session & recency
        if settings.prioritizeActiveSegments {
            result.sort { lhs, rhs in
                if lhs.segment.isCatchAll != rhs.segment.isCatchAll {
                    return !lhs.segment.isCatchAll
                }
                if lhs.hasFrontmostApp != rhs.hasFrontmostApp {
                    return lhs.hasFrontmostApp
                }
                if (lhs.activeSessionCount > 0) != (rhs.activeSessionCount > 0) {
                    return lhs.activeSessionCount > 0
                }
                if lhs.latestUsedDate != rhs.latestUsedDate {
                    return lhs.latestUsedDate > rhs.latestUsedDate
                }
                return false
            }
        }

        self.bucketedSegments = result
    }

    private func sortApps(_ apps: [DockAppItem], mode: DockSortMode) -> [DockAppItem] {
        switch mode {
        case .activeAndLastUsed:
            return apps.sorted { lhs, rhs in
                if lhs.activityTier != rhs.activityTier {
                    return lhs.activityTier > rhs.activityTier
                }
                if lhs.lastUsedDate != rhs.lastUsedDate {
                    return lhs.lastUsedDate > rhs.lastUsedDate
                }
                if lhs.activeWindowCount != rhs.activeWindowCount {
                    return lhs.activeWindowCount > rhs.activeWindowCount
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .lastUsedOnly:
            return apps.sorted { lhs, rhs in
                if lhs.lastUsedDate != rhs.lastUsedDate {
                    return lhs.lastUsedDate > rhs.lastUsedDate
                }
                if lhs.isRunning != rhs.isRunning {
                    return lhs.isRunning
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .alphabetical:
            return apps.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    private func resolveAppInfo(for bundleID: String) -> InstalledAppInfo? {
        if let cached = installedAppsByBundleID[bundleID] {
            return cached
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let inspected = AppScanner.inspectAppBundle(at: url) else {
            return nil
        }
        installedAppsByBundleID[bundleID] = inspected
        return inspected
    }

    private func readCategoryIfNeeded(url: URL?) -> String? {
        guard let url, let bundle = Bundle(url: url) else { return nil }
        return bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
    }

    // MARK: - App Interactions

    func activateOrLaunch(app: DockAppItem) {
        if app.isTrash {
            openTrash()
            return
        }
        lastUsedTimestamps[app.bundleIdentifier] = Date()
        scheduleSave()

        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier).first {
            if running.isHidden {
                running.unhide()
            }
            running.activate(options: [.activateAllWindows])
            if let url = app.bundleURL, app.activeWindowCount == 0 {
                // Reopen app to surface a window (just like clicking a dock icon with no open windows)
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
        } else if let url = app.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
        refreshLiveState()
    }

    func openTrash() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
        NSWorkspace.shared.open(trashURL)
    }

    func moveItemsToTrash(_ urls: [URL]) -> Bool {
        var movedAny = false
        for url in urls {
            do {
                _ = try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                movedAny = true
            } catch {
                NSLog("PrismDock could not move item to Trash: %@", error.localizedDescription)
            }
        }
        return movedAny
    }

    /// Spring-loaded activation while dragging any item over an app icon (matches native macOS Dock).
    /// Brings the target app (and all its windows) to front without interrupting the active drag session.
    func springLoadActivateApp(bundleID: String) {
        if bundleID == "com.apple.finder.trash" {
            springLoadedBundleID = bundleID
            openTrash()
            return
        }
        lastUsedTimestamps[bundleID] = Date()
        scheduleSave()
        springLoadedBundleID = bundleID
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            if running.isHidden {
                running.unhide()
            }
            running.activate(options: [.activateAllWindows])
            let winCounts = AppScanner.activeOnScreenWindowCountsByPID()
            if (winCounts[running.processIdentifier] ?? 0) == 0,
               let url = running.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
        } else if let url = installedAppsByBundleID[bundleID]?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
        refreshLiveState()
    }

    func springLoadOpenLink(linkID: UUID) {
        for sIdx in segments.indices {
            if let link = segments[sIdx].pinnedLinks.first(where: { $0.id == linkID }) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                openLink(link, inSegment: segments[sIdx].id)
                return
            }
        }
    }

    func openFiles(_ urls: [URL], with app: DockAppItem) {
        guard let appURL = app.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) else {
            return
        }
        lastUsedTimestamps[app.bundleIdentifier] = Date()
        scheduleSave()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config)
    }

    func hideApp(_ app: DockAppItem) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier).first?.hide()
        refreshLiveState()
    }

    func quitApp(_ app: DockAppItem) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier).first?.terminate()
    }

    func revealInFinder(_ app: DockAppItem) {
        if let url = app.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - Segment Management

    @discardableResult
    func addBlankSegment(name: String = "New Segment") -> DockSegment {
        let usedColors = Set(segments.map(\.color))
        let nextColor = CodableColor.palette.first(where: { !usedColors.contains($0.color) })?.color
            ?? CodableColor.palette[segments.count % CodableColor.palette.count].color
        let newSeg = DockSegment(
            name: name,
            symbolName: "star.fill",
            color: nextColor,
            tintOpacity: 0.35
        )
        // Insert before any catch-all segment so new segments get priority
        if let catchAllIndex = segments.firstIndex(where: \.isCatchAll) {
            segments.insert(newSeg, at: catchAllIndex)
        } else {
            segments.append(newSeg)
        }
        commitMutation()
        return newSeg
    }

    @discardableResult
    func addSuggestion(_ suggestion: SegmentSuggestion) -> DockSegment {
        let newSeg = suggestion.makeSegment()
        if newSeg.isCatchAll {
            segments.append(newSeg)
        } else if let catchAllIndex = segments.firstIndex(where: \.isCatchAll) {
            segments.insert(newSeg, at: catchAllIndex)
        } else {
            segments.append(newSeg)
        }
        commitMutation()
        return newSeg
    }

    func hasSuggestion(_ suggestion: SegmentSuggestion) -> Bool {
        segments.contains {
            $0.templateID == suggestion.id ||
            $0.name.localizedCaseInsensitiveCompare(suggestion.name) == .orderedSame
        }
    }

    func deleteSegment(id: UUID) {
        segments.removeAll { $0.id == id }
        commitMutation()
    }

    func clearAllSegments() {
        segments.removeAll()
        commitMutation()
    }

    func resetToStarterSegments() {
        segments = SegmentSuggestions.starterSegments()
        commitMutation()
    }

    func moveSegment(from source: IndexSet, to destination: Int) {
        segments.move(fromOffsets: source, toOffset: destination)
        commitMutation()
    }

    func moveSegmentPriority(id: UUID, direction: Int) {
        guard let index = segments.firstIndex(where: { $0.id == id }) else { return }
        let target = index + direction
        guard target >= 0 && target < segments.count else { return }
        let item = segments.remove(at: index)
        segments.insert(item, at: target)
        commitMutation()
    }

    func toggleCollapse(segmentID: UUID) {
        guard let idx = segments.firstIndex(where: { $0.id == segmentID }) else { return }
        segments[idx].isCollapsed.toggle()
        commitMutation()
    }

    func assignApp(bundleID: String, toSegment targetID: UUID) {
        for idx in segments.indices {
            segments[idx].pinnedBundleIDs.removeAll { $0 == bundleID }
            if segments[idx].id == targetID {
                segments[idx].excludedBundleIDs.removeAll { $0 == bundleID }
                if !segments[idx].pinnedBundleIDs.contains(bundleID) {
                    segments[idx].pinnedBundleIDs.append(bundleID)
                }
            }
        }
        commitMutation()
    }

    // MARK: - On-the-Fly Drag & Drop Apps, Web Links & Custom Icons

    func displayName(for app: DockAppItem) -> String {
        if let custom = customAppearances[app.bundleIdentifier]?.customName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return app.name
    }

    func displayName(for link: DockLinkItem) -> String {
        if let custom = customAppearances[link.appearanceKey]?.customName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return link.title
    }

    func updateCustomAppearance(for key: String, appearance: CustomItemAppearance?) {
        if let appearance, !appearance.isEmpty {
            customAppearances[key] = appearance
        } else {
            customAppearances.removeValue(forKey: key)
        }
        IconCache.shared.invalidateCustom(for: key)
        iconRevision += 1
        commitMutation()
    }

    func bumpIconRevision() {
        iconRevision += 1
    }

    @discardableResult
    func handleDroppedURLs(_ urls: [URL], intoSegment targetID: UUID) -> Bool {
        var handled = false
        for url in urls {
            if url.isFileURL {
                let ext = url.pathExtension.lowercased()
                if ext == "app", let info = AppScanner.inspectAppBundle(at: url) {
                    installedAppsByBundleID[info.bundleIdentifier] = info
                    if !installedApps.contains(where: { $0.bundleIdentifier == info.bundleIdentifier }) {
                        installedApps.append(info)
                    }
                    assignApp(bundleID: info.bundleIdentifier, toSegment: targetID)
                    handled = true
                } else if ext == "webloc", let webURL = AppScanner.extractURLFromWebloc(at: url) {
                    let title = url.deletingPathExtension().lastPathComponent
                    addLink(urlString: webURL.absoluteString, title: title, toSegment: targetID)
                    handled = true
                }
            } else if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                addLink(urlString: url.absoluteString, title: nil, toSegment: targetID)
                handled = true
            }
        }
        return handled
    }

    @discardableResult
    func handleDroppedString(_ raw: String, intoSegment targetID: UUID) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Check if dragging an existing pinned link between segments ("link:<uuid>")
        if trimmed.hasPrefix("link:"),
           let linkID = UUID(uuidString: String(trimmed.dropFirst(5))) {
            moveLink(id: linkID, toSegment: targetID)
            return true
        }

        // Check if dragging a web URL string (e.g. from browser address bar or text selection)
        if let url = normalizedWebURL(from: trimmed) {
            addLink(urlString: url.absoluteString, title: nil, toSegment: targetID)
            return true
        }

        // Otherwise treat as an app bundle identifier dragged from another segment
        assignApp(bundleID: trimmed, toSegment: targetID)
        return true
    }

    func normalizedWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed)
        }
        // Handle bare domains like "github.com/org" when explicitly entered in Add Link UI
        if !trimmed.contains(" "), trimmed.contains("."), !trimmed.hasPrefix("com."), !trimmed.hasPrefix("org."), !trimmed.hasPrefix("io.") {
            return URL(string: "https://\(trimmed)")
        }
        return nil
    }

    @discardableResult
    func addLink(urlString: String, title: String?, toSegment segmentID: UUID) -> DockLinkItem? {
        let normalizedStr: String
        if urlString.lowercased().hasPrefix("http://") || urlString.lowercased().hasPrefix("https://") {
            normalizedStr = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            normalizedStr = "https://" + urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let url = URL(string: normalizedStr),
              let idx = segments.firstIndex(where: { $0.id == segmentID }) else {
            return nil
        }

        // Avoid exact duplicate URL in same segment
        if let existing = segments[idx].pinnedLinks.first(where: { $0.urlString.caseInsensitiveCompare(normalizedStr) == .orderedSame }) {
            return existing
        }

        let cleanTitle: String = {
            if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                return t
            }
            let host = (url.host ?? normalizedStr).replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
            let base = host.split(separator: ".").first.map(String.init) ?? host
            return base.prefix(1).uppercased() + base.dropFirst()
        }()

        let item = DockLinkItem(title: cleanTitle, urlString: normalizedStr, lastUsedDate: Date())
        segments[idx].pinnedLinks.insert(item, at: 0)
        commitMutation()
        return item
    }

    func openLink(_ link: DockLinkItem, inSegment segmentID: UUID) {
        guard let url = link.url else { return }
        if let sIdx = segments.firstIndex(where: { $0.id == segmentID }),
           let lIdx = segments[sIdx].pinnedLinks.firstIndex(where: { $0.id == link.id }) {
            segments[sIdx].pinnedLinks[lIdx].lastUsedDate = Date()
            commitMutation()
        }
        NSWorkspace.shared.open(url)
    }

    func removeLink(id: UUID, fromSegment segmentID: UUID) {
        guard let idx = segments.firstIndex(where: { $0.id == segmentID }) else { return }
        segments[idx].pinnedLinks.removeAll { $0.id == id }
        customAppearances.removeValue(forKey: "link:\(id.uuidString)")
        commitMutation()
    }

    func moveLink(id: UUID, toSegment targetID: UUID) {
        var found: DockLinkItem?
        for idx in segments.indices {
            if let lIdx = segments[idx].pinnedLinks.firstIndex(where: { $0.id == id }) {
                found = segments[idx].pinnedLinks.remove(at: lIdx)
                break
            }
        }
        if let found, let tIdx = segments.firstIndex(where: { $0.id == targetID }) {
            segments[tIdx].pinnedLinks.insert(found, at: 0)
            commitMutation()
        }
    }

    func togglePin(bundleID: String, inSegment segmentID: UUID) {
        guard let idx = segments.firstIndex(where: { $0.id == segmentID }) else { return }
        if segments[idx].pinnedBundleIDs.contains(bundleID) {
            segments[idx].pinnedBundleIDs.removeAll { $0 == bundleID }
        } else {
            // Remove from other segments' pins first
            for i in segments.indices {
                segments[i].pinnedBundleIDs.removeAll { $0 == bundleID }
            }
            segments[idx].pinnedBundleIDs.append(bundleID)
        }
        commitMutation()
    }

    /// Reads the user's native Dock plist strictly read-only and pins matching apps into their corresponding segments.
    @discardableResult
    func importPinnedAppsFromNativeDockReadOnly() -> Int {
        let nativePinned = AppScanner.readNativeDockPinnedAppsReadOnly()
        var importedCount = 0

        for bundleID in nativePinned {
            guard bundleID != selfBundleID,
                  let info = resolveAppInfo(for: bundleID) else { continue }
            let tempApp = DockAppItem(
                bundleIdentifier: bundleID,
                name: info.name,
                bundleURL: info.bundleURL,
                category: info.category,
                isRunning: false,
                isFrontmost: false,
                isHidden: false,
                activeWindowCount: 0,
                lastUsedDate: info.spotlightLastUsed ?? .distantPast,
                isPinned: true,
                processIdentifier: nil
            )

            // Skip if already pinned somewhere
            if segments.contains(where: { $0.pinnedBundleIDs.contains(bundleID) }) {
                continue
            }

            if let matchingIdx = segments.firstIndex(where: { !$0.isCatchAll && $0.rules.matches(app: tempApp) }) {
                segments[matchingIdx].pinnedBundleIDs.append(bundleID)
                importedCount += 1
            } else if let catchAllIdx = segments.firstIndex(where: \.isCatchAll) {
                segments[catchAllIdx].pinnedBundleIDs.append(bundleID)
                importedCount += 1
            }
        }

        if importedCount > 0 {
            commitMutation()
        }
        return importedCount
    }

    func toggleMinimized() {
        if isEffectivelyMinimized {
            isUserMinimized = false
            if isAutoDodging {
                isPeekingOverlappingWindow = true
            }
        } else {
            isUserMinimized = true
            isPeekingOverlappingWindow = false
        }
    }

    func restoreFromMinimized() {
        isUserMinimized = false
        if isAutoDodging {
            isPeekingOverlappingWindow = true
        }
    }

    func commitMutation() {
        scheduleSave()
        refreshLiveState()
    }

    func relativeTimeString(for date: Date) -> String {
        guard date > Date.distantPast.addingTimeInterval(60) else { return "Pinned" }
        let seconds = Date().timeIntervalSince(date)
        if seconds < 15 { return "Just now" }
        if seconds < 60 { return "\(Int(seconds))s ago" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = Int(minutes / 60)
        if hours < 24 { return "\(hours)h ago" }
        let days = Int(hours / 24)
        return "\(days)d ago"
    }
}
