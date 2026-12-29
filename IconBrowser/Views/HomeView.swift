import SwiftUI
import AppKit

/// Start screen: a large search field with live results, buttons to browse all logos or all
/// SF Symbols, and the logo sources.
struct HomeView: View {
    let catalog: IconCatalog
    let onOpen: (IconEntry) -> Void
    /// Switches the window to a scope, optionally with a search query.
    let onBrowse: (BrowseScope, String) -> Void
    /// Changes when ⌘F is pressed; puts the cursor back in the large search field.
    var searchFocusRequest = 0

    @State private var heroQuery = ""
    @State private var statusMessage: String?
    @State private var statusTimer: Timer?
    @State private var selectedID: IconEntry.ID?
    @State private var isKeyboardNavigating = false
    @State private var keyboardNavTimer: Timer?
    /// The source card under the pointer, highlighted to show it can be clicked.
    @State private var hoveredSource: IconSource?
    @FocusState private var isSearchFocused: Bool

    /// Search results use the same icon size as the overviews (their bottom bar's slider).
    @AppStorage(PreferenceKey.iconSize) private var iconSize = IconTileSize.standard

    private var isSearching: Bool {
        !heroQuery.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        GeometryReader { proxy in
            let searchResults = IconEntry.search(catalog.icons, query: heroQuery)
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 36) {
                        hero
                        if isSearching {
                            suggestions(searchResults, proxy: scrollProxy)
                        } else {
                            sources
                        }
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(40)
                    .frame(maxWidth: 820)
                    // Centred in the window; while searching the results start right under the field.
                    .frame(
                        maxWidth: .infinity,
                        minHeight: proxy.size.height,
                        alignment: isSearching ? .top : .center
                    )
                }
                // Keyboard navigation for search results (works even when search field has focus)
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.leftArrow) {
                    guard isSearching else { return .ignored }
                    moveSelection(by: -1, in: searchResults, columns: columnsCount(for: proxy.size.width), proxy: scrollProxy)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    guard isSearching else { return .ignored }
                    moveSelection(by: 1, in: searchResults, columns: columnsCount(for: proxy.size.width), proxy: scrollProxy)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard isSearching else { return .ignored }
                    moveSelection(by: -columnsCount(for: proxy.size.width), in: searchResults, columns: columnsCount(for: proxy.size.width), proxy: scrollProxy)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    guard isSearching else { return .ignored }
                    moveSelection(by: columnsCount(for: proxy.size.width), in: searchResults, columns: columnsCount(for: proxy.size.width), proxy: scrollProxy)
                    return .handled
                }
                .onKeyPress(.return) {
                    guard isSearching else { return .ignored }
                    openSelected(from: searchResults)
                    return .handled
                }
                .onKeyPress(characters: ["c"], phases: .down) { press in
                    guard press.modifiers == .command, isSearching else { return .ignored }
                    copySelected(from: searchResults)
                    return .handled
                }
            }
        }
        .navigationTitle(Text("Home", comment: "Sidebar item and window title for the start screen."))
        .onAppear { isSearchFocused = true }
        .onChange(of: searchFocusRequest) { _, _ in isSearchFocused = true }
        // Announce status messages to VoiceOver when they appear, and clear after 3 seconds.
        .onChange(of: statusMessage) { _, newMessage in
            if let newMessage {
                announceToVoiceOver(newMessage)
                // Clear status message after 3 seconds
                statusTimer?.invalidate()
                statusTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
                    statusMessage = nil
                }
            }
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 14) {
            // The app's own icon (from IconBrowser.icon), the same image macOS shows in the Dock.
            // Note: in Xcode Previews this shows the preview host's icon instead.
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)

            Text("Find the right icon", comment: "Large headline on the start screen.")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)

            subtitle
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            searchField
                .padding(.top, 8)

            if !isSearching {
                HStack(spacing: 12) {
                    Button {
                        onBrowse(.all, "")
                    } label: {
                        Label {
                            Text("Browse All Icons", comment: "Prominent button on the start screen that opens the full icon list.")
                        } icon: {
                            Image(systemName: "square.grid.2x2")
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        onBrowse(.source(.sfSymbols), "")
                    } label: {
                        Label {
                            Text("Browse All SF Symbols", comment: "Button on the start screen that opens the list of all SF Symbols.")
                        } icon: {
                            SourceLogo(source: .sfSymbols)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(catalog.count(for: .sfSymbols) == 0)
                }
                .controlSize(.large)
                .disabled(catalog.isLoading)
                .padding(.top, 4)
            }
        }
    }

    private var subtitle: Text {
        if catalog.isLoading {
            return Text("Loading icons and logos…", comment: "Subtitle on the start screen while the icon catalogs are downloading.")
        }
        // The online logo collections; SF Symbols come from macOS itself and are counted apart.
        let sourceCount = IconSource.allCases.filter { $0.isLogoCollection && catalog.count(for: $0) > 0 }.count
        let symbolCount = catalog.count(for: .sfSymbols)
        guard symbolCount > 0 else {
            return Text(
                "\(catalog.logoCount.formatted()) icons and logos from \(sourceCount) online sources.",
                comment: "Subtitle on the start screen when SF Symbols aren't available. The first variable is the formatted number of logos, the second the number of online sources."
            )
        }
        return Text(
            "\(catalog.logoCount.formatted()) icons and logos from \(sourceCount) online sources, plus \(symbolCount.formatted()) SF Symbols available on this Mac.",
            comment: "Subtitle on the start screen. The first variable is the formatted number of logos, the second the number of online sources, the third the number of SF Symbols this Mac's macOS version has."
        )
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(text: $heroQuery) {
                Text("Search by name, alias, or category", comment: "Placeholder of the large search field on the start screen.")
            }
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isSearchFocused)
                .onSubmit(showAllResults)
            if !heroQuery.isEmpty {
                Button {
                    heroQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear Search", comment: "Accessibility label of the button that clears the start screen search field."))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor))
        )
        .frame(maxWidth: 560)
    }

    private func showAllResults() {
        guard isSearching else { return }
        onBrowse(.all, heroQuery)
        heroQuery = ""
    }

    // MARK: - Live suggestions

    @ViewBuilder
    private func suggestions(_ matches: [IconEntry], proxy: ScrollViewProxy) -> some View {
        if catalog.isLoading {
            ProgressView {
                Text("Loading icons…", comment: "Progress message while the icon catalogs are downloading.")
            }
        } else if matches.isEmpty {
            ContentUnavailableView.search(text: heroQuery)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Results (\(matches.count.formatted()))", comment: "Header above the live search results on the start screen. The variable is the formatted number of results.")
                    .font(.headline)
                grid(matches)
            }
        }
    }

    // MARK: - Sources

    private var sources: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sources", comment: "Sidebar section header listing the icon sources.")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                // The logo collections; SF Symbols has its own button above.
                ForEach(IconSource.allCases.filter(\.isLogoCollection)) { source in
                    Button {
                        onBrowse(.source(source), "")
                    } label: {
                        SourceCard(
                            source: source,
                            count: catalog.count(for: source),
                            isLoading: catalog.isLoading,
                            failed: catalog.sourceErrors[source] != nil,
                            isHighlighted: hoveredSource == source && !catalog.isLoading
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(catalog.isLoading)
                    // The link sits on top of the card instead of inside its label, so it is a
                    // separate control and stays usable while the catalogs are loading.
                    .overlay(alignment: .topTrailing) {
                        SourceWebsiteLink(source: source)
                            .padding(8)
                    }
                    .contextMenu {
                        SourceLinksMenu(source: source)
                    }
                    // Tracked here rather than inside the card so the highlight stays on while
                    // the pointer is over the website button in the corner.
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.15)) {
                            if hovering {
                                hoveredSource = source
                            } else if hoveredSource == source {
                                hoveredSource = nil
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Icon grids

    private func grid(_ icons: [IconEntry]) -> some View {
        LazyVGrid(columns: IconTileSize.columns(for: iconSize), spacing: 16) {
            ForEach(icons) { icon in
                IconButton(
                    icon: icon,
                    isSelected: icon.id == selectedID,
                    onSelect: {
                        // Ignore hover events during keyboard navigation
                        guard !isKeyboardNavigating else { return }
                        selectedID = icon.id
                    },
                    onOpen: { onOpen(icon) },
                    onStatus: { statusMessage = $0 }
                )
                .id(icon.id)
            }
        }
        .environment(\.iconTileSize, iconSize)
    }

    /// Posts an accessibility announcement so VoiceOver reads the status message.
    private func announceToVoiceOver(_ message: String) {
        NSAccessibility.post(
            element: NSApp.mainWindow as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high]
        )
    }

    /// Calculate number of columns in the grid based on available width.
    private func columnsCount(for width: CGFloat) -> Int {
        let tileWidth = IconTileSize.tileWidth(for: iconSize)
        let spacing: CGFloat = 16
        let padding: CGFloat = 80 // .padding(40) on both sides
        let availableWidth = width - padding
        return max(1, Int((availableWidth + spacing) / (tileWidth + spacing)))
    }

    /// Move selection by offset in the given icon list.
    private func moveSelection(by offset: Int, in icons: [IconEntry], columns: Int, proxy: ScrollViewProxy) {
        guard !icons.isEmpty else { return }

        // Enable keyboard navigation mode (disables hover for 500ms)
        isKeyboardNavigating = true
        keyboardNavTimer?.invalidate()
        keyboardNavTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            isKeyboardNavigating = false
        }

        // If nothing selected, select first item
        guard let currentIndex = icons.firstIndex(where: { $0.id == selectedID }) else {
            selectedID = icons.first?.id
            if let id = selectedID {
                proxy.scrollTo(id, anchor: .center)
            }
            return
        }

        let newIndex = currentIndex + offset

        // Clamp to valid range
        if newIndex >= 0 && newIndex < icons.count {
            selectedID = icons[newIndex].id
            proxy.scrollTo(icons[newIndex].id, anchor: .center)
        }
    }

    /// Open detail view for selected icon, or first result if none selected.
    private func openSelected(from icons: [IconEntry]) {
        guard !icons.isEmpty else { return }

        // Try to open the selected icon
        if let icon = icons.first(where: { $0.id == selectedID }) {
            onOpen(icon)
            return
        }

        // No selection: open first result
        if let firstIcon = icons.first {
            onOpen(firstIcon)
        }
    }

    /// Copy the selected icon (same as double-click behavior).
    private func copySelected(from icons: [IconEntry]) {
        guard let icon = icons.first(where: { $0.id == selectedID }) else { return }

        if icon.isSystemSymbol {
            // SF Symbol: copy name + image
            let symbolStyle = SymbolPreviewStyle.standard // Use default style
            let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle)
            statusMessage = String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after Cmd+C on SF Symbol. The variable is PNG or SVG.")
        } else {
            // Logo: copy image + link
            let darkMode = NSApp.effectiveAppearance.name == .darkAqua
            let tone = icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
            if let asset = icon.asset(label: icon.defaultVariantLabel(darkMode: darkMode, standardTone: tone), preferring: .svg) {
                Task {
                    do {
                        try await IconExport.copyToPasteboard(asset)
                        let format = asset.format.rawValue.uppercased()
                        statusMessage = String(localized: "Image and link copied (\(format))", comment: "Confirmation after Cmd+C on icon. The variable is the format (SVG, PNG, or WEBP).")
                    } catch {
                        statusMessage = String(localized: "Copy failed: \(error.localizedDescription)", comment: "Error after copying icon failed. The variable is the system error message.")
                    }
                }
            }
        }
    }
}

