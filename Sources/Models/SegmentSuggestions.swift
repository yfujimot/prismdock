import Foundation

struct SegmentSuggestion: Identifiable {
    let id: String
    let name: String
    let description: String
    let symbolName: String
    let color: CodableColor
    let tintOpacity: Double
    let rules: SegmentRule
    let isCatchAll: Bool

    func makeSegment() -> DockSegment {
        DockSegment(
            name: name,
            symbolName: symbolName,
            color: color,
            tintOpacity: tintOpacity,
            rules: rules,
            isCatchAll: isCatchAll,
            templateID: id
        )
    }
}

enum SegmentSuggestions {
    static let codingAgents = SegmentSuggestion(
        id: "coding-agents",
        name: "Coding Agents",
        description: "AI coding agents, agent workspaces, IDEs, and developer terminals.",
        symbolName: "sparkles",
        color: CodableColor(hex: 0x7C5CFF),
        tintOpacity: 0.38,
        rules: SegmentRule(
            keywords: [
                "claude", "cursor", "antigravity", "t3 code", "t3code",
                "hermes", "codex", "windsurf", "chatgpt", "gemini", "grok",
                "ollama", "unsloth", "zed", "cline", "goose", "aider",
                "copilot", "kiro", "warp", "iterm", "ghostty", "terminal",
                "xcode", "visual studio code", "vscode", "android studio",
                "mlx", "n8n", "docker"
            ],
            bundleIdentifiers: [
                "com.apple.dt.Xcode",
                "com.microsoft.VSCode",
                "com.todesktop.230313mzl4w4u92",
                "com.anthropic.claudefordesktop",
                "com.googlecode.iterm2",
                "dev.warp.Warp-Stable",
                "com.apple.Terminal"
            ],
            appCategories: [
                "public.app-category.developer-tools"
            ]
        ),
        isCatchAll: false
    )

    static let browsers = SegmentSuggestion(
        id: "browsers-web",
        name: "Browsers & Web",
        description: "Web browsers and browser-based workspaces.",
        symbolName: "globe",
        color: CodableColor(hex: 0x0EA5E9),
        tintOpacity: 0.36,
        rules: SegmentRule(
            keywords: [
                "safari", "chrome", "ego lite", "ego-lite", "ego (",
                "arc", "brave", "firefox", "microsoft edge", "edge",
                "dia", "orion", "zen", "vivaldi", "opera", "sigmaos",
                "chromium", "webkit", "tor browser", "duckduckgo"
            ],
            bundleIdentifiers: [
                "com.apple.Safari",
                "com.google.Chrome",
                "company.thebrowser.Browser",
                "com.brave.Browser",
                "org.mozilla.firefox",
                "com.microsoft.edgemac"
            ],
            appCategories: []
        ),
        isCatchAll: false
    )

    static let communication = SegmentSuggestion(
        id: "communication",
        name: "Communication",
        description: "Chat, email, meetings, and voice tools.",
        symbolName: "bubble.left.and.bubble.right.fill",
        color: CodableColor(hex: 0x10B981),
        tintOpacity: 0.35,
        rules: SegmentRule(
            keywords: [
                "slack", "discord", "messages", "mail", "whatsapp",
                "telegram", "zoom", "teams", "facetime", "superhuman",
                "mimestream", "signal", "spark", "granola", "meet",
                "wispr", "superwhisper"
            ],
            bundleIdentifiers: [
                "com.tinyspeck.slackmacgap",
                "com.hnc.Discord",
                "com.apple.MobileSMS",
                "com.apple.mail",
                "us.zoom.xos"
            ],
            appCategories: [
                "public.app-category.social-networking"
            ]
        ),
        isCatchAll: false
    )

    static let productivity = SegmentSuggestion(
        id: "productivity-notes",
        name: "Productivity & Notes",
        description: "Notes, tasks, calendars, time tracking, and office docs.",
        symbolName: "checklist",
        color: CodableColor(hex: 0xF59E0B),
        tintOpacity: 0.34,
        rules: SegmentRule(
            keywords: [
                "obsidian", "things", "fantastical", "notion", "notes",
                "calendar", "reminders", "toggl", "linear", "craft",
                "bear", "raycast", "keynote", "pages", "numbers", "muse"
            ],
            bundleIdentifiers: [
                "md.obsidian",
                "com.culturedcode.ThingsMac",
                "com.flexibits.fantastical2.mac",
                "com.apple.Notes",
                "com.apple.iCal"
            ],
            appCategories: [
                "public.app-category.productivity",
                "public.app-category.business"
            ]
        ),
        isCatchAll: false
    )

