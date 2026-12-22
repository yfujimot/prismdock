import AppKit
import CoreGraphics
import CoreServices
import Foundation

struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let name: String
    let bundleURL: URL
    let category: String?
    let spotlightLastUsed: Date?
}

@MainActor
final class IconCache {
    static let shared = IconCache()
    private var cache: [String: NSImage] = [:]
    private var customCache: [String: NSImage] = [:]
    private var faviconCache: [String: NSImage] = [:]
    private var inFlightFavicons: Set<String> = []

    private let supportRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("PrismDock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    var customIconsDirectory: URL {
        let dir = supportRoot.appendingPathComponent("custom-icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var faviconsDirectory: URL {
        let dir = supportRoot.appendingPathComponent("favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func icon(for bundleID: String, bundleURL: URL?, customAppearance: CustomItemAppearance? = nil) -> NSImage {
        if let kind = customAppearance?.iconKind,
           let custom = renderedCustomIcon(key: bundleID, kind: kind) {
            return custom
        }

        if let cached = cache[bundleID] {
            return cached
        }

        let image: NSImage
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let appIcon = running.icon {
            image = appIcon
        } else if let url = bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSWorkspace.shared.icon(for: .applicationBundle)
        }

        image.size = NSSize(width: 128, height: 128)
        cache[bundleID] = image
        return image
    }

    func icon(for link: DockLinkItem, segmentColor: CodableColor, customAppearance: CustomItemAppearance?, onFaviconLoaded: @escaping @MainActor () -> Void) -> NSImage {
        if let kind = customAppearance?.iconKind,
           let custom = renderedCustomIcon(key: link.appearanceKey, kind: kind) {
            return custom
        }

        let host = link.hostDisplay.lowercased()
        if let cached = faviconCache[host] {
            return cached
        }

        // Check persisted favicon on disk
        let safeHost = host.replacingOccurrences(of: "[^a-z0-9.-]", with: "_", options: .regularExpression)
        let diskURL = faviconsDirectory.appendingPathComponent("\(safeHost).png")
        if let data = try? Data(contentsOf: diskURL), let rawImg = NSImage(data: data) {
            let framed = renderFaviconTile(favicon: rawImg, accentColor: segmentColor)
            faviconCache[host] = framed
            return framed
        }

        // Trigger background favicon fetch if valid web host
        if !host.isEmpty && !inFlightFavicons.contains(host),
           let encodedHost = host.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let favURL = URL(string: "https://www.google.com/s2/favicons?domain=\(encodedHost)&sz=128") {
            inFlightFavicons.insert(host)
            Task.detached(priority: .utility) {
                if let (data, resp) = try? await URLSession.shared.data(from: favURL),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   data.count > 100 {
                    try? data.write(to: diskURL, options: [.atomic])
                    await MainActor.run {
                        IconCache.shared.inFlightFavicons.remove(host)
                        IconCache.shared.faviconCache.removeValue(forKey: host)
                        onFaviconLoaded()
                    }
                } else {
                    await MainActor.run {
                        IconCache.shared.inFlightFavicons.remove(host)
                    }
                }
            }
        }

        return renderSymbolTile(symbolName: "globe", color: segmentColor)
    }

    func saveCustomImage(from sourceURL: URL, for key: String) -> String? {
        guard let image = NSImage(contentsOf: sourceURL) else { return nil }
        let safeKey = key.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        let filename = "\(safeKey)-\(Int(Date().timeIntervalSince1970)).png"
        let destURL = customIconsDirectory.appendingPathComponent(filename)

        let targetSize = NSSize(width: 256, height: 256)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }
        do {
            try pngData.write(to: destURL, options: [.atomic])
            invalidateCustom(for: key)
            return filename
        } catch {
            return nil
        }
    }

    func invalidateCustom(for key: String) {
        customCache = customCache.filter { !$0.key.hasPrefix(key + "::") }
    }