/// Small "open externally" button in the corner of a source card that opens the collection's website.
/// It stays quiet (secondary colour) until the pointer hovers over it, then lights up in the accent colour.
private struct SourceWebsiteLink: View {
    let source: IconSource

    @State private var isHovered = false

    var body: some View {
        if let url = source.websiteURL {
            Link(destination: url) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.body)
                    .foregroundStyle(isHovered ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
            }
            // The hand cursor appears only here, not on the card, so it's clear that this
            // button leaves the app while the rest of the card opens the icons.
            .modifier(LinkPointerStyle())
            .help(Text("Open \(Self.displayAddress(of: url)) in your browser", comment: "Tooltip of the button on a source card that opens the source's website. The variable is the web address without https://, for example dashboardicons.com."))
            .accessibilityLabel(Text("Open the \(source.label) website", comment: "Accessibility label of the button on a source card that opens its website. The variable is the brand name of the source, for example Simple Icons."))
        }
    }

    /// "https://selfh.st/icons" → "selfh.st/icons".
    static func displayAddress(of url: URL) -> String {
        let host = url.host(percentEncoded: false) ?? url.absoluteString
        let path = url.path(percentEncoded: false)
        return path == "/" ? host : host + path
    }
}

/// Shows the pointing-hand cursor over a web link. `pointerStyle` needs macOS 15; on macOS 14
/// the regular arrow is kept and the hover colour alone signals the link.
private struct LinkPointerStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.pointerStyle(.link)
        } else {
            content
        }
    }
}

