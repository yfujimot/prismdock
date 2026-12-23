import SwiftUI
import AppKit

struct CodableColor: Codable, Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: UInt32, alpha: Double = 1.0) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
        self.alpha = alpha
    }

    init(nsColor: NSColor) {
        let rgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.red = Double(rgb.redComponent)
        self.green = Double(rgb.greenComponent)
        self.blue = Double(rgb.blueComponent)
        self.alpha = Double(rgb.alphaComponent)
    }

    init(color: Color) {
        self.init(nsColor: NSColor(color))
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// Generates a rich harmonious set of analogous colors for solid animated MeshGradients.
    func harmoniousPalette() -> (core: Color, warm: Color, cool: Color, deep: Color, highlight: Color) {
        let rgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        func makeColor(dh: CGFloat, sat: CGFloat, bri: CGFloat) -> Color {
            let wrappedH = (h + dh).truncatingRemainder(dividingBy: 1.0)
            let finalH = wrappedH < 0 ? wrappedH + 1.0 : wrappedH
            let finalS = min(1.0, max(0.08, sat))
            let finalB = min(1.0, max(0.14, bri))
            return Color(hue: Double(finalH), saturation: Double(finalS), brightness: Double(finalB))
        }

        // Preserve neutral elegance for very low-saturation slate/gray picks
        let isNeutral = s < 0.14
        let baseSat = isNeutral ? max(0.10, s) : max(0.66, min(0.95, s))
        let baseBri = max(0.46, min(0.86, b))

        let core = makeColor(dh: 0.0, sat: baseSat, bri: baseBri)
        let warm = makeColor(dh: isNeutral ? 0.02 : 0.085, sat: baseSat * 0.96, bri: min(0.94, baseBri * 1.14))
        let cool = makeColor(dh: isNeutral ? -0.02 : -0.075, sat: min(1.0, baseSat * 1.05), bri: baseBri * 0.84)
        let deep = makeColor(dh: isNeutral ? -0.01 : -0.035, sat: min(1.0, baseSat * 1.08), bri: max(0.20, baseBri * 0.46))
        let highlight = makeColor(dh: isNeutral ? 0.01 : 0.045, sat: baseSat * 0.78, bri: min(0.98, baseBri * 1.24))

        return (core, warm, cool, deep, highlight)
    }

    static let palette: [(name: String, color: CodableColor)] = [
        ("Electric Violet", CodableColor(hex: 0x7C5CFF)),
        ("Ocean Cyan", CodableColor(hex: 0x0EA5E9)),
        ("Emerald", CodableColor(hex: 0x10B981)),
        ("Solar Amber", CodableColor(hex: 0xF59E0B)),
        ("Coral Rose", CodableColor(hex: 0xF43F5E)),
        ("Orchid Pink", CodableColor(hex: 0xEC4899)),
        ("Lagoon Teal", CodableColor(hex: 0x14B8A6)),
        ("Cobalt Blue", CodableColor(hex: 0x3B82F6)),
        ("Tangerine", CodableColor(hex: 0xF97316)),
        ("Mist Slate", CodableColor(hex: 0x64748B))
    ]
}

struct SegmentRule: Codable, Equatable, Hashable, Sendable {
    var keywords: [String]
    var bundleIdentifiers: [String]
    var appCategories: [String]

    init(
        keywords: [String] = [],
        bundleIdentifiers: [String] = [],
        appCategories: [String] = []
    ) {
        self.keywords = keywords
        self.bundleIdentifiers = bundleIdentifiers
        self.appCategories = appCategories
    }

    var isEmpty: Bool {
        keywords.isEmpty && bundleIdentifiers.isEmpty && appCategories.isEmpty
    }

    func matches(app: DockAppItem) -> Bool {
        let lowerBundle = app.bundleIdentifier.lowercased()
        let lowerName = app.name.lowercased()

        if bundleIdentifiers.contains(where: { $0.lowercased() == lowerBundle }) {
            return true
        }

        for rawKeyword in keywords {
            let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !keyword.isEmpty else { continue }
            if lowerName.contains(keyword) || lowerBundle.contains(keyword) {
                return true
            }
        }

        if let category = app.category?.lowercased(), !category.isEmpty {
            if appCategories.contains(where: { $0.lowercased() == category }) {
                return true
            }
        }

        return false
    }
}