    static let creativeMedia = SegmentSuggestion(
        id: "creative-media",
        name: "Creative & Media",
        description: "Design, 3D, video, image generation, and music apps.",
        symbolName: "paintbrush.pointed.fill",
        color: CodableColor(hex: 0xF43F5E),
        tintOpacity: 0.35,
        rules: SegmentRule(
            keywords: [
                "spotify", "music", "sketch", "figma", "blender",
                "after effects", "media encoder", "photoshop", "illustrator",
                "draw things", "comfy", "godot", "photos", "vlc",
                "quicktime", "davinci", "final cut", "voicebox"
            ],
            bundleIdentifiers: [
                "com.spotify.client",
                "com.apple.Music",
                "com.bohemiancoding.sketch3",
                "com.figma.Desktop"
            ],
            appCategories: [
                "public.app-category.graphics-design",
                "public.app-category.music",
                "public.app-category.video",
                "public.app-category.photography",
                "public.app-category.entertainment"
            ]
        ),
        isCatchAll: false
    )

    static let utilities = SegmentSuggestion(
        id: "system-utilities",
        name: "System & Utilities",
        description: "Finder, System Settings, display tools, and system helpers.",
        symbolName: "wrench.and.screwdriver.fill",
        color: CodableColor(hex: 0x14B8A6),
        tintOpacity: 0.33,
        rules: SegmentRule(
            keywords: [
                "finder", "system settings", "system preferences",
                "activity monitor", "preview", "betterdisplay", "moom",
                "monitorcontrol", "1password", "stats", "amphetamine",
                "surfshark", "teamviewer", "windows app", "keysmith"
            ],
            bundleIdentifiers: [
                "com.apple.finder",
                "com.apple.systempreferences",
                "com.apple.Preview",
                "com.apple.ActivityMonitor"
            ],
            appCategories: [
                "public.app-category.utilities"
            ]
        ),
        isCatchAll: false
    )

    static let otherCatchAll = SegmentSuggestion(
        id: "other-active",
        name: "Other Active",
        description: "Catch-all segment for any running app that doesn't match above.",
        symbolName: "square.grid.2x2.fill",
        color: CodableColor(hex: 0x64748B),
        tintOpacity: 0.30,
        rules: SegmentRule(),
        isCatchAll: true
    )

    static let all: [SegmentSuggestion] = [
        codingAgents,
        browsers,
        communication,
        productivity,
        creativeMedia,
        utilities,
        otherCatchAll
    ]

    /// Initial starter configuration prioritizing Coding Agents & Browsers first.
    static func starterSegments() -> [DockSegment] {
        [
            codingAgents.makeSegment(),
            browsers.makeSegment(),
            communication.makeSegment(),
            productivity.makeSegment(),
            otherCatchAll.makeSegment()
        ]
    }

    static let symbolChoices: [String] = [
        "sparkles",
        "globe",
        "terminal.fill",
        "cpu.fill",
        "bubble.left.and.bubble.right.fill",
        "checklist",
        "paintbrush.pointed.fill",
        "music.note",
        "wrench.and.screwdriver.fill",
        "folder.fill",
        "bolt.fill",
        "flame.fill",
        "star.fill",
        "bookmark.fill",
        "tray.full.fill",
        "square.grid.2x2.fill",
        "hammer.fill",
        "safari.fill",
        "play.rectangle.fill",
        "doc.text.fill"
    ]

    static let macOSCategories: [(id: String, title: String)] = [
        ("public.app-category.developer-tools", "Developer Tools"),
        ("public.app-category.productivity", "Productivity"),
        ("public.app-category.social-networking", "Social Networking"),
        ("public.app-category.graphics-design", "Graphics & Design"),
        ("public.app-category.music", "Music"),
        ("public.app-category.video", "Video"),
        ("public.app-category.photography", "Photography"),
        ("public.app-category.utilities", "Utilities"),
        ("public.app-category.business", "Business"),
        ("public.app-category.entertainment", "Entertainment"),
        ("public.app-category.education", "Education"),
        ("public.app-category.finance", "Finance")
    ]
}
