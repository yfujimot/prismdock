import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ConfiguratorTab: String, CaseIterable, Identifiable {
    case segments = "Segments"
    case tagStyle = "Tag Style & Fonts"
    case behavior = "Space & Sorting"
    case license = "License"

    var id: String { rawValue }
}

struct ConfiguratorView: View {
    @Bindable var store: DockStore
    @State private var licenseManager = LicenseManager.shared
    @State var selectedSegmentID: UUID?
    @State var showSuggestionsSheet: Bool
    @State var selectedTab: ConfiguratorTab
    @State private var newKeywordText: String = ""
    @State private var newLinkURLText: String = ""
    @State private var newLinkTitleText: String = ""
    @State private var appSearchText: String = ""
    @State private var customizerTarget: CustomizerTarget?
    @State private var importStatusMessage: String?
    @State private var isAccessibilityTrusted: Bool = WindowSpaceManager.isAccessibilityTrusted
    @State private var licenseKeyInput: String = ""
    @State private var selectedLicenseProvider: LicenseProvider = LicenseStorefrontConfig.defaultProvider

    init(
        store: DockStore,
        initialSegmentID: UUID? = nil,
        openSuggestions: Bool = false,
        initialTab: ConfiguratorTab = .segments
    ) {
        self.store = store
        self._selectedSegmentID = State(initialValue: initialSegmentID ?? store.segments.first?.id)
        self._showSuggestionsSheet = State(initialValue: openSuggestions)
        self._selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            Divider()

            Group {
                switch selectedTab {
                case .segments:
                    segmentsSplitView
                case .tagStyle:
                    tagStyleView
                case .behavior:
                    dockSettingsView
                case .license:
                    licenseView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 860, minHeight: 600)
        .sheet(isPresented: $showSuggestionsSheet) {
            SuggestionsSheetView(store: store) { addedSegment in
                selectedSegmentID = addedSegment.id
            }
        }
        .sheet(item: $customizerTarget) { target in
            ItemIconCustomizerView(
                store: store,
                itemKey: target.key,
                defaultName: target.defaultName,
                defaultColor: target.accentColor,
                onClose: { customizerTarget = nil }
            )
        }
        .onChange(of: store.segments.map(\.id)) { _, newIDs in
            if let current = selectedSegmentID, !newIDs.contains(current) {
                selectedSegmentID = newIDs.first
            } else if selectedSegmentID == nil {
                selectedSegmentID = newIDs.first
            }
        }
        .onAppear {
            isAccessibilityTrusted = WindowSpaceManager.isAccessibilityTrusted
        }
    }

    private var topHeaderBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("PrismDock")
                        .font(.headline)
                    Text("Liquid Glass Segments · Native Dock Untouched")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Picker("", selection: $selectedTab) {
                ForEach(ConfiguratorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 420)

            Spacer()

            Button {
                showSuggestionsSheet = true
            } label: {
                Label("Suggestions", systemImage: "sparkles")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Tab 1: Segments

    private var segmentsSplitView: some View {
        HSplitView {
            segmentSidebar
                .frame(minWidth: 255, idealWidth: 275, maxWidth: 320)

            segmentDetailArea
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var segmentSidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Segments (Priority Order)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.segments.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if store.segments.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Empty Segment List")
                        .font(.headline)
                    Text("Start from scratch with a blank segment or pick from curated suggestions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    HStack(spacing: 8) {
                        Button("Suggestions") {
                            showSuggestionsSheet = true
                        }
                        .buttonStyle(.borderedProminent)

                        Button("New Blank") {
                            let created = store.addBlankSegment()
                            selectedSegmentID = created.id
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selectedSegmentID) {
                    ForEach(Array(store.segments.enumerated()), id: \.element.id) { index, segment in
                        segmentSidebarRow(segment: segment, priorityIndex: index)
                            .tag(segment.id)
                    }
                    .onMove { source, destination in
                        store.moveSegment(from: source, to: destination)
                    }
                }
                .listStyle(.sidebar)
            }

            Divider()

            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        let created = store.addBlankSegment()
                        selectedSegmentID = created.id
                    } label: {
                        Label("Blank", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        showSuggestionsSheet = true
                    } label: {
                        Label("Suggestions", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 6) {
                    Button("Start Empty") {
                        store.clearAllSegments()
                        selectedSegmentID = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button("Reset Starter") {
                        store.resetToStarterSegments()
                        selectedSegmentID = store.segments.first?.id
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(10)
        }
    }

    private func segmentSidebarRow(segment: DockSegment, priorityIndex: Int) -> some View {
        let matchedCount = store.bucketedSegments.first(where: { $0.id == segment.id })?.apps.count ?? 0
        return HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(segment.color.swiftUIColor.opacity(0.28))
                    .frame(width: 26, height: 26)
                Image(systemName: segment.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(segment.color.swiftUIColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(segment.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .opacity(segment.isEnabled ? 1 : 0.45)

                    if !segment.showLabel {
                        Image(systemName: "tag.slash")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .help("Tag name hidden on dock")
                    }

                    if segment.isCatchAll {
                        Text("Catch-all")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.secondary.opacity(0.18), in: Capsule())
                    }
                }
                Text("Priority #\(priorityIndex + 1) · \(matchedCount) active/pinned")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    store.moveSegmentPriority(id: segment.id, direction: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9.5, weight: .bold))
                }
                .buttonStyle(.plain)
                .disabled(priorityIndex == 0)
                .opacity(priorityIndex == 0 ? 0.25 : 0.75)

                Button {
                    store.moveSegmentPriority(id: segment.id, direction: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                }
                .buttonStyle(.plain)
                .disabled(priorityIndex == store.segments.count - 1)
                .opacity(priorityIndex == store.segments.count - 1 ? 0.25 : 0.75)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var segmentDetailArea: some View {
        if let selectedID = selectedSegmentID,
           let segmentIndex = store.segments.firstIndex(where: { $0.id == selectedID }) {
            segmentEditor(index: segmentIndex)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text("Select or Add a Segment")
                    .font(.title3.weight(.semibold))
                Text("Configure colored Liquid Glass buckets, auto-matching keywords, categories, and pinned apps.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func segmentEditor(index: Int) -> some View {
        let segment = store.segments[index]
        let colorBinding = Binding<Color>(
            get: { store.segments[index].color.swiftUIColor },
            set: { newColor in
                store.segments[index].color = CodableColor(color: newColor)
                store.commitMutation()
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                liveGlassPreview(for: segment)

                GroupBox("Segment Identity, Color & Tag") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            TextField("Segment Name", text: Binding(
                                get: { store.segments[index].name },
                                set: {
                                    store.segments[index].name = $0
                                    store.commitMutation()
                                }
                            ))
                            .textFieldStyle(.roundedBorder)

                            Toggle("Enabled", isOn: Binding(
                                get: { store.segments[index].isEnabled },
                                set: {
                                    store.segments[index].isEnabled = $0
                                    store.commitMutation()
                                }
                            ))
                            .toggleStyle(.switch)

                            Button(role: .destructive) {
                                let idToDelete = store.segments[index].id
                                store.deleteSegment(id: idToDelete)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .help("Delete segment")
                        }

                        // Per-segment tag visibility & alignment
                        HStack(spacing: 14) {
                            Toggle("Show Tag Name", isOn: Binding(
                                get: { store.segments[index].showLabel },
                                set: {
                                    store.segments[index].showLabel = $0
                                    store.commitMutation()
                                }
                            ))

                            Toggle("Show Tag Icon", isOn: Binding(
                                get: { store.segments[index].showSymbolInLabel },
                                set: {
                                    store.segments[index].showSymbolInLabel = $0
                                    store.commitMutation()
                                }
                            ))
                            .disabled(!store.segments[index].showLabel)

                            Spacer()

                            HStack(spacing: 6) {
                                Text("Tag Alignment")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { store.segments[index].labelAlignmentOverride },
                                    set: {
                                        store.segments[index].labelAlignmentOverride = $0
                                        store.commitMutation()
                                    }
                                )) {
                                    ForEach(SegmentLabelAlignmentOverride.allCases) { align in
                                        Text(align.title).tag(align)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 220)
                                .disabled(!store.segments[index].showLabel)
                            }
                        }

                        Divider()

                        HStack(spacing: 8) {
                            Text("Glass Color")
                                .font(.callout.weight(.medium))
                                .frame(width: 84, alignment: .leading)

                            ForEach(CodableColor.palette, id: \.name) { preset in
                                Button {
                                    store.segments[index].color = preset.color
                                    store.commitMutation()
                                } label: {
                                    Circle()
                                        .fill(preset.color.swiftUIColor)
                                        .frame(width: 20, height: 20)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.white, lineWidth: store.segments[index].color == preset.color ? 2.2 : 0)
                                        )
                                        .shadow(color: preset.color.swiftUIColor.opacity(0.45), radius: 3)
                                }
                                .buttonStyle(.plain)
                                .help(preset.name)
                            }

                            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                                .labelsHidden()
                                .help("Custom color")
                        }

                        HStack(spacing: 12) {
                            Text("Color Tint")
                                .font(.callout.weight(.medium))
                                .frame(width: 84, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.segments[index].tintOpacity },
                                set: {
                                    store.segments[index].tintOpacity = $0
                                    store.commitMutation()
                                }
                            ), in: 0.10...0.72)
                            Text("\(Int(store.segments[index].tintOpacity * 100))%")
                                .font(.caption.monospacedDigit())
                                .frame(width: 38, alignment: .trailing)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Icon Symbol")
                                .font(.callout.weight(.medium))
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 10), alignment: .leading, spacing: 6) {
                                ForEach(SegmentSuggestions.symbolChoices, id: \.self) { symbol in
                                    let isSelected = store.segments[index].symbolName == symbol
                                    Button {
                                        store.segments[index].symbolName = symbol
                                        store.commitMutation()
                                    } label: {
                                        Image(systemName: symbol)
                                            .font(.system(size: 13))
                                            .frame(width: 28, height: 26)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(isSelected ? store.segments[index].color.swiftUIColor.opacity(0.28) : Color.secondary.opacity(0.10))
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .strokeBorder(isSelected ? store.segments[index].color.swiftUIColor : .clear, lineWidth: 1.2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Toggle("Use as Catch-All segment (collects any running app not matched by earlier segments)", isOn: Binding(
                            get: { store.segments[index].isCatchAll },
                            set: {
                                store.segments[index].isCatchAll = $0
                                store.commitMutation()
                            }
                        ))
                        .font(.callout)
                    }
                    .padding(6)
                }

                if !segment.isCatchAll {
                    GroupBox("Auto-Match Rules (Keywords & App Categories)") {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                TextField("Add keyword (e.g. claude, cursor, chrome, slack)...", text: $newKeywordText)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit {
                                        addKeyword(to: index)
                                    }
                                Button("Add") {
                                    addKeyword(to: index)
                                }
                                .disabled(newKeywordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }

                            if segment.rules.keywords.isEmpty {
                                Text("No keywords yet. Add keywords to automatically route matching running apps into this segment.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                FlowChipLayout(spacing: 6) {
                                    ForEach(segment.rules.keywords, id: \.self) { keyword in
                                        HStack(spacing: 4) {
                                            Text(keyword)
                                                .font(.caption.weight(.medium))
                                            Button {
                                                store.segments[index].rules.keywords.removeAll { $0 == keyword }
                                                store.commitMutation()
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(segment.color.swiftUIColor.opacity(0.16), in: Capsule())
                                    }
                                }
                            }

                            Divider()

                            Text("macOS App Categories")
                                .font(.callout.weight(.medium))

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                                ForEach(SegmentSuggestions.macOSCategories, id: \.id) { cat in
                                    let isSelected = segment.rules.appCategories.contains(cat.id)
                                    Toggle(cat.title, isOn: Binding(
                                        get: { isSelected },
                                        set: { enabled in
                                            if enabled {
                                                if !store.segments[index].rules.appCategories.contains(cat.id) {
                                                    store.segments[index].rules.appCategories.append(cat.id)
                                                }
                                            } else {
                                                store.segments[index].rules.appCategories.removeAll { $0 == cat.id }
                                            }
                                            store.commitMutation()
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .font(.caption)
                                }
                            }
                        }
                        .padding(6)
                    }
                }

                GroupBox("Pinned & Assigned Apps") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TextField("Search installed apps to pin or assign to \"\(segment.name)\"...", text: $appSearchText)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                store.refreshInstalledApps()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .help("Rescan installed applications")
                        }

                        let filteredApps = filteredInstalledApps(for: segment)
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(filteredApps.prefix(40)) { app in
                                    let isPinnedHere = segment.pinnedBundleIDs.contains(app.bundleIdentifier)
                                    let autoMatches = !segment.isCatchAll && segment.rules.matches(app: app.toPreviewItem())
                                    HStack(spacing: 8) {
                                        Image(nsImage: IconCache.shared.icon(for: app.bundleIdentifier, bundleURL: app.bundleURL))
                                            .resizable()
                                            .frame(width: 22, height: 22)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(app.name)
                                                .font(.system(size: 12, weight: .medium))
                                            Text(app.bundleIdentifier)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        if autoMatches && !isPinnedHere {
                                            Text("Auto-matched")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(segment.color.swiftUIColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(segment.color.swiftUIColor.opacity(0.15), in: Capsule())
                                        }

                                        Button {
                                            customizerTarget = CustomizerTarget(
                                                key: app.bundleIdentifier,
                                                defaultName: app.name,
                                                accentColor: segment.color
                                            )
                                        } label: {
                                            Image(systemName: "paintbrush")
                                        }
                                        .buttonStyle(.borderless)
                                        .help("Customize icon & label for \(app.name)")

                                        Button(isPinnedHere ? "Pinned" : "Pin Here") {
                                            store.togglePin(bundleID: app.bundleIdentifier, inSegment: segment.id)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(isPinnedHere ? segment.color.swiftUIColor : .secondary)
                                        .controlSize(.small)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(isPinnedHere ? segment.color.swiftUIColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                        .frame(height: 185)
                    }
                    .padding(6)
                }

                // Pinned Web Links (Opens in Default Browser)
                GroupBox("Pinned Web Links (Opens in Default Browser)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Drag any URL from your browser straight onto this segment on the dock—or add a link below and customize its icon.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            TextField("URL (e.g. https://github.com or linear.app)", text: $newLinkURLText)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addLink(to: segment.id) }

                            TextField("Label (optional)", text: $newLinkTitleText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                                .onSubmit { addLink(to: segment.id) }

                            Button("Add Link") {
                                addLink(to: segment.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(newLinkURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if segment.pinnedLinks.isEmpty {
                            Text("No pinned links in \"\(segment.name)\" yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            let _ = store.iconRevision
                            VStack(spacing: 6) {
                                ForEach(segment.pinnedLinks) { link in
                                    let linkIcon = IconCache.shared.icon(
                                        for: link,
                                        segmentColor: segment.color,
                                        customAppearance: store.customAppearances[link.appearanceKey],
                                        onFaviconLoaded: { store.bumpIconRevision() }
                                    )
                                    HStack(spacing: 8) {
                                        Image(nsImage: linkIcon)
                                            .resizable()
                                            .frame(width: 24, height: 24)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(store.displayName(for: link))
                                                .font(.system(size: 12, weight: .medium))
                                            Text(link.urlString)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        Button("Customize Icon") {
                                            customizerTarget = CustomizerTarget(
                                                key: link.appearanceKey,
                                                defaultName: link.title,
                                                accentColor: segment.color
                                            )
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)

                                        Button(role: .destructive) {
                                            store.removeLink(id: link.id, fromSegment: segment.id)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    .padding(6)
                }
            }
            .padding(16)
        }
    }

    private func liveGlassPreview(for segment: DockSegment) -> some View {
        let bucket = store.bucketedSegments.first(where: { $0.id == segment.id })
        let previewApps = bucket?.apps.prefix(5) ?? []
        let tagAppearance = store.settings.tagAppearance
        let shouldShowTag = store.settings.showSegmentLabels && segment.showLabel
        let alignment = segment.labelAlignmentOverride.resolved(fallback: tagAppearance.alignment).horizontalAlignment

        return ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.13, blue: 0.20),
                            Color(red: 0.18, green: 0.14, blue: 0.28),
                            Color(red: 0.08, green: 0.18, blue: 0.26)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            GlassEffectContainer {
                VStack(alignment: alignment, spacing: 6) {
                    if shouldShowTag && tagAppearance.placement == .top {
                        SegmentTagView(
                            name: segment.name,
                            symbolName: segment.symbolName,
                            showSymbol: segment.showSymbolInLabel,
                            tintColor: segment.color.swiftUIColor,
                            activeSessionCount: bucket?.activeSessionCount ?? 2,
                            totalAppCount: max(3, previewApps.count),
                            isCollapsed: false,
                            appearance: tagAppearance
                        )
                    }

                    HStack(spacing: 8) {
                        if previewApps.isEmpty {
                            ForEach(0..<4, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(.white.opacity(0.22))
                                    .frame(width: 36, height: 36)
                            }
                        } else {
                            ForEach(Array(previewApps)) { app in
                                Image(nsImage: IconCache.shared.icon(for: app.bundleIdentifier, bundleURL: app.bundleURL))
                                    .resizable()
                                    .frame(width: 36, height: 36)
                            }
                        }
                    }

                    if shouldShowTag && tagAppearance.placement == .bottom {
                        SegmentTagView(
                            name: segment.name,
                            symbolName: segment.symbolName,
                            showSymbol: segment.showSymbolInLabel,
                            tintColor: segment.color.swiftUIColor,
                            activeSessionCount: bucket?.activeSessionCount ?? 2,
                            totalAppCount: max(3, previewApps.count),
                            isCollapsed: false,
                            appearance: tagAppearance
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .styledSegmentSurface(
                    codableColor: segment.color,
                    phaseOffset: Double(abs(segment.id.hashValue % 1000)) * 0.017,
                    tintOpacity: min(0.78, segment.tintOpacity * store.settings.globalTintMultiplier),
                    backgroundMode: store.settings.backgroundMode,
                    gradientSpeed: store.settings.gradientFlowSpeed,
                    animateGradients: store.settings.animateGradients,
                    cornerRadius: 22,
                    isDropTarget: false
                )
            }
            .padding(.vertical, 14)
        }
        .frame(height: 124)
    }

    // MARK: - Tab 2: Tag Style & Fonts

    private var tagStyleView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Live multi-segment preview
                liveMultiSegmentTagPreview

                GroupBox("Tag Aesthetic & Alignment") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Show segment tags globally (can also disable individual segments below)", isOn: Binding(
                            get: { store.settings.showSegmentLabels },
                            set: {
                                store.settings.showSegmentLabels = $0
                                store.commitMutation()
                            }
                        ))

                        Divider()

                        HStack {
                            Text("Tag Aesthetic")
                                .frame(width: 140, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.style },
                                set: {
                                    store.settings.tagAppearance.style = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(SegmentLabelStyle.allCases) { style in
                                    Text(style.title).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        HStack {
                            Text("Default Alignment")
                                .frame(width: 140, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.alignment },
                                set: {
                                    store.settings.tagAppearance.alignment = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(SegmentLabelAlignment.allCases) { align in
                                    Text(align.title).tag(align)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 260)

                            Spacer()

                            Text("Placement")
                                .foregroundStyle(.secondary)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.placement },
                                set: {
                                    store.settings.tagAppearance.placement = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(SegmentLabelPlacement.allCases) { place in
                                    Text(place.title).tag(place)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 220)
                        }

                        Toggle("Show active session count pill inside tag", isOn: Binding(
                            get: { store.settings.tagAppearance.showSessionCount },
                            set: {
                                store.settings.tagAppearance.showSessionCount = $0
                                store.commitMutation()
                            }
                        ))
                    }
                    .padding(8)
                }

                GroupBox("Tag Typography & Font") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Font Family")
                                .frame(width: 140, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.fontDesign },
                                set: {
                                    store.settings.tagAppearance.fontDesign = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(LabelFontDesign.allCases) { design in
                                    Text(design.title).tag(design)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        HStack {
                            Text("Font Weight")
                                .frame(width: 140, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.fontWeight },
                                set: {
                                    store.settings.tagAppearance.fontWeight = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(LabelFontWeight.allCases) { weight in
                                    Text(weight.title).tag(weight)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        HStack {
                            Text("Text Casing")
                                .frame(width: 140, alignment: .leading)
                            Picker("", selection: Binding(
                                get: { store.settings.tagAppearance.textCase },
                                set: {
                                    store.settings.tagAppearance.textCase = $0
                                    store.commitMutation()
                                }
                            )) {
                                ForEach(LabelTextCase.allCases) { tc in
                                    Text(tc.title).tag(tc)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 320)
                        }

                        HStack {
                            Text("Font Size")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.tagAppearance.fontSize },
                                set: {
                                    store.settings.tagAppearance.fontSize = $0
                                    store.commitMutation()
                                }
                            ), in: 8.5...15.0, step: 0.5)
                            Text(String(format: "%.1f pt", store.settings.tagAppearance.fontSize))
                                .font(.caption.monospacedDigit())
                                .frame(width: 48, alignment: .trailing)
                        }

                        HStack {
                            Text("Letter Spacing")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.tagAppearance.letterSpacing },
                                set: {
                                    store.settings.tagAppearance.letterSpacing = $0
                                    store.commitMutation()
                                }
                            ), in: -0.4...2.4, step: 0.1)
                            Text(String(format: "%.1f pt", store.settings.tagAppearance.letterSpacing))
                                .font(.caption.monospacedDigit())
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                    .padding(8)
                }

                GroupBox("Per-Segment Tag Name & Alignment Overrides") {
                    VStack(spacing: 8) {
                        if store.segments.isEmpty {
                            Text("Add segments to configure per-segment tag visibility and alignment.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(8)
                        } else {
                            ForEach(Array(store.segments.enumerated()), id: \.element.id) { idx, seg in
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(seg.color.swiftUIColor)
                                        .frame(width: 10, height: 10)

                                    Text(seg.name)
                                        .font(.callout.weight(.medium))
                                        .frame(width: 150, alignment: .leading)
                                        .lineLimit(1)

                                    Toggle("Show Name", isOn: Binding(
                                        get: { store.segments[idx].showLabel },
                                        set: {
                                            store.segments[idx].showLabel = $0
                                            store.commitMutation()
                                        }
                                    ))
                                    .toggleStyle(.checkbox)

                                    Toggle("Icon", isOn: Binding(
                                        get: { store.segments[idx].showSymbolInLabel },
                                        set: {
                                            store.segments[idx].showSymbolInLabel = $0
                                            store.commitMutation()
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .disabled(!store.segments[idx].showLabel)

                                    Spacer()

                                    Picker("", selection: Binding(
                                        get: { store.segments[idx].labelAlignmentOverride },
                                        set: {
                                            store.segments[idx].labelAlignmentOverride = $0
                                            store.commitMutation()
                                        }
                                    )) {
                                        ForEach(SegmentLabelAlignmentOverride.allCases) { align in
                                            Text(align.title).tag(align)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 220)
                                    .disabled(!store.segments[idx].showLabel)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .padding(8)
                }
            }
            .padding(18)
        }
    }

    private var liveMultiSegmentTagPreview: some View {
        let previewSegments = Array(store.segments.filter(\.isEnabled).prefix(3))
        let tagAppearance = store.settings.tagAppearance

        return ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.09, green: 0.11, blue: 0.19),
                            Color(red: 0.16, green: 0.13, blue: 0.27),
                            Color(red: 0.07, green: 0.17, blue: 0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            GlassEffectContainer(spacing: 10) {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(previewSegments) { seg in
                        let showTag = store.settings.showSegmentLabels && seg.showLabel
                        let align = seg.labelAlignmentOverride.resolved(fallback: tagAppearance.alignment).horizontalAlignment
                        VStack(alignment: align, spacing: 6) {
                            if showTag && tagAppearance.placement == .top {
                                SegmentTagView(
                                    name: seg.name,
                                    symbolName: seg.symbolName,
                                    showSymbol: seg.showSymbolInLabel,
                                    tintColor: seg.color.swiftUIColor,
                                    activeSessionCount: 2,
                                    totalAppCount: 3,
                                    isCollapsed: false,
                                    appearance: tagAppearance
                                )
                            }

                            HStack(spacing: 6) {
                                ForEach(0..<3, id: \.self) { _ in
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(.white.opacity(0.24))
                                        .frame(width: 34, height: 34)
                                }
                            }

                            if showTag && tagAppearance.placement == .bottom {
                                SegmentTagView(
                                    name: seg.name,
                                    symbolName: seg.symbolName,
                                    showSymbol: seg.showSymbolInLabel,
                                    tintColor: seg.color.swiftUIColor,
                                    activeSessionCount: 2,
                                    totalAppCount: 3,
                                    isCollapsed: false,
                                    appearance: tagAppearance
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .styledSegmentSurface(
                            codableColor: seg.color,
                            phaseOffset: Double(abs(seg.id.hashValue % 1000)) * 0.017,
                            tintOpacity: min(0.78, seg.tintOpacity * store.settings.globalTintMultiplier),
                            backgroundMode: store.settings.backgroundMode,
                            gradientSpeed: store.settings.gradientFlowSpeed,
                            animateGradients: store.settings.animateGradients,
                            cornerRadius: 21,
                            isDropTarget: false
                        )
                    }
                }
            }
            .padding(14)
        }
        .frame(height: 124)
    }

    // MARK: - Tab 3: Space & Sorting

    private var dockSettingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Original macOS Dock Untouched")
                            .font(.headline)
                        Text("PrismDock runs independently and never writes to com.apple.dock or restarts Apple's Dock.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(store.isEffectivelyMinimized ? "Restore Dock" : "Minimize Dock") {
                        store.toggleMinimized()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(12)
                .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                GroupBox("Window Space Respect & Overlap Handling") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("When app windows enter the dock zone", selection: Binding(
                            get: { store.settings.spaceBehavior },
                            set: {
                                store.settings.spaceBehavior = $0
                                store.commitMutation()
                                isAccessibilityTrusted = WindowSpaceManager.isAccessibilityTrusted
                            }
                        )) {
                            ForEach(WindowSpaceBehavior.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }

                        Text(store.settings.spaceBehavior.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if store.settings.spaceBehavior == .reserveSpace {
                            Divider()
                            HStack(spacing: 10) {
                                Image(systemName: isAccessibilityTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(isAccessibilityTrusted ? .green : .orange)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isAccessibilityTrusted
                                         ? "Accessibility Granted — PrismDock is actively reserving its screen strip."
                                         : "Accessibility Permission Needed for Space Reservation")
                                        .font(.callout.weight(.medium))
                                    if !isAccessibilityTrusted {
                                        Text("Until granted, PrismDock automatically uses Smart Dodge so it still won't barge over your windows.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                if !isAccessibilityTrusted {
                                    Button("Request Access") {
                                        WindowSpaceManager.requestAccessibilityPermission()
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                            isAccessibilityTrusted = WindowSpaceManager.isAccessibilityTrusted
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)

                                    Button("System Settings") {
                                        WindowSpaceManager.openAccessibilitySettings()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .padding(8)
                            .background((isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(8)
                }

                GroupBox("Dynamic Sorting & Active Session Priority") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Sort apps inside each segment", selection: Binding(
                            get: { store.settings.sortMode },
                            set: {
                                store.settings.sortMode = $0
                                store.commitMutation()
                            }
                        )) {
                            ForEach(DockSortMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }

                        Text(store.settings.sortMode.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Divider()

                        Toggle("Dynamically bubble segments with active sessions to the front", isOn: Binding(
                            get: { store.settings.prioritizeActiveSegments },
                            set: {
                                store.settings.prioritizeActiveSegments = $0
                                store.commitMutation()
                            }
                        ))

                        Toggle("Show active session & running indicators under icons", isOn: Binding(
                            get: { store.settings.showActiveIndicators },
                            set: {
                                store.settings.showActiveIndicators = $0
                                store.commitMutation()
                            }
                        ))
                    }
                    .padding(8)
                }

                GroupBox("Segment Background Surface & Gradient Motion") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Background Mode", selection: Binding(
                            get: { store.settings.backgroundMode },
                            set: {
                                store.settings.backgroundMode = $0
                                store.commitMutation()
                            }
                        )) {
                            ForEach(SegmentBackgroundMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }

                        Text(store.settings.backgroundMode.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if store.settings.backgroundMode == .solidAnimatedGradient || store.settings.backgroundMode == .liquidGlassGradient {
                            Divider()

                            Toggle("Animate flowing gradients", isOn: Binding(
                                get: { store.settings.animateGradients },
                                set: {
                                    store.settings.animateGradients = $0
                                    store.commitMutation()
                                }
                            ))

                            HStack {
                                Text("Gradient Flow Speed")
                                    .frame(width: 140, alignment: .leading)
                                Slider(value: Binding(
                                    get: { store.settings.gradientFlowSpeed },
                                    set: {
                                        store.settings.gradientFlowSpeed = $0
                                        store.commitMutation()
                                    }
                                ), in: 0.2...2.2, step: 0.05)
                                .disabled(!store.settings.animateGradients)
                                Text(String(format: "%.2f×", store.settings.gradientFlowSpeed))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .padding(8)
                }

                GroupBox("Animation Smoothness & Pace") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Text("Presets")
                                .frame(width: 140, alignment: .leading)
                            ForEach(AnimationPreset.allCases) { preset in
                                let isSelected = abs(store.settings.animationScale - preset.scale) < 0.08
                                Button(preset.title) {
                                    store.settings.animationScale = preset.scale
                                    store.commitMutation()
                                }
                                .buttonStyle(.bordered)
                                .tint(isSelected ? .accentColor : .secondary)
                                .controlSize(.small)
                            }
                        }

                        HStack {
                            Text("Animation Slowness")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.animationScale },
                                set: {
                                    store.settings.animationScale = $0
                                    store.commitMutation()
                                }
                            ), in: 0.5...2.5, step: 0.05)
                            Text(String(format: "%.2f×", store.settings.animationScale))
                                .font(.caption.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
                        }

                        Text("Controls dock expand/minimize transitions, hover spring, segment collapse, and active app reordering. Higher values feel slower and silkier.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }

                GroupBox("Layout & Sizing") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Dock Position", selection: Binding(
                            get: { store.settings.dockPosition },
                            set: {
                                store.settings.dockPosition = $0
                                store.commitMutation()
                            }
                        )) {
                            ForEach(DockPosition.allCases) { pos in
                                Text(pos.title).tag(pos)
                            }
                        }

                        HStack {
                            Text("Icon Size")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.iconSize },
                                set: {
                                    store.settings.iconSize = $0
                                    store.commitMutation()
                                }
                            ), in: 32...62, step: 2)
                            Text("\(Int(store.settings.iconSize)) pt")
                                .font(.caption.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
                        }

                        HStack {
                            Text("Color Tint Strength")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.globalTintMultiplier },
                                set: {
                                    store.settings.globalTintMultiplier = $0
                                    store.commitMutation()
                                }
                            ), in: 0.4...1.8)
                            Text("\(Int(store.settings.globalTintMultiplier * 100))%")
                                .font(.caption.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
                        }

                        HStack {
                            Text("Edge Offset")
                                .frame(width: 140, alignment: .leading)
                            Slider(value: Binding(
                                get: { store.settings.edgeOffset },
                                set: {
                                    store.settings.edgeOffset = $0
                                    store.commitMutation()
                                }
                            ), in: 2...48, step: 2)
                            Text("\(Int(store.settings.edgeOffset)) pt")
                                .font(.caption.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
                        }

                        Divider()

                        Toggle("Show empty segments (for drag-and-drop targets)", isOn: Binding(
                            get: { store.settings.showEmptySegments },
                            set: {
                                store.settings.showEmptySegments = $0
                                store.commitMutation()
                            }
                        ))

                        Toggle("Show '+' and settings buttons alongside minimize button", isOn: Binding(
                            get: { store.settings.showDockControls },
                            set: {
                                store.settings.showDockControls = $0
                                store.commitMutation()
                            }
                        ))

                        Toggle("Auto-hide PrismDock completely until cursor touches edge", isOn: Binding(
                            get: { store.settings.autoHide },
                            set: {
                                store.settings.autoHide = $0
                                store.commitMutation()
                            }
                        ))
                    }
                    .padding(8)
                }

                GroupBox("Optional Read-Only Dock Import") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Pin your existing Dock favorites into matching segments")
                                .font(.callout.weight(.medium))
                            Text("Strictly reads com.apple.dock.plist without modifying anything.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let msg = importStatusMessage {
                                Text(msg)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            }
                        }
                        Spacer()
                        Button("Import (Read-Only)") {
                            let count = store.importPinnedAppsFromNativeDockReadOnly()
                            importStatusMessage = count > 0
                                ? "Imported \(count) pinned app(s) into matching segments."
                                : "No additional matching apps to import."
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(8)
                }
            }
            .padding(18)
        }
    }

    // MARK: - Tab 4: License & Activation

    private var licenseView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Status Hero Banner
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(licenseBannerColor.opacity(0.18))
                            .frame(width: 48, height: 48)
                        Image(systemName: licenseBannerSymbol)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(licenseBannerColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(licenseManager.status.badgeText)
                            .font(.title3.weight(.bold))
                        Text(licenseSubtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if case .licensed = licenseManager.status {
                        Button("Deactivate This Mac", role: .destructive) {
                            Task {
                                await licenseManager.deactivateCurrentMac()
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(licenseManager.isProcessing)
                    } else {
                        Button {
                            licenseManager.openCheckout(url: LicenseStorefrontConfig.pricingPageURL)
                        } label: {
                            Label("Buy One-Time License ($14.99)", systemImage: "sparkles")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
                .background(licenseBannerColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))

                if case .licensed(_, let maskedKey, let provider) = licenseManager.status {
                    GroupBox("Active License Details") {
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledContent("License Key", value: maskedKey)
                            LabeledContent("Provider", value: provider.title)
                            LabeledContent("Activated Device", value: licenseManager.machineDisplayName)
                            if let email = licenseManager.customerEmail, !email.isEmpty {
                                LabeledContent("Email", value: email)
                            }
                            Text("Moving to a new Mac? Click \"Deactivate This Mac\" above to free this activation slot immediately.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                        .padding(8)
                    }
                } else {
                    GroupBox("Activate Your License Key") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("After purchasing PrismDock, your license key is automatically generated and emailed to you. Paste it below to unlock lifetime access on this Mac.")
                                .font(.callout)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                TextField("Paste license key (e.g. PRISM-SOLO-XXXX-XXXX or checkout key)...", text: $licenseKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))

                                Button {
                                    Task {
                                        await licenseManager.activate(rawKey: licenseKeyInput, preferredProvider: selectedLicenseProvider)
                                    }
                                } label: {
                                    if licenseManager.isProcessing {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text("Activate")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(licenseKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || licenseManager.isProcessing)
                            }

                            Picker("Verification Provider", selection: $selectedLicenseProvider) {
                                ForEach(LicenseProvider.allCases) { p in
                                    Text(p.title).tag(p)
                                }
                            }
                            .pickerStyle(.segmented)

                            if let err = licenseManager.lastError {
                                Label(err, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }

                            if let ok = licenseManager.statusMessage {
                                Label(ok, systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                        }
                        .padding(8)
                    }

                    GroupBox("One-Time Purchase · No Subscriptions") {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Solo Mac — $14.99")
                                    .font(.headline)
                                Text("1 Mac activation · Lifetime v1.x updates · Instant automated license key · 1-click Mac transfer.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Get Solo") {
                                licenseManager.openCheckout(url: LicenseStorefrontConfig.soloCheckoutURL)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(8)

                        Divider()

                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Pro Multi-Mac — $24.99")
                                    .font(.headline)
                                Text("Up to 3 Macs · All future updates · Instant automated license key · Priority support.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Get Pro") {
                                licenseManager.openCheckout(url: LicenseStorefrontConfig.proCheckoutURL)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(8)
                    }
                }
            }
            .padding(18)
        }
    }

    private var licenseBannerColor: Color {
        switch licenseManager.status {
        case .licensed: return .green
        case .unlicensed: return .indigo
        }
    }

    private var licenseBannerSymbol: String {
        switch licenseManager.status {
        case .licensed: return "checkmark.seal.fill"
        case .unlicensed: return "key.fill"
        }
    }

    private var licenseSubtitle: String {
        switch licenseManager.status {
        case .licensed:
            return "Thank you for supporting YF Apps! All PrismDock features are unlocked on \(licenseManager.machineDisplayName)."
        case .unlicensed:
            return "Enter your Polar.sh license key below to activate PrismDock on \(licenseManager.machineDisplayName), or purchase a one-time license."
        }
    }

    // MARK: - Helpers

    private func addKeyword(to index: Int) {
        let trimmed = newKeywordText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !store.segments[index].rules.keywords.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            store.segments[index].rules.keywords.append(trimmed)
            store.commitMutation()
        }
        newKeywordText = ""
    }

    private func addLink(to segmentID: UUID) {
        let urlTrimmed = newLinkURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlTrimmed.isEmpty else { return }
        store.addLink(urlString: urlTrimmed, title: newLinkTitleText, toSegment: segmentID)
        newLinkURLText = ""
        newLinkTitleText = ""
    }

    private func filteredInstalledApps(for segment: DockSegment) -> [InstalledAppInfo] {
        let query = appSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [InstalledAppInfo]
        if query.isEmpty {
            base = store.installedApps
        } else {
            base = store.installedApps.filter {
                $0.name.lowercased().contains(query) || $0.bundleIdentifier.lowercased().contains(query)
            }
        }
        return base.sorted { lhs, rhs in
            let lPinned = segment.pinnedBundleIDs.contains(lhs.bundleIdentifier)
            let rPinned = segment.pinnedBundleIDs.contains(rhs.bundleIdentifier)
            if lPinned != rPinned { return lPinned }
            let lMatch = !segment.isCatchAll && segment.rules.matches(app: lhs.toPreviewItem())
            let rMatch = !segment.isCatchAll && segment.rules.matches(app: rhs.toPreviewItem())
            if lMatch != rMatch { return lMatch }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

struct SuggestionsSheetView: View {
    @Bindable var store: DockStore
    let onAdded: (DockSegment) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggested Segments")
                        .font(.title2.weight(.bold))
                    Text("Add smart auto-bucketing segments with pre-configured colors, or start blank.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(SegmentSuggestions.all) { suggestion in
                        let alreadyAdded = store.hasSuggestion(suggestion)
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(suggestion.color.swiftUIColor.opacity(0.24))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(suggestion.color.swiftUIColor.opacity(0.55), lineWidth: 1)
                                    )
                                    .frame(width: 42, height: 42)

                                Image(systemName: suggestion.symbolName)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(suggestion.color.swiftUIColor)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(suggestion.name)
                                        .font(.headline)
                                    if suggestion.isCatchAll {
                                        Text("Catch-all")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.secondary.opacity(0.18), in: Capsule())
                                    }
                                }

                                Text(suggestion.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                if !suggestion.rules.keywords.isEmpty {
                                    Text("Matches: " + suggestion.rules.keywords.prefix(7).joined(separator: ", ") + (suggestion.rules.keywords.count > 7 ? "…" : ""))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary.opacity(0.85))
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            Button {
                                let created = store.addSuggestion(suggestion)
                                onAdded(created)
                            } label: {
                                Label(alreadyAdded ? "Add Another" : "Add", systemImage: alreadyAdded ? "plus.circle" : "plus.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(alreadyAdded ? .secondary : suggestion.color.swiftUIColor)
                            .controlSize(.small)
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(16)
            }

            Divider()

            HStack {
                Button("Create Blank Segment Instead") {
                    let blank = store.addBlankSegment()
                    onAdded(blank)
                    dismiss()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Clear All Segments (Start Empty)", role: .destructive) {
                    store.clearAllSegments()
                }
                .buttonStyle(.borderless)
                .font(.callout)
            }
            .padding(14)
        }
        .frame(width: 600, height: 540)
    }
}

private extension InstalledAppInfo {
    func toPreviewItem() -> DockAppItem {
        DockAppItem(
            bundleIdentifier: bundleIdentifier,
            name: name,
            bundleURL: bundleURL,
            category: category,
            isRunning: false,
            isFrontmost: false,
            isHidden: false,
            activeWindowCount: 0,
            lastUsedDate: spotlightLastUsed ?? .distantPast,
            isPinned: false,
            processIdentifier: nil
        )
    }
}

struct CustomizerTarget: Identifiable {
    var id: String { key }
    let key: String
    let defaultName: String
    let accentColor: CodableColor
}

enum IconModeTab: String, CaseIterable, Identifiable {
    case image = "Image File"
    case symbol = "Symbol Tile"
    case emoji = "Emoji Tile"

    var id: String { rawValue }
}

struct ItemIconCustomizerView: View {
    @Bindable var store: DockStore
    let itemKey: String
    let defaultName: String
    let defaultColor: CodableColor
    let onClose: () -> Void

    @State private var customName: String
    @State private var mode: IconModeTab
    @State private var selectedSymbol: String
    @State private var emojiText: String
    @State private var tileColor: CodableColor
    @State private var imageFilename: String?

    init(
        store: DockStore,
        itemKey: String,
        defaultName: String,
        defaultColor: CodableColor,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.itemKey = itemKey
        self.defaultName = defaultName
        self.defaultColor = defaultColor
        self.onClose = onClose

        let existing = store.customAppearances[itemKey]
        self._customName = State(initialValue: existing?.customName ?? "")

        switch existing?.iconKind {
        case .imageFile(let file):
            self._mode = State(initialValue: .image)
            self._imageFilename = State(initialValue: file)
            self._selectedSymbol = State(initialValue: "globe")
            self._emojiText = State(initialValue: "🚀")
            self._tileColor = State(initialValue: defaultColor)
        case .symbol(let sym, let col):
            self._mode = State(initialValue: .symbol)
            self._imageFilename = State(initialValue: nil)
            self._selectedSymbol = State(initialValue: sym)
            self._emojiText = State(initialValue: "🚀")
            self._tileColor = State(initialValue: col)
        case .emoji(let em, let col):
            self._mode = State(initialValue: .emoji)
            self._imageFilename = State(initialValue: nil)
            self._selectedSymbol = State(initialValue: "globe")
            self._emojiText = State(initialValue: em)
            self._tileColor = State(initialValue: col)
        case nil:
            self._mode = State(initialValue: .symbol)
            self._imageFilename = State(initialValue: nil)
            self._selectedSymbol = State(initialValue: "globe")
            self._emojiText = State(initialValue: "🚀")
            self._tileColor = State(initialValue: defaultColor)
        }
    }

    private var previewImage: NSImage? {
        switch mode {
        case .image:
            if let file = imageFilename {
                return IconCache.shared.renderedCustomIcon(key: itemKey, kind: .imageFile(filename: file))
            }
            return nil
        case .symbol:
            return IconCache.shared.renderSymbolTile(symbolName: selectedSymbol, color: tileColor)
        case .emoji:
            return IconCache.shared.renderEmojiTile(emoji: emojiText.isEmpty ? "🚀" : emojiText, color: tileColor)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.quaternary)
                        .frame(width: 68, height: 68)
                    if let img = previewImage {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 62, height: 62)
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultName : customName)
                        .font(.headline)
                    Text("Custom icon & tooltip label")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                TextField("Custom display label (leave blank for \"\(defaultName)\")", text: $customName)
                    .textFieldStyle(.roundedBorder)

                Picker("Icon Source", selection: $mode) {
                    ForEach(IconModeTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .image:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pick any PNG, JPG, ICNS, or WebP icon image from your Mac. PrismDock saves a local copy automatically.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack {
                            Button {
                                pickImageFile()
                            } label: {
                                Label("Choose Image File…", systemImage: "photo.on.rectangle.angled")
                            }
                            .buttonStyle(.borderedProminent)

                            if let file = imageFilename {
                                Text(file)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                case .symbol:
                    VStack(alignment: .leading, spacing: 10) {
                        tileColorRow
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 10), alignment: .leading, spacing: 6) {
                            ForEach(SegmentSuggestions.symbolChoices, id: \.self) { sym in
                                Button {
                                    selectedSymbol = sym
                                } label: {
                                    Image(systemName: sym)
                                        .font(.system(size: 14))
                                        .frame(width: 32, height: 30)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7)
                                                .fill(selectedSymbol == sym ? tileColor.swiftUIColor.opacity(0.28) : Color.secondary.opacity(0.10))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .strokeBorder(selectedSymbol == sym ? tileColor.swiftUIColor : .clear, lineWidth: 1.3)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                case .emoji:
                    VStack(alignment: .leading, spacing: 10) {
                        tileColorRow
                        TextField("Enter an emoji (e.g. 🚀, ⚡️, 🧠, 🎨, 🌐)", text: $emojiText)
                            .textFieldStyle(.roundedBorder)
                            .font(.title3)
                    }
                }

                Spacer()
            }
            .padding(16)

            Divider()

            HStack {
                Button("Reset to Default", role: .destructive) {
                    store.updateCustomAppearance(for: itemKey, appearance: nil)
                    onClose()
                }
                .buttonStyle(.borderless)

                Spacer()

                Button("Cancel") {
                    onClose()
                }
                .buttonStyle(.bordered)

                Button("Save Icon") {
                    saveCustomization()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 450, height: 470)
    }

    private var tileColorRow: some View {
        HStack(spacing: 7) {
            Text("Tile Color")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(CodableColor.palette, id: \.name) { preset in
                Button {
                    tileColor = preset.color
                } label: {
                    Circle()
                        .fill(preset.color.swiftUIColor)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.white, lineWidth: tileColor == preset.color ? 2 : 0))
                }
                .buttonStyle(.plain)
            }
            ColorPicker("", selection: Binding(
                get: { tileColor.swiftUIColor },
                set: { tileColor = CodableColor(color: $0) }
            ), supportsOpacity: false)
            .labelsHidden()
        }
    }

    private func pickImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .icns, .tiff, .webP, .heic]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            if let saved = IconCache.shared.saveCustomImage(from: url, for: itemKey) {
                imageFilename = saved
            }
        }
    }

    private func saveCustomization() {
        let trimmedName = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        let iconKind: CustomIconKind?
        switch mode {
        case .image:
            iconKind = imageFilename.map { .imageFile(filename: $0) }
        case .symbol:
            iconKind = .symbol(name: selectedSymbol, color: tileColor)
        case .emoji:
            let em = emojiText.trimmingCharacters(in: .whitespacesAndNewlines)
            iconKind = .emoji(value: em.isEmpty ? "🚀" : em, color: tileColor)
        }

        let appearance = CustomItemAppearance(
            customName: trimmedName.isEmpty ? nil : trimmedName,
            iconKind: iconKind
        )
        store.updateCustomAppearance(for: itemKey, appearance: appearance)
        onClose()
    }
}

struct FlowChipLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 420
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