enum SegmentLabelAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading
    case center
    case trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

enum SegmentLabelAlignmentOverride: String, Codable, CaseIterable, Identifiable, Sendable {
    case inherit
    case leading
    case center
    case trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inherit: return "Default"
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }

    func resolved(fallback: SegmentLabelAlignment) -> SegmentLabelAlignment {
        switch self {
        case .inherit: return fallback
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

enum SegmentLabelPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case top
    case bottom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: return "Above Icons"
        case .bottom: return "Below Icons"
        }
    }
}

enum SegmentLabelStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case tintedCapsule
    case frostedGlass
    case minimalText
    case outlinedPill
    case solidAccent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tintedCapsule: return "Tinted Capsule"
        case .frostedGlass: return "Frosted Glass"
        case .minimalText: return "Minimal Text"
        case .outlinedPill: return "Outlined Pill"
        case .solidAccent: return "Solid Accent"
        }
    }
}

enum LabelFontDesign: String, Codable, CaseIterable, Identifiable, Sendable {
    case rounded
    case sans
    case monospaced
    case serif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: return "SF Rounded"
        case .sans: return "SF Pro Sans"
        case .monospaced: return "Monospace"
        case .serif: return "Editorial Serif"
        }
    }

    var swiftUIDesign: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .sans: return .default
        case .monospaced: return .monospaced
        case .serif: return .serif
        }
    }
}

enum LabelFontWeight: String, Codable, CaseIterable, Identifiable, Sendable {
    case regular
    case medium
    case semibold
    case bold
    case heavy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regular: return "Regular"
        case .medium: return "Medium"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        case .heavy: return "Heavy"
        }
    }

    var swiftUIWeight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }
}

enum LabelTextCase: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case uppercase
    case lowercase

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .uppercase: return "UPPERCASE"
        case .lowercase: return "lowercase"
        }
    }

    func format(_ text: String) -> String {
        switch self {
        case .normal: return text
        case .uppercase: return text.uppercased()
        case .lowercase: return text.lowercased()
        }
    }
}

struct SegmentTagAppearance: Codable, Equatable, Hashable, Sendable {
    var alignment: SegmentLabelAlignment = .leading
    var placement: SegmentLabelPlacement = .top
    var style: SegmentLabelStyle = .tintedCapsule
    var fontDesign: LabelFontDesign = .rounded
    var fontWeight: LabelFontWeight = .semibold
    var fontSize: Double = 10.5
    var letterSpacing: Double = 0.0
    var textCase: LabelTextCase = .normal
    var showSessionCount: Bool = true
}

enum WindowSpaceBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case smartDodge
    case reserveSpace
    case behindWindows
    case alwaysFloating

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartDodge: return "Smart Dodge (Auto-Tuck on Overlap)"
        case .reserveSpace: return "Reserve Space (Push App Windows Clear)"
        case .behindWindows: return "Behind Active Windows (Raise on Hover)"
        case .alwaysFloating: return "Always Floating Above Windows"
        }
    }

    var subtitle: String {
        switch self {
        case .smartDodge:
            return "Detects when any app window enters the dock area and tucks PrismDock into a compact restore button until the space is clear or you hover."
        case .reserveSpace:
            return "Actively keeps regular app windows from overlapping PrismDock's screen strip (requires macOS Accessibility permission; falls back to Smart Dodge if not granted)."
        case .behindWindows:
            return "Stays politely behind active app windows and surfaces smoothly when your cursor approaches the edge."
        case .alwaysFloating:
            return "Always remains visible on top of other windows."
        }
    }
}