    func renderedCustomIcon(key: String, kind: CustomIconKind) -> NSImage? {
        let cacheKey: String
        switch kind {
        case .imageFile(let filename): cacheKey = "\(key)::file::\(filename)"
        case .symbol(let name, let color): cacheKey = "\(key)::sym::\(name)::\(color.red)-\(color.green)-\(color.blue)"
        case .emoji(let value, let color): cacheKey = "\(key)::emoji::\(value)::\(color.red)-\(color.green)-\(color.blue)"
        }

        if let existing = customCache[cacheKey] {
            return existing
        }

        let image: NSImage?
        switch kind {
        case .imageFile(let filename):
            let url = customIconsDirectory.appendingPathComponent(filename)
            if let loaded = NSImage(contentsOf: url) {
                image = renderRoundedImageTile(loaded)
            } else {
                image = nil
            }
        case .symbol(let name, let color):
            image = renderSymbolTile(symbolName: name, color: color)
        case .emoji(let value, let color):
            image = renderEmojiTile(emoji: value, color: color)
        }

        if let image {
            customCache[cacheKey] = image
        }
        return image
    }

    private func renderRoundedImageTile(_ source: NSImage) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        let img = NSImage(size: size)
        img.lockFocus()
        let rect = NSRect(x: 6, y: 6, width: 116, height: 116)
        let path = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
        path.addClip()
        source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        img.unlockFocus()
        return img
    }

    private func renderFaviconTile(favicon: NSImage, accentColor: CodableColor) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        let img = NSImage(size: size)
        img.lockFocus()

        let rect = NSRect(x: 8, y: 8, width: 112, height: 112)
        let path = NSBezierPath(roundedRect: rect, xRadius: 25, yRadius: 25)
        let bg = NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.96),
            accentColor.nsColor.blended(withFraction: 0.84, of: .white) ?? .white
        ])
        bg?.draw(in: path, angle: -45)

        NSColor.white.withAlphaComponent(0.75).setStroke()
        path.lineWidth = 2
        path.stroke()

        let iconRect = NSRect(x: 26, y: 26, width: 76, height: 76)
        favicon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)

        // Subtle link badge in bottom-right corner
        let badgeRect = NSRect(x: 84, y: 12, width: 32, height: 32)
        let badgePath = NSBezierPath(ovalIn: badgeRect)
        accentColor.nsColor.setFill()
        badgePath.fill()
        NSColor.white.setStroke()
        badgePath.lineWidth = 2
        badgePath.stroke()

        if let sym = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .bold)) {
            let tinted = sym.tinted(with: .white)
            tinted.draw(in: NSRect(x: 92, y: 20, width: 16, height: 16))
        }

        img.unlockFocus()
        return img
    }

    func renderSymbolTile(symbolName: String, color: CodableColor) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        let img = NSImage(size: size)
        img.lockFocus()

        let rect = NSRect(x: 8, y: 8, width: 112, height: 112)
        let path = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
        let lighter = color.nsColor.blended(withFraction: 0.25, of: .white) ?? color.nsColor
        let darker = color.nsColor.blended(withFraction: 0.32, of: .black) ?? color.nsColor
        NSGradient(colors: [lighter, color.nsColor, darker])?.draw(in: path, angle: -55)

        NSColor.white.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 2.0
        path.stroke()

        let config = NSImage.SymbolConfiguration(pointSize: 48, weight: .semibold)
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let tinted = sym.tinted(with: .white)
            let symSize = tinted.size
            let drawRect = NSRect(
                x: (size.width - symSize.width) / 2,
                y: (size.height - symSize.height) / 2,
                width: symSize.width,
                height: symSize.height
            )
            tinted.draw(in: drawRect)
        }

        img.unlockFocus()
        return img
    }

    func renderEmojiTile(emoji: String, color: CodableColor) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        let img = NSImage(size: size)
        img.lockFocus()

        let rect = NSRect(x: 8, y: 8, width: 112, height: 112)
        let path = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
        let lighter = color.nsColor.blended(withFraction: 0.25, of: .white) ?? color.nsColor
        let darker = color.nsColor.blended(withFraction: 0.30, of: .black) ?? color.nsColor
        NSGradient(colors: [lighter, color.nsColor, darker])?.draw(in: path, angle: -55)

        NSColor.white.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 2.0
        path.stroke()

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 56)]
        let str = NSAttributedString(string: String(emoji.prefix(2)), attributes: attrs)
        let strSize = str.size()
        str.draw(at: NSPoint(x: (size.width - strSize.width) / 2, y: (size.height - strSize.height) / 2))

        img.unlockFocus()
        return img
    }

    func clear() {
        cache.removeAll()
        customCache.removeAll()
        faviconCache.removeAll()
    }
}

