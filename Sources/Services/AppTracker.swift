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

    func icon(for bundleID: String, bundleURL: URL?) -> NSImage {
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

    func clear() {
        cache.removeAll()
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