struct DockLinkItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var title: String
    var urlString: String
    var lastUsedDate: Date

    init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        lastUsedDate: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.lastUsedDate = lastUsedDate
    }

    var url: URL? {
        URL(string: urlString)
    }

    var appearanceKey: String {
        "link:\(id.uuidString)"
    }

    var hostDisplay: String {
        guard let host = url?.host else { return urlString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

enum CustomIconKind: Codable, Equatable, Hashable, Sendable {
    case imageFile(filename: String)
    case symbol(name: String, color: CodableColor)
    case emoji(value: String, color: CodableColor)
}

struct CustomItemAppearance: Codable, Equatable, Hashable, Sendable {
    var customName: String?
    var iconKind: CustomIconKind?

    var isEmpty: Bool {
        (customName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) && iconKind == nil
    }
}

struct DockSegment: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var name: String
    var symbolName: String
    var color: CodableColor
    var tintOpacity: Double
    var rules: SegmentRule
    var pinnedBundleIDs: [String]
    var pinnedLinks: [DockLinkItem]
    var excludedBundleIDs: [String]
    var isCatchAll: Bool
    var isCollapsed: Bool
    var isEnabled: Bool
    var templateID: String?
    var showLabel: Bool
    var showSymbolInLabel: Bool
    var labelAlignmentOverride: SegmentLabelAlignmentOverride

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "square.stack.3d.up.fill",
        color: CodableColor = CodableColor(hex: 0x7C5CFF),
        tintOpacity: Double = 0.34,
        rules: SegmentRule = SegmentRule(),
        pinnedBundleIDs: [String] = [],
        pinnedLinks: [DockLinkItem] = [],
        excludedBundleIDs: [String] = [],
        isCatchAll: Bool = false,
        isCollapsed: Bool = false,
        isEnabled: Bool = true,
        templateID: String? = nil,
        showLabel: Bool = true,
        showSymbolInLabel: Bool = true,
        labelAlignmentOverride: SegmentLabelAlignmentOverride = .inherit
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.color = color
        self.tintOpacity = tintOpacity
        self.rules = rules
        self.pinnedBundleIDs = pinnedBundleIDs
        self.pinnedLinks = pinnedLinks
        self.excludedBundleIDs = excludedBundleIDs
        self.isCatchAll = isCatchAll
        self.isCollapsed = isCollapsed
        self.isEnabled = isEnabled
        self.templateID = templateID
        self.showLabel = showLabel
        self.showSymbolInLabel = showSymbolInLabel
        self.labelAlignmentOverride = labelAlignmentOverride
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbolName, color, tintOpacity, rules
        case pinnedBundleIDs, pinnedLinks, excludedBundleIDs, isCatchAll, isCollapsed, isEnabled, templateID
        case showLabel, showSymbolInLabel, labelAlignmentOverride
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbolName = try c.decode(String.self, forKey: .symbolName)
        color = try c.decode(CodableColor.self, forKey: .color)
        tintOpacity = try c.decode(Double.self, forKey: .tintOpacity)
        rules = try c.decode(SegmentRule.self, forKey: .rules)
        pinnedBundleIDs = try c.decodeIfPresent([String].self, forKey: .pinnedBundleIDs) ?? []
        pinnedLinks = try c.decodeIfPresent([DockLinkItem].self, forKey: .pinnedLinks) ?? []
        excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
        isCatchAll = try c.decodeIfPresent(Bool.self, forKey: .isCatchAll) ?? false
        isCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        templateID = try c.decodeIfPresent(String.self, forKey: .templateID)
        showLabel = try c.decodeIfPresent(Bool.self, forKey: .showLabel) ?? true
        showSymbolInLabel = try c.decodeIfPresent(Bool.self, forKey: .showSymbolInLabel) ?? true
        labelAlignmentOverride = try c.decodeIfPresent(SegmentLabelAlignmentOverride.self, forKey: .labelAlignmentOverride) ?? .inherit
    }
}

struct DockAppItem: Identifiable, Equatable, Hashable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let name: String
    let bundleURL: URL?
    let category: String?
    var isRunning: Bool
    var isFrontmost: Bool
    var isHidden: Bool
    var activeWindowCount: Int
    var lastUsedDate: Date
    var isPinned: Bool
    var processIdentifier: pid_t?
    var isTrash: Bool = false

    var hasActiveSession: Bool {
        isRunning && (isFrontmost || (!isHidden && activeWindowCount > 0))
    }

    var activityTier: Int {
        if isFrontmost { return 3 }
        if hasActiveSession { return 2 }
        if isRunning { return 1 }
        return 0
    }
}