private extension NSImage {
    func tinted(with color: NSColor) -> NSImage {
        let result = NSImage(size: size)
        result.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        color.set()
        rect.fill(using: .sourceAtop)
        result.unlockFocus()
        return result
    }
}

enum AppScanner {
    static func scanInstalledApps() -> [InstalledAppInfo] {
        let fileManager = FileManager.default
        let searchRoots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]

        var byBundleID: [String: InstalledAppInfo] = [:]

        for root in searchRoots where fileManager.fileExists(atPath: root.path) {
            guard let contents = try? fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in contents {
                if url.pathExtension.lowercased() == "app" {
                    if let info = inspectAppBundle(at: url) {
                        byBundleID[info.bundleIdentifier] = info
                    }
                } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let subContents = try? fileManager.contentsOfDirectory(
                              at: url,
                              includingPropertiesForKeys: nil,
                              options: [.skipsHiddenFiles]
                          ) {
                    for subURL in subContents where subURL.pathExtension.lowercased() == "app" {
                        if let info = inspectAppBundle(at: subURL) {
                            byBundleID[info.bundleIdentifier] = info
                        }
                    }
                }
            }
        }

        return byBundleID.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func inspectAppBundle(at url: URL) -> InstalledAppInfo? {
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier,
              !bundleID.isEmpty else {
            return nil
        }

        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let category = bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        let spotlightDate = readSpotlightLastUsedDate(for: url)

        return InstalledAppInfo(
            bundleIdentifier: bundleID,
            name: displayName,
            bundleURL: url,
            category: category,
            spotlightLastUsed: spotlightDate
        )
    }

    static func extractURLFromWebloc(at fileURL: URL) -> URL? {
        guard fileURL.pathExtension.lowercased() == "webloc",
              let data = try? Data(contentsOf: fileURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let urlStr = plist["URL"] as? String else {
            return nil
        }
        return URL(string: urlStr)
    }

    static func readSpotlightLastUsedDate(for url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else {
            return nil
        }
        guard let rawValue = MDItemCopyAttribute(item, kMDItemLastUsedDate) else {
            return nil
        }
        return rawValue as? Date
    }

    /// Strictly read-only inspection of the user's native macOS Dock plist.
    /// PrismDock NEVER writes to com.apple.dock.plist or restarts the native Dock.
    static func readNativeDockPinnedAppsReadOnly() -> [String] {
        let plistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.dock.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let persistentApps = plist["persistent-apps"] as? [[String: Any]] else {
            return []
        }

        var bundleIDs: [String] = []
        for entry in persistentApps {
            guard let tileData = entry["tile-data"] as? [String: Any] else { continue }
            if let bundleID = tileData["bundle-identifier"] as? String, !bundleID.isEmpty {
                bundleIDs.append(bundleID)
            } else if let fileData = tileData["file-data"] as? [String: Any],
                      let urlString = fileData["_CFURLString"] as? String,
                      let url = URL(string: urlString),
                      let info = inspectAppBundle(at: url) {
                bundleIDs.append(info.bundleIdentifier)
            }
        }
        return bundleIDs
    }

    /// Counts visible layer-0 on-screen windows per process ID without requiring special permissions.
    static func activeOnScreenWindowCountsByPID() -> [pid_t: Int] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }

        var counts: [pid_t: Int] = [:]
        for info in windowInfoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t else {
                continue
            }

            if let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
               let width = boundsDict["Width"] as? Double,
               let height = boundsDict["Height"] as? Double {
                if width < 100 || height < 60 {
                    continue
                }
            }

            counts[ownerPID, default: 0] += 1
        }
        return counts
    }
}
