import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockBarView: View {
    @Bindable var store: DockStore
    let onOpenConfigurator: (_ focusSegmentID: UUID?, _ openSuggestions: Bool) -> Void
    let onCustomizeItem: (_ key: String, _ defaultName: String, _ accentColor: CodableColor) -> Void
    let onSizeChanged: () -> Void

    @State private var hoveredAppID: String?
    @State private var dropTargetedAppID: String?
    @State private var dropTargetedSegmentID: UUID?
    @State private var isHoveringMinimizedPill: Bool = false

    private var isVertical: Bool {
        store.settings.dockPosition.isVertical
    }

    private var isMinimized: Bool {
        store.isEffectivelyMinimized
    }

    private var smoothSpring: Animation {
        .spring(response: store.settings.effectiveSpringResponse, dampingFraction: 0.90)
    }

    private var expandRevealAnimation: Animation {
        .timingCurve(0.22, 1.0, 0.36, 1.0, duration: store.settings.effectivePanelDuration)
    }

    private var hoverSpring: Animation {
        .spring(response: store.settings.effectiveHoverResponse, dampingFraction: 0.80)
    }

    private var edgeAlignment: Alignment {
        switch store.settings.dockPosition {
        case .bottomFloating: return .bottom
        case .topFloating: return .top
        case .leftFloating: return .leading
        case .rightFloating: return .trailing
        }
    }

    private var hiddenSlideOffset: CGSize {
        switch store.settings.dockPosition {
        case .bottomFloating: return CGSize(width: 0, height: 16)
        case .topFloating: return CGSize(width: 0, height: -16)
        case .leftFloating: return CGSize(width: -16, height: 0)
        case .rightFloating: return CGSize(width: 16, height: 0)
        }
    }

    var body: some View {
        ZStack(alignment: edgeAlignment) {
            // Keep the expanded dock mounted inside the ZStack so initial expand NEVER
            // cold-allocates 20+ CALayers or causes frame-0 layout stutters.
            Group {
                if isVertical {
                    verticalContent
                } else {
                    horizontalContent
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, isVertical ? 14 : 34)
            .padding(.bottom, 12)
            .scaleEffect(isMinimized ? 0.92 : 1.0, anchor: scaleAnchor)
            .offset(isMinimized ? hiddenSlideOffset : .zero)
            .opacity(isMinimized ? 0.0 : 1.0)
            .allowsHitTesting(!isMinimized)
            .animation(expandRevealAnimation, value: isMinimized)

            // Minimized / Auto-Tucked Restore Pill overlays smoothly on the exact same anchor edge
            minimizedRestorePill
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .scaleEffect(isMinimized ? 1.0 : 0.84, anchor: scaleAnchor)
                .opacity(isMinimized ? 1.0 : 0.0)
                .allowsHitTesting(isMinimized)
                .animation(expandRevealAnimation, value: isMinimized)
        }
        .coordinateSpace(name: "prismDockRoot")
        .animation(smoothSpring, value: store.bucketedSegments.map(\.id))
        .animation(smoothSpring, value: store.bucketedSegments.map { $0.apps.map(\.id) })
        .onChange(of: layoutSignature) { _, _ in
            onSizeChanged()
        }
        .onAppear {
            onSizeChanged()
        }
    }

    private var scaleAnchor: UnitPoint {
        switch store.settings.dockPosition {
        case .bottomFloating: return .bottom
        case .topFloating: return .top
        case .leftFloating: return .leading
        case .rightFloating: return .trailing
        }
    }

    private var layoutSignature: String {
        let segPart = store.bucketedSegments.map { bucket in
            "\(bucket.id.uuidString):\(bucket.segment.isCollapsed):\(bucket.segment.showLabel):\(bucket.segment.showSymbolInLabel):\(bucket.segment.labelAlignmentOverride.rawValue):\(bucket.apps.count):\(bucket.links.count)"
        }.joined(separator: "|")
        let tag = store.settings.tagAppearance
        return "\(isMinimized)-\(store.iconRevision)-\(segPart)-\(store.settings.dockPosition.rawValue)-\(Int(store.settings.iconSize))-\(Int(store.settings.edgeOffset))-\(store.settings.autoHide)-\(store.settings.spaceBehavior.rawValue)-\(store.settings.backgroundMode.rawValue)-\(store.settings.showSegmentLabels)-\(store.settings.showDockControls)-\(tag.placement.rawValue)-\(tag.alignment.rawValue)-\(tag.style.rawValue)-\(Int(tag.fontSize * 10))"
    }

    // MARK: - Minimized / Restore Pill

    private var restoreChevronSymbol: String {
        switch store.settings.dockPosition {
        case .bottomFloating: return "chevron.up"
        case .topFloating: return "chevron.down"
        case .leftFloating: return "chevron.right"
        case .rightFloating: return "chevron.left"
        }
    }

    private var minimizeChevronSymbol: String {
        switch store.settings.dockPosition {
        case .bottomFloating: return "chevron.down"
        case .topFloating: return "chevron.up"
        case .leftFloating: return "chevron.left"
        case .rightFloating: return "chevron.right"
        }
    }

    private var minimizedRestorePill: some View {
        let enabledSegments = store.segments.filter(\.isEnabled)
        let activeColors: [Color] = Array(enabledSegments.prefix(5).map { $0.color.swiftUIColor })
        let leadCodableColor = enabledSegments.first?.color ?? CodableColor(hex: 0x7C5CFF)

        return Button {
            store.restoreFromMinimized()
        } label: {
            let layout = isVertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Image(systemName: restoreChevronSymbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))

                let dotsLayout = isVertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4.5))
                dotsLayout {
                    ForEach(Array(activeColors.enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(color)
                            .frame(width: 7.5, height: 7.5)
                            .overlay(Circle().strokeBorder(.white.opacity(0.78), lineWidth: 0.7))
                            .shadow(color: color.opacity(0.80), radius: 3.5)
                    }
                }
            }
            .padding(.horizontal, isVertical ? 9 : 13)
            .padding(.vertical, isVertical ? 12 : 8)
            .styledSegmentSurface(
                codableColor: leadCodableColor,
                phaseOffset: 0.4,
                tintOpacity: isHoveringMinimizedPill ? 0.38 : 0.26,
                backgroundMode: store.settings.backgroundMode,
                gradientSpeed: store.settings.gradientFlowSpeed,
                animateGradients: store.settings.animateGradients,
                cornerRadius: 18,
                isDropTarget: false
            )
            .scaleEffect(isHoveringMinimizedPill ? 1.06 : 1.0)
            .animation(hoverSpring, value: isHoveringMinimizedPill)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHoveringMinimizedPill = hovering
            // When auto-dodging an overlapping window (not manually minimized), hovering the pill peeks open the dock!
            if hovering && store.isAutoDodging && !store.isUserMinimized {
                store.isPeekingOverlappingWindow = true
            }
        }
        .dropDestination(for: URL.self) { _, _ in
            return false
        } isTargeted: { targeted in
            if targeted {
                store.isDraggingExternalItem = true
            }
        }
        .help("Hover or click to expand PrismDock")
        .contextMenu {
            Button {
                store.restoreFromMinimized()
            } label: {
                Label("Expand PrismDock", systemImage: restoreChevronSymbol)
            }
            Button {
                onOpenConfigurator(nil, false)
            } label: {
                Label("Configure Segments & Space…", systemImage: "slider.horizontal.3")
            }
        }
    }

    // MARK: - Expanded Dock Containers

    private var horizontalContent: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                if store.bucketedSegments.isEmpty {
                    emptyStatePod
                } else {
                    ForEach(store.bucketedSegments) { bucket in
                        segmentPod(bucket: bucket)
                    }
                }

                dockControlsPod
            }
        }
    }

    private var verticalContent: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(alignment: .center, spacing: 10) {
                if store.bucketedSegments.isEmpty {
                    emptyStatePod
                } else {
                    ForEach(store.bucketedSegments) { bucket in
                        segmentPod(bucket: bucket)
                    }
                }

                dockControlsPod
            }
        }
    }

    private var emptyStatePod: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))

            VStack(alignment: .leading, spacing: 2) {
                Text("No Segments Configured")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Add from suggestions or start your own buckets")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.75))
            }

            Button {
                onOpenConfigurator(nil, true)
            } label: {
                Label("Add Segments", systemImage: "plus.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.75), in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .styledSegmentSurface(
            codableColor: CodableColor(hex: 0x7C5CFF),
            phaseOffset: 0.0,
            tintOpacity: 0.34,
            backgroundMode: store.settings.backgroundMode,
            gradientSpeed: store.settings.gradientFlowSpeed,
            animateGradients: store.settings.animateGradients,
            cornerRadius: 22,
            isDropTarget: false
        )
    }

    // MARK: - Segment Pod

    @ViewBuilder
    private func segmentPod(bucket: BucketedSegment) -> some View {
        let segment = bucket.segment
        let tintColor = segment.color.swiftUIColor
        let effectiveTint = min(0.78, max(0.08, segment.tintOpacity * store.settings.globalTintMultiplier))
        let isDropTarget = dropTargetedSegmentID == segment.id
        let tagAppearance = store.settings.tagAppearance
        let shouldShowTag = (store.settings.showSegmentLabels && segment.showLabel) || segment.isCollapsed
        let resolvedAlignment: HorizontalAlignment = isVertical
            ? .center
            : segment.labelAlignmentOverride.resolved(fallback: tagAppearance.alignment).horizontalAlignment

        VStack(alignment: resolvedAlignment, spacing: 6) {
            if shouldShowTag && tagAppearance.placement == .top {
                segmentHeaderButton(bucket: bucket, tintColor: tintColor, appearance: tagAppearance)
            }

            if !segment.isCollapsed {
                if bucket.apps.isEmpty && bucket.links.isEmpty {
                    Text("Drop apps or links")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(minWidth: 88, minHeight: store.settings.iconSize)
                } else if isVertical {
                    VStack(spacing: 6) {
                        ForEach(bucket.apps) { app in
                            dockIconView(app: app, segment: segment, accentColor: tintColor)
                        }
                        ForEach(bucket.links) { link in
                            dockLinkView(link: link, segment: segment, accentColor: tintColor)
                        }
                    }
                } else {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(bucket.apps) { app in
                            dockIconView(app: app, segment: segment, accentColor: tintColor)
                        }
                        if !bucket.apps.isEmpty && !bucket.links.isEmpty {
                            Capsule()
                                .fill(.white.opacity(0.26))
                                .frame(width: 1.5, height: store.settings.iconSize * 0.62)
                                .padding(.horizontal, 2)
                                .padding(.bottom, 8)
                        }
                        ForEach(bucket.links) { link in
                            dockLinkView(link: link, segment: segment, accentColor: tintColor)
                        }
                    }
                }
            }

            if shouldShowTag && tagAppearance.placement == .bottom {
                segmentHeaderButton(bucket: bucket, tintColor: tintColor, appearance: tagAppearance)
            }
        }
        .padding(.horizontal, segment.isCollapsed ? 12 : 11)
        .padding(.top, (shouldShowTag && tagAppearance.placement == .top) ? 7 : 9)
        .padding(.bottom, (shouldShowTag && tagAppearance.placement == .bottom) ? 7 : 8)
        .styledSegmentSurface(
            codableColor: segment.color,
            phaseOffset: Double(abs(segment.id.hashValue % 1000)) * 0.017,
            tintOpacity: effectiveTint,
            backgroundMode: store.settings.backgroundMode,
            gradientSpeed: store.settings.gradientFlowSpeed,
            animateGradients: store.settings.animateGradients,
            cornerRadius: 23,
            isDropTarget: isDropTarget
        )
        .dropDestination(for: URL.self) { urls, _ in
            dropTargetedSegmentID = nil
            store.isDraggingExternalItem = false
            return store.handleDroppedURLs(urls, intoSegment: segment.id)
        } isTargeted: { targeted in
            dropTargetedSegmentID = targeted ? segment.id : (dropTargetedSegmentID == segment.id ? nil : dropTargetedSegmentID)
            if targeted {
                store.isDraggingExternalItem = true
            }
        }
        .dropDestination(for: String.self) { items, _ in
            dropTargetedSegmentID = nil
            store.isDraggingExternalItem = false
            guard let first = items.first, !first.isEmpty else { return false }
            return store.handleDroppedString(first, intoSegment: segment.id)
        } isTargeted: { targeted in
            dropTargetedSegmentID = targeted ? segment.id : (dropTargetedSegmentID == segment.id ? nil : dropTargetedSegmentID)
        }
        .contextMenu {
            Button {
                onOpenConfigurator(segment.id, false)
            } label: {
                Label("Edit \"\(segment.name)\"…", systemImage: "slider.horizontal.3")
            }

            Button {
                if let idx = store.segments.firstIndex(where: { $0.id == segment.id }) {
                    store.segments[idx].showLabel.toggle()
                    store.commitMutation()
                }
            } label: {
                Label(segment.showLabel ? "Hide Tag Name" : "Show Tag Name", systemImage: segment.showLabel ? "eye.slash" : "tag")
            }

            Button {
                store.toggleCollapse(segmentID: segment.id)
            } label: {
                Label(segment.isCollapsed ? "Expand Segment" : "Collapse Segment", systemImage: segment.isCollapsed ? "chevron.down.circle" : "chevron.up.circle")
            }

            Divider()

            Button {
                onOpenConfigurator(nil, true)
            } label: {
                Label("Add Segment from Suggestions…", systemImage: "sparkles")
            }
        }
    }

    private func segmentHeaderButton(
        bucket: BucketedSegment,
        tintColor: Color,
        appearance: SegmentTagAppearance
    ) -> some View {
        let segment = bucket.segment
        return Button {
            withAnimation(smoothSpring) {
                store.toggleCollapse(segmentID: segment.id)
            }
        } label: {
            SegmentTagView(
                name: segment.name,
                symbolName: segment.symbolName,
                showSymbol: segment.showSymbolInLabel,
                tintColor: tintColor,
                activeSessionCount: bucket.activeSessionCount,
                totalAppCount: bucket.totalItemCount,
                isCollapsed: segment.isCollapsed,
                appearance: appearance
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(segment.isCollapsed ? "Click to expand \(segment.name)" : "Click to collapse \(segment.name)")
    }

    // MARK: - App Icon

    @ViewBuilder
    private func dockIconView(app: DockAppItem, segment: DockSegment, accentColor: Color) -> some View {
        let isHovered = hoveredAppID == app.id
        let isSpringHovering = (store.dragHoveredBundleID == app.bundleIdentifier)
        let isDropTargeted = (dropTargetedAppID == app.id) || isSpringHovering
        let isJustSpringLoaded = (store.springLoadedBundleID == app.bundleIdentifier) && isSpringHovering
        let isElevated = isHovered || isDropTargeted
        let size = store.settings.iconSize
        let _ = store.iconRevision
        let customAppearance = store.customAppearances[app.bundleIdentifier]
        let iconImage = app.isTrash
            ? NSWorkspace.shared.icon(forFile: app.bundleURL?.path ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path)
            : IconCache.shared.icon(for: app.bundleIdentifier, bundleURL: app.bundleURL, customAppearance: customAppearance)

        VStack(spacing: 3) {
            Button {
                store.activateOrLaunch(app: app)
            } label: {
                ZStack {
                    if isDropTargeted {
                        RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                            .fill(.white.opacity(isJustSpringLoaded ? 0.44 : 0.30))
                            .overlay(
                                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                                    .strokeBorder(.white, lineWidth: isJustSpringLoaded ? 2.4 : 1.8)
                            )
                            .frame(width: size + 10, height: size + 10)
                            .shadow(color: .white.opacity(0.8), radius: 11, y: 1)
                    } else if app.isFrontmost {
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .fill(.white.opacity(0.22))
                            .overlay(
                                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                                    .strokeBorder(.white.opacity(0.55), lineWidth: 1.0)
                            )
                            .frame(width: size + 8, height: size + 8)
                            .shadow(color: accentColor.opacity(0.55), radius: 8, y: 1)
                    }

                    Image(nsImage: iconImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .opacity(app.isRunning || isDropTargeted ? 1.0 : 0.72)
                        .saturation(app.isRunning || isDropTargeted ? 1.0 : 0.85)
                        .shadow(color: .black.opacity(isElevated ? 0.38 : 0.22), radius: isElevated ? 9 : 4, y: isElevated ? 5 : 2)
                }
                .frame(width: size + 6, height: size + 6)
                .scaleEffect(isDropTargeted ? 1.24 : (isHovered ? 1.18 : 1.0))
                .offset(y: isElevated && !isVertical ? (isDropTargeted ? -7 : -5) : 0)
                .animation(hoverSpring, value: isElevated)
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("prismDockRoot"))
            } action: { rect in
                store.appIconFrames[app.bundleIdentifier] = rect
            }
            .overlay(alignment: .top) {
                if isElevated && !isVertical {
                    hoverTooltip(
                        for: app,
                        accentColor: accentColor,
                        isDropTargeted: isDropTargeted,
                        isJustSpringLoaded: isJustSpringLoaded
                    )
                    .offset(y: -36)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                    .allowsHitTesting(false)
                }
            }
            .onHover { inside in
                withAnimation(.easeInOut(duration: 0.16 * store.settings.animationScale)) {
                    if inside {
                        hoveredAppID = app.id
                    } else if hoveredAppID == app.id {
                        hoveredAppID = nil
                    }
                }
            }
            .draggable(app.bundleIdentifier) {
                Image(nsImage: iconImage)
                    .resizable()
                    .frame(width: 40, height: 40)
            }
            .dropDestination(for: URL.self) { urls, _ in
                dropTargetedAppID = nil
                store.isDraggingExternalItem = false
                guard !urls.isEmpty else { return false }
                if app.isTrash {
                    return store.moveItemsToTrash(urls)
                }
                store.openFiles(urls, with: app)
                return true
            } isTargeted: { targeted in
                withAnimation(hoverSpring) {
                    if targeted {
                        dropTargetedAppID = app.id
                        store.isDraggingExternalItem = true
                    } else if dropTargetedAppID == app.id {
                        dropTargetedAppID = nil
                    }
                }
            }
            .contextMenu {
                appContextMenu(app: app, currentSegment: segment)
            }

            if store.settings.showActiveIndicators {
                activityIndicator(for: app, accentColor: accentColor)
            }
        }
        .zIndex(isElevated ? 20 : 1)
    }

    @ViewBuilder
    private func dockLinkView(link: DockLinkItem, segment: DockSegment, accentColor: Color) -> some View {
        let hoverKey = link.appearanceKey
        let isHovered = hoveredAppID == hoverKey || store.dragHoveredBundleID == hoverKey
        let size = store.settings.iconSize
        let _ = store.iconRevision
        let customAppearance = store.customAppearances[link.appearanceKey]
        let title = store.displayName(for: link)
        let iconImage = IconCache.shared.icon(
            for: link,
            segmentColor: segment.color,
            customAppearance: customAppearance,
            onFaviconLoaded: { [weak store] in
                store?.bumpIconRevision()
            }
        )

        VStack(spacing: 3) {
            Button {
                store.openLink(link, inSegment: segment.id)
            } label: {
                ZStack {
                    Image(nsImage: iconImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .shadow(color: .black.opacity(isHovered ? 0.36 : 0.22), radius: isHovered ? 8 : 4, y: isHovered ? 4 : 2)
                }
                .frame(width: size + 6, height: size + 6)
                .scaleEffect(isHovered ? 1.18 : 1.0)
                .offset(y: isHovered && !isVertical ? -5 : 0)
                .animation(hoverSpring, value: isHovered)
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("prismDockRoot"))
            } action: { rect in
                store.linkIconFrames[link.id] = rect
            }
            .overlay(alignment: .top) {
                if isHovered && !isVertical {
                    HStack(spacing: 5) {
                        Image(systemName: "safari.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("·")
                            .foregroundStyle(.white.opacity(0.5))
                        Text(link.hostDisplay)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                    }
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(.black.opacity(0.76))
                            .overlay(Capsule().strokeBorder(accentColor.opacity(0.6), lineWidth: 0.8))
                    )
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                    .offset(y: -36)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                    .allowsHitTesting(false)
                }
            }
            .onHover { inside in
                withAnimation(.easeInOut(duration: 0.16 * store.settings.animationScale)) {
                    if inside {
                        hoveredAppID = hoverKey
                    } else if hoveredAppID == hoverKey {
                        hoveredAppID = nil
                    }
                }
            }
            .draggable(link.appearanceKey) {
                Image(nsImage: iconImage)
                    .resizable()
                    .frame(width: 40, height: 40)
            }
            .contextMenu {
                Button {
                    store.openLink(link, inSegment: segment.id)
                } label: {
                    Label("Open in Default Browser", systemImage: "safari")
                }

                Button {
                    onCustomizeItem(link.appearanceKey, link.title, segment.color)
                } label: {
                    Label("Customize Icon & Title…", systemImage: "paintbrush")
                }

                Menu("Move to Segment") {
                    ForEach(store.segments.filter(\.isEnabled)) { seg in
                        Button {
                            store.moveLink(id: link.id, toSegment: seg.id)
                        } label: {
                            Label(seg.name, systemImage: seg.symbolName)
                        }
                    }
                }

                Divider()

                Button(role: .destructive) {
                    store.removeLink(id: link.id, fromSegment: segment.id)
                } label: {
                    Label("Remove Link", systemImage: "trash")
                }
            }

            if store.settings.showActiveIndicators {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(height: 4)
            }
        }
        .zIndex(isHovered ? 20 : 1)
    }

    private func hoverTooltip(
        for app: DockAppItem,
        accentColor: Color,
        isDropTargeted: Bool = false,
        isJustSpringLoaded: Bool = false
    ) -> some View {
        let appDisplayName = store.displayName(for: app)
        return HStack(spacing: 5) {
            if isJustSpringLoaded {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.green)
                Text("Opened \(appDisplayName) — drop into window")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
            } else if isDropTargeted {
                Image(systemName: "arrow.up.forward.app.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
                Text("Hold to open \(appDisplayName)…")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(appDisplayName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)

                Text("·")
                    .foregroundStyle(.white.opacity(0.5))

                Text(statusDescription(for: app))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(
            Capsule()
                .fill(.black.opacity(isDropTargeted ? 0.84 : 0.72))
                .overlay(
                    Capsule()
                        .strokeBorder((isDropTargeted ? Color.white : accentColor).opacity(isDropTargeted ? 0.85 : 0.55), lineWidth: isDropTargeted ? 1.1 : 0.8)
                )
        )
        .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
    }

    private func statusDescription(for app: DockAppItem) -> String {
        if app.isFrontmost {
            return app.activeWindowCount > 1 ? "Active (\(app.activeWindowCount) windows)" : "Active now"
        }
        if app.hasActiveSession {
            let time = store.relativeTimeString(for: app.lastUsedDate)
            return app.activeWindowCount > 1 ? "\(app.activeWindowCount) windows · \(time)" : "Active · \(time)"
        }
        if app.isRunning {
            return "Running · \(store.relativeTimeString(for: app.lastUsedDate))"
        }
        return "Pinned"
    }

    @ViewBuilder
    private func activityIndicator(for app: DockAppItem, accentColor: Color) -> some View {
        if app.isFrontmost {
            Capsule()
                .fill(.white)
                .frame(width: 14, height: 3.5)
                .shadow(color: accentColor, radius: 4)
        } else if app.hasActiveSession {
            Capsule()
                .fill(.white.opacity(0.88))
                .frame(width: 8, height: 3.5)
                .shadow(color: .white.opacity(0.4), radius: 2)
        } else if app.isRunning {
            Circle()
                .fill(.white.opacity(0.5))
                .frame(width: 4, height: 4)
        } else {
            Color.clear
                .frame(width: 4, height: 4)
        }
    }

    @ViewBuilder
    private func appContextMenu(app: DockAppItem, currentSegment: DockSegment) -> some View {
        Button {
            store.activateOrLaunch(app: app)
        } label: {
            Label(app.isRunning ? "Switch to \(app.name)" : "Open \(app.name)", systemImage: "arrow.up.forward.app")
        }

        if app.isRunning {
            Button {
                store.hideApp(app)
            } label: {
                Label("Hide", systemImage: "eye.slash")
            }
        }

        Divider()

        Button {
            store.togglePin(bundleID: app.bundleIdentifier, inSegment: currentSegment.id)
        } label: {
            let isPinnedHere = currentSegment.pinnedBundleIDs.contains(app.bundleIdentifier)
            Label(isPinnedHere ? "Unpin from \(currentSegment.name)" : "Pin to \(currentSegment.name)", systemImage: isPinnedHere ? "pin.slash" : "pin")
        }

        Menu("Move to Segment") {
            ForEach(store.segments.filter(\.isEnabled)) { seg in
                Button {
                    store.assignApp(bundleID: app.bundleIdentifier, toSegment: seg.id)
                } label: {
                    Label(seg.name, systemImage: seg.symbolName)
                }
            }
        }

        Button {
            onCustomizeItem(app.bundleIdentifier, app.name, currentSegment.color)
        } label: {
            Label("Customize Icon & Label…", systemImage: "paintbrush")
        }

        Button {
            store.revealInFinder(app)
        } label: {
            Label("Show in Finder", systemImage: "folder")
        }

        if app.isRunning {
            Divider()
            Button(role: .destructive) {
                store.quitApp(app)
            } label: {
                Label("Quit \(app.name)", systemImage: "power")
            }
        }
    }

    // MARK: - Controls Pod (Minimize + Add + Configure)

    private var dockControlsPod: some View {
        let layout = isVertical ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 5))
        return layout {
            Button {
                store.toggleMinimized()
            } label: {
                Image(systemName: minimizeChevronSymbol)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 26, height: 24)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Minimize PrismDock to a compact button")

            if store.settings.showDockControls {
                Button {
                    onOpenConfigurator(nil, true)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 26, height: 24)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Add segment from suggestions or blank")

                Button {
                    onOpenConfigurator(nil, false)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 26, height: 24)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Configure PrismDock segments, space & styling")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 7)
        .styledSegmentSurface(
            codableColor: CodableColor(hex: 0x334155),
            phaseOffset: 2.3,
            tintOpacity: 0.20,
            backgroundMode: store.settings.backgroundMode,
            gradientSpeed: store.settings.gradientFlowSpeed * 0.7,
            animateGradients: store.settings.animateGradients,
            cornerRadius: 20,
            isDropTarget: false
        )
    }
}

// MARK: - Reusable Styled Segment Tag View

struct SegmentTagView: View {
    let name: String
    let symbolName: String
    let showSymbol: Bool
    let tintColor: Color
    let activeSessionCount: Int
    let totalAppCount: Int
    let isCollapsed: Bool
    let appearance: SegmentTagAppearance

    var body: some View {
        let formattedName = appearance.textCase.format(name)
        let fontSize = appearance.fontSize

        HStack(spacing: 5) {
            if showSymbol {
                Image(systemName: symbolName)
                    .font(.system(size: max(8.5, fontSize - 0.5), weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
            }

            Text(formattedName)
                .font(.system(
                    size: fontSize,
                    weight: appearance.fontWeight.swiftUIWeight,
                    design: appearance.fontDesign.swiftUIDesign
                ))
                .tracking(appearance.letterSpacing)
                .foregroundStyle(.white.opacity(0.96))
                .lineLimit(1)

            if appearance.showSessionCount && activeSessionCount > 0 {
                HStack(spacing: 3) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 4.5, height: 4.5)
                        .shadow(color: tintColor, radius: 3)
                    Text("\(activeSessionCount)")
                        .font(.system(size: max(8.5, fontSize - 1), weight: .bold, design: appearance.fontDesign.swiftUIDesign))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.white.opacity(0.20), in: Capsule())
            } else if isCollapsed {
                Text("\(totalAppCount)")
                    .font(.system(size: max(8.5, fontSize - 1), weight: .semibold, design: appearance.fontDesign.swiftUIDesign))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, appearance.style == .minimalText ? 3 : 8)
        .padding(.vertical, appearance.style == .minimalText ? 1 : 3)
        .background {
            tagBackground
        }
        .shadow(
            color: appearance.style == .minimalText ? .black.opacity(0.45) : .clear,
            radius: appearance.style == .minimalText ? 3 : 0,
            y: appearance.style == .minimalText ? 1 : 0
        )
    }

    @ViewBuilder
    private var tagBackground: some View {
        switch appearance.style {
        case .tintedCapsule:
            Capsule()
                .fill(tintColor.opacity(0.30))
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.24), lineWidth: 0.65)
                )
        case .frostedGlass:
            Capsule()
                .fill(.white.opacity(0.18))
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.32), lineWidth: 0.7)
                )
        case .minimalText:
            Color.clear
        case .outlinedPill:
            Capsule()
                .fill(.black.opacity(0.12))
                .overlay(
                    Capsule()
                        .strokeBorder(tintColor.opacity(0.85), lineWidth: 1.1)
                )
        case .solidAccent:
            Capsule()
                .fill(tintColor.opacity(0.88))
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.35), lineWidth: 0.75)
                )
        }
    }
}

extension View {
    func liquidGlassSegment(
        color: Color,
        tintOpacity: Double,
        appearance: GlassAppearance,
        cornerRadius: CGFloat,
        isDropTarget: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rawGlass: Glass = (appearance == .clear) ? .clear : .regular
        let baseGlass: Glass = rawGlass
            .tint(color.opacity(tintOpacity))
            .interactive(true)

        return self
            .background(
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                color.opacity(tintOpacity * 0.42),
                                color.opacity(tintOpacity * 0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .glassEffect(baseGlass, in: shape)
            .overlay(
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDropTarget ? 0.95 : 0.46),
                                color.opacity(isDropTarget ? 0.95 : 0.55),
                                .white.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isDropTarget ? 2.2 : 1.0
                    )
            )
            .shadow(color: color.opacity(isDropTarget ? 0.50 : 0.24), radius: isDropTarget ? 18 : 12, y: 5)
            .shadow(color: .black.opacity(0.24), radius: 14, y: 7)
    }
}