enum DockSortMode: String, Codable, CaseIterable, Identifiable {
    case activeAndLastUsed = "activeAndLastUsed"
    case lastUsedOnly = "lastUsedOnly"
    case alphabetical = "alphabetical"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activeAndLastUsed: return "Active Sessions & Last Used"
        case .lastUsedOnly: return "Last Used Only"
        case .alphabetical: return "Alphabetical"
        }
    }

    var subtitle: String {
        switch self {
        case .activeAndLastUsed:
            return "Prioritizes active sessions & open windows first, sorted by most recently used."
        case .lastUsedOnly:
            return "Sorts strictly by most recently used timestamp."
        case .alphabetical:
            return "Sorts A–Z inside each segment."
        }
    }
}

enum DockPosition: String, Codable, CaseIterable, Identifiable {
    case bottomFloating = "bottomFloating"
    case topFloating = "topFloating"
    case leftFloating = "leftFloating"
    case rightFloating = "rightFloating"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottomFloating: return "Bottom (Above Native Dock)"
        case .topFloating: return "Top (Below Menu Bar)"
        case .leftFloating: return "Left Edge"
        case .rightFloating: return "Right Edge"
        }
    }

    var isVertical: Bool {
        self == .leftFloating || self == .rightFloating
    }
}

enum GlassAppearance: String, Codable, CaseIterable, Identifiable {
    case regular = "regular"
    case clear = "clear"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regular: return "Regular Liquid Glass"
        case .clear: return "Clear Liquid Glass"
        }
    }
}

enum SegmentBackgroundMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case solidAnimatedGradient
    case liquidGlassGradient
    case liquidGlassRegular
    case liquidGlassClear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .solidAnimatedGradient: return "Animated Solid Gradient"
        case .liquidGlassGradient: return "Liquid Glass + Gradient"
        case .liquidGlassRegular: return "Regular Liquid Glass"
        case .liquidGlassClear: return "Clear Liquid Glass"
        }
    }

    var subtitle: String {
        switch self {
        case .solidAnimatedGradient:
            return "Lush, solid animated MeshGradient backgrounds with specular rim lighting."
        case .liquidGlassGradient:
            return "Translucent Liquid Glass infused with a gentle living color gradient."
        case .liquidGlassRegular:
            return "Native macOS Regular Liquid Glass tinted by each segment's color."
        case .liquidGlassClear:
            return "Ultra-transparent macOS Clear Liquid Glass with colored tint."
        }
    }
}

enum AnimationPreset: String, CaseIterable, Identifiable {
    case snappy
    case balanced
    case silkySlow
    case cinematic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .snappy: return "Snappy (0.7×)"
        case .balanced: return "Balanced (1.0×)"
        case .silkySlow: return "Silky Slow (1.5×)"
        case .cinematic: return "Cinematic (2.1×)"
        }
    }

    var scale: Double {
        switch self {
        case .snappy: return 0.7
        case .balanced: return 1.0
        case .silkySlow: return 1.5
        case .cinematic: return 2.1
        }
    }
}

struct DockSettings: Codable, Equatable {
    var sortMode: DockSortMode = .activeAndLastUsed
    var prioritizeActiveSegments: Bool = false
    var showSegmentLabels: Bool = true
    var showActiveIndicators: Bool = true
    var showEmptySegments: Bool = false
    var iconSize: Double = 44
    var dockPosition: DockPosition = .bottomFloating
    var edgeOffset: Double = 10
    var autoHide: Bool = false
    var glassAppearance: GlassAppearance = .regular
    var backgroundMode: SegmentBackgroundMode = .solidAnimatedGradient
    var animationScale: Double = 1.5
    var gradientFlowSpeed: Double = 0.75
    var animateGradients: Bool = true
    var globalTintMultiplier: Double = 1.0
    var showDockControls: Bool = true
    var spaceBehavior: WindowSpaceBehavior = .smartDodge
    var tagAppearance: SegmentTagAppearance = SegmentTagAppearance()

    var effectiveSpringResponse: Double {
        0.42 * animationScale
    }

    var effectiveHoverResponse: Double {
        0.26 * animationScale
    }