/// Right-click menu of a source (start screen card or sidebar) with its website and GitHub repository.
struct SourceLinksMenu: View {
    let source: IconSource

    var body: some View {
        if let url = source.websiteURL {
            Link(destination: url) {
                Label {
                    Text("Open Website", comment: "Context menu item on a source card that opens the source's website.")
                } icon: {
                    Image(systemName: "globe")
                }
            }
        }
        if let url = source.repositoryURL {
            Link(destination: url) {
                Label {
                    Text("View on GitHub", comment: "Context menu item on a source card that opens the source's GitHub repository.")
                } icon: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                }
            }
        }
    }
}

private struct SourceCard: View {
    let source: IconSource
    let count: Int
    let isLoading: Bool
    let failed: Bool
    /// The pointer is over the card: the background gets a little stronger.
    var isHighlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SourceLogo(source: source, size: 24)
                .foregroundStyle(.tint)
            Text(source.label)
                .font(.headline)
            Text(source.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            status
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(isHighlighted ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var status: some View {
        if isLoading {
            Text("Loading…", comment: "Status on a source card while that source is downloading.")
        } else if failed {
            Label {
                Text("Unavailable", comment: "Status on a source card when that source failed to load.")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .symbolRenderingMode(.multicolor)
        } else {
            Text(
                "\(count.formatted()) icons \(count)",
                comment: "Number of icons. The first variable is the formatted count and is the only one displayed; the second is the same count as a number, used only to select the plural form."
            )
        }
    }
}