    var effectivePanelDuration: Double {
        0.34 * animationScale
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case sortMode, prioritizeActiveSegments, showSegmentLabels, showActiveIndicators
        case showEmptySegments, iconSize, dockPosition, edgeOffset, autoHide
        case glassAppearance, backgroundMode, animationScale, gradientFlowSpeed, animateGradients
        case globalTintMultiplier, showDockControls
        case spaceBehavior, tagAppearance
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sortMode = try c.decodeIfPresent(DockSortMode.self, forKey: .sortMode) ?? .activeAndLastUsed
        prioritizeActiveSegments = try c.decodeIfPresent(Bool.self, forKey: .prioritizeActiveSegments) ?? false
        showSegmentLabels = try c.decodeIfPresent(Bool.self, forKey: .showSegmentLabels) ?? true
        showActiveIndicators = try c.decodeIfPresent(Bool.self, forKey: .showActiveIndicators) ?? true
        showEmptySegments = try c.decodeIfPresent(Bool.self, forKey: .showEmptySegments) ?? false
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? 44
        dockPosition = try c.decodeIfPresent(DockPosition.self, forKey: .dockPosition) ?? .bottomFloating
        edgeOffset = try c.decodeIfPresent(Double.self, forKey: .edgeOffset) ?? 10
        autoHide = try c.decodeIfPresent(Bool.self, forKey: .autoHide) ?? false
        glassAppearance = try c.decodeIfPresent(GlassAppearance.self, forKey: .glassAppearance) ?? .regular
        backgroundMode = try c.decodeIfPresent(SegmentBackgroundMode.self, forKey: .backgroundMode) ?? .solidAnimatedGradient
        animationScale = try c.decodeIfPresent(Double.self, forKey: .animationScale) ?? 1.5
        gradientFlowSpeed = try c.decodeIfPresent(Double.self, forKey: .gradientFlowSpeed) ?? 0.75
        animateGradients = try c.decodeIfPresent(Bool.self, forKey: .animateGradients) ?? true
        globalTintMultiplier = try c.decodeIfPresent(Double.self, forKey: .globalTintMultiplier) ?? 1.0
        showDockControls = try c.decodeIfPresent(Bool.self, forKey: .showDockControls) ?? true
        spaceBehavior = try c.decodeIfPresent(WindowSpaceBehavior.self, forKey: .spaceBehavior) ?? .smartDodge
        tagAppearance = try c.decodeIfPresent(SegmentTagAppearance.self, forKey: .tagAppearance) ?? SegmentTagAppearance()
    }
}

struct DockConfiguration: Codable {
    var segments: [DockSegment]
    var settings: DockSettings
    var lastUsedTimestamps: [String: Date]
    var customAppearances: [String: CustomItemAppearance]

    init(
        segments: [DockSegment],
        settings: DockSettings,
        lastUsedTimestamps: [String: Date],
        customAppearances: [String: CustomItemAppearance] = [:]
    ) {
        self.segments = segments
        self.settings = settings
        self.lastUsedTimestamps = lastUsedTimestamps
        self.customAppearances = customAppearances
    }

    private enum CodingKeys: String, CodingKey {
        case segments, settings, lastUsedTimestamps, customAppearances
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        segments = try c.decode([DockSegment].self, forKey: .segments)
        settings = try c.decode(DockSettings.self, forKey: .settings)
        lastUsedTimestamps = try c.decodeIfPresent([String: Date].self, forKey: .lastUsedTimestamps) ?? [:]
        customAppearances = try c.decodeIfPresent([String: CustomItemAppearance].self, forKey: .customAppearances) ?? [:]
    }
}

struct BucketedSegment: Identifiable {
    let segment: DockSegment
    let apps: [DockAppItem]
    let links: [DockLinkItem]

    var id: UUID { segment.id }

    var totalItemCount: Int {
        apps.count + links.count
    }

    var activeSessionCount: Int {
        apps.filter { $0.hasActiveSession }.count
    }

    var hasFrontmostApp: Bool {
        apps.contains { $0.isFrontmost }
    }

    var latestUsedDate: Date {
        let maxApp = apps.map(\.lastUsedDate).max() ?? .distantPast
        let maxLink = links.map(\.lastUsedDate).max() ?? .distantPast
        return max(maxApp, maxLink)
    }
}
