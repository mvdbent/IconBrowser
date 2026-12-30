import SwiftUI
import AppKit

/// The app-wide appearance chosen with the toolbar button; remembered between launches.
enum AppAppearance: String {
    case system, light, dark

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    /// Clicking the toolbar button cycles System → Dark → Light → System,
    /// like the three-state repeat button in Music.
    var next: AppAppearance {
        switch self {
        case .system: return .dark
        case .dark: return .light
        case .light: return .system
        }
    }

    /// The icon shows the current mode (not the one you switch to). "System" uses a custom
    /// symbol from the asset catalog (`appearance.system.symbolset`); it scales and tints
    /// like the SF Symbols used for the other two.
    var icon: Image {
        switch self {
        case .system: return Image("appearance.system")
        case .dark: return Image(systemName: "moon")
        case .light: return Image(systemName: "sun.max")
        }
    }

    var name: LocalizedStringResource {
        switch self {
        case .system: return LocalizedStringResource("Use System Setting", comment: "Appearance option: follow the light or dark mode set in macOS.")
        case .dark: return LocalizedStringResource("Dark Mode", comment: "Appearance option: always use dark mode.")
        case .light: return LocalizedStringResource("Light Mode", comment: "Appearance option: always use light mode.")
        }
    }

    /// Tooltip: the current mode and what a click does, so the next state isn't a guess.
    var help: LocalizedStringResource {
        switch self {
        case .system: return LocalizedStringResource("Appearance follows the system. Click for Dark Mode.", comment: "Tooltip of the appearance toolbar button while it follows the macOS setting.")
        case .dark: return LocalizedStringResource("Dark Mode. Click for Light Mode.", comment: "Tooltip of the appearance toolbar button while dark mode is forced.")
        case .light: return LocalizedStringResource("Light Mode. Click to follow the system again.", comment: "Tooltip of the appearance toolbar button while light mode is forced.")
        }
    }
}

/// The "Search Icons" command (⌘F), published by the focused main window.
struct FindIconsAction {
    let perform: () -> Void
    func callAsFunction() { perform() }
}

extension FocusedValues {
    @Entry var findIcons: FindIconsAction?
}

/// Edit → Search Icons (⌘F). Disabled when no main window is in front.
struct FindIconsCommand: View {
    @FocusedValue(\.findIcons) private var findIcons

    var body: some View {
        Button {
            findIcons?()
        } label: {
            Text("Search Icons", comment: "Edit menu item (⌘F) that puts the cursor in the search field.")
        }
        .keyboardShortcut("f", modifiers: .command)
        .disabled(findIcons == nil)
    }
}

struct ContentView: View {
    /// Shared with the quick search panel; owned and loaded by `AppDelegate`.
    let catalog: IconCatalog
    /// Requests from the quick search panel's "Open Icon Browser".
    let router: MainWindowRouter
    @State private var scope: BrowseScope? = .home
    @State private var query = ""
    /// Whether the toolbar search field is active; set to `true` to put the cursor in it (⌘F).
    @State private var isSearchPresented = false
    /// Bumped by ⌘F on the Home screen, which then focuses its large search field.
    @State private var homeSearchFocusRequest = 0
    @State private var selected: IconEntry?
    /// Back/forward history of the scopes shown in the window, like Finder or Music.
    @State private var backStack: [BrowseScope] = []
    @State private var forwardStack: [BrowseScope] = []
    /// Set while a back/forward step changes `scope`, so that change isn't recorded as new history.
    @State private var isNavigatingHistory = false
    @AppStorage("appearance") private var appearance: AppAppearance = .system
    /// Source preferences for observing changes across windows
    @Environment(SourcePreferences.self) private var sourcePreferences
    /// Incremented when sources change to force sidebar refresh
    @State private var sidebarRefreshTrigger = 0
    /// How SF Symbols are drawn by default (Settings → SF Symbols).
    @AppStorage(PreferenceKey.symbolStyle) private var defaultSymbolStyle = SymbolPreviewStyle.standard
    /// The toolbar rendering button's style for the SF Symbols in the grid, until reset.
    @State private var gridSymbolStyle: SymbolPreviewStyle?
    /// The toolbar rendering button's variant for icons in the grid, until reset.
    @State private var gridLogoStyle: LogoPreviewStyle?
    @State private var isSymbolStylePresented = false
    /// Active variant filters in the grid (multi-select).
    @State private var activeVariantFilters: Set<VariantFilter> = []
    /// Active source filters in the "All Icons" grid (multi-select).
    @State private var activeSourceFilters: Set<IconSource> = []
    /// Logo variant and format, set in Settings → Rendering.
    @AppStorage(PreferenceKey.logoVariant) private var defaultLogoVariant = LogoVariantChoice.automatic
    @AppStorage(PreferenceKey.logoFormat) private var defaultLogoFormat = IconFormat.svg
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                // The minimum width belongs to the content, not the window: with the sidebar
                // hidden the window can shrink to 870 pt; showing the sidebar adds its width
                // on top, and macOS widens the window if it's too narrow for both.
                // 870pt ensures 4 source cards fit per row on the Home view.
                .frame(minWidth: 870)
        }
        // 720pt ensures 2 rows of source cards (8 total) are visible on the Home view.
        .frame(minHeight: 720)
        // ⌘F (Edit → Search Icons) puts the cursor in the search field of the current screen.
        .focusedSceneValue(\.findIcons, FindIconsAction(perform: findIcons))
        // "Open Icon Browser" in the quick search panel: continue its search here, or go Home.
        // `initial` also handles a request that arrived before this window existed.
        .onChange(of: router.pendingRequest, initial: true) { _, request in
            guard let request else { return }
            router.pendingRequest = nil
            if request.query.isEmpty {
                scope = .home
            } else {
                scope = .all
                query = request.query
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                historyButtons
            }
            ToolbarItemGroup {
                // Filter button: only shown for views with filterable variants
                if shouldShowFilterButton {
                    filterButton
                }
                // In "All Icons": combined rendering controls for both icons and SF Symbols
                if scope == .all {
                    renderingButton
                }
                // In sources with Light/Dark variants: only variant control
                else if hasVariantControl {
                    logoVariantButton
                }
                // In pure SF Symbols views: only symbol rendering controls
                else if isSymbolScope {
                    symbolStyleButton
                }
                appearanceButton
            }
        }
        // Set the appearance on NSApp rather than with preferredColorScheme: that applies it to
        // every window and sheet, and switching back to "system" works reliably on macOS.
        .onChange(of: appearance, initial: true) { _, newValue in
            NSApp.appearance = newValue.nsAppearance
        }
        // Typing in the toolbar search on the start screen jumps to the full results.
        .onChange(of: query) { _, newValue in
            if (scope == .home || scope == nil), !newValue.isEmpty {
                scope = .all
            }
        }
        .onChange(of: scope) { oldValue, newValue in
            if newValue == .home {
                query = ""
            }
            // Reset source filters when leaving "All Icons"
            if newValue != .all && !activeSourceFilters.isEmpty {
                activeSourceFilters.removeAll()
            }
            // Reset filters that are not relevant for the new scope
            let irrelevantFilters = activeVariantFilters.filter { !availableFilters.contains($0) }
            if !irrelevantFilters.isEmpty {
                activeVariantFilters.subtract(irrelevantFilters)
            }
            recordHistory(from: oldValue, to: newValue)
        }
        .sheet(item: $selected) { icon in
            IconDetailView(icon: icon, systemColorScheme: colorScheme)
                // The sheet starts in the grid's style.
                .environment(\.symbolPreviewStyle, currentSymbolStyle)
                .environment(\.logoPreviewStyle, currentLogoStyle)
        }
        // Reload catalog when enabled sources change
        .onChange(of: sourcePreferences.enabledSources) { _, _ in
            // Only reload if not already loading
            guard !catalog.isLoading else { return }
            Task {
                await catalog.load()
            }
        }
        // Listen for cross-window preference changes
        .onReceive(NotificationCenter.default.publisher(for: .sourcePreferencesDidChange)) { _ in
            // Use DispatchQueue to completely defer UI updates and avoid layout recursion
            DispatchQueue.main.async {
                // Force sidebar refresh
                sidebarRefreshTrigger += 1
                // Force reload when preferences change in Settings window
                guard !catalog.isLoading else { return }
                Task {
                    await catalog.load()
                }
            }
        }
    }

    // MARK: - History

    /// Back and forward buttons, so you can return without the sidebar (it may be hidden).
    @ViewBuilder
    private var historyButtons: some View {
        Button(action: goBack) {
            Label {
                Text("Back", comment: "Toolbar button that returns to the previously shown screen.")
            } icon: {
                Image(systemName: "chevron.backward")
            }
        }
        .keyboardShortcut("[", modifiers: .command)
        .disabled(backStack.isEmpty)
        .help(Text("Show the previous screen", comment: "Tooltip of the Back toolbar button."))

        Button(action: goForward) {
            Label {
                Text("Forward", comment: "Toolbar button that goes forward again after going back.")
            } icon: {
                Image(systemName: "chevron.forward")
            }
        }
        .keyboardShortcut("]", modifiers: .command)
        .disabled(forwardStack.isEmpty)
        .help(Text("Show the next screen", comment: "Tooltip of the Forward toolbar button."))
    }

    /// Every scope change made by the user (sidebar, source card, search) becomes a back step
    /// and clears the forward history, like in a web browser.
    private func recordHistory(from oldValue: BrowseScope?, to newValue: BrowseScope?) {
        if isNavigatingHistory {
            isNavigatingHistory = false
            return
        }
        let from = oldValue ?? .home
        let to = newValue ?? .home
        guard from != to else { return }
        backStack.append(from)
        forwardStack.removeAll()
    }

    private func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(scope ?? .home)
        show(previous)
    }

    private func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(scope ?? .home)
        show(next)
    }

    private func show(_ target: BrowseScope) {
        // Only flag the change when there is one; otherwise onChange never fires and the
        // flag would swallow the next real navigation.
        guard target != (scope ?? .home) else { return }
        isNavigatingHistory = true
        scope = target
    }

    // MARK: - SF Symbols style

    /// Scopes that contain SF Symbols: "All Icons", "SF Symbols", or SF Symbol categories.
    private var isSymbolScope: Bool {
        switch scope ?? .home {
        case .all, .source(.sfSymbols), .symbolCategory: return true
        default: return false
        }
    }

    /// Sources with variant controls: Dashboard Icons, selfh.st, LobeHub (Light/Dark), Devicons (Icon/Wordmark).
    private var hasVariantControl: Bool {
        switch scope {
        case .source(.native), .source(.selfhst), .source(.lobehub), .source(.devicons): return true
        default: return false
        }
    }

    /// Whether to show the filter button in the toolbar (only if there are variants to filter on).
    private var shouldShowFilterButton: Bool {
        guard let scope = scope else { return false }
        switch scope {
        case .home: return false
        case .source(.simpleIcons), .source(.sfSymbols), .source(.appCatalog): return false
        default: return true
        }
    }

    /// Available variant filters for the current scope.
    private var availableFilters: [VariantFilter] {
        guard let scope = scope else { return [.all] }

        switch scope {
        case .all:
            // All filters available in "All Icons"
            return VariantFilter.allCases
        case .source(let source):
            // Context-aware filters per source
            return VariantFilter.allCases.filter { filter in
                guard let relevantSources = filter.relevantSources else { return true }
                return relevantSources.contains(source)
            }
        case .category, .symbolCategory, .home:
            return [.all]
        }
    }

    /// The style symbols are drawn in here: the grid's own style in the SF Symbols overviews,
    /// otherwise (search results, Home) the default from Settings.
    private var currentSymbolStyle: SymbolPreviewStyle {
        isSymbolScope ? (gridSymbolStyle ?? defaultSymbolStyle) : defaultSymbolStyle
    }

    /// Logo variant and format everywhere, from Settings → Rendering.
    private var defaultLogoStyle: LogoPreviewStyle {
        LogoPreviewStyle(variant: defaultLogoVariant, format: defaultLogoFormat)
    }

    /// The style logos are shown in: the grid's own style in views with variant controls, otherwise Settings.
    private var currentLogoStyle: LogoPreviewStyle {
        (scope == .all || hasVariantControl) ? (gridLogoStyle ?? defaultLogoStyle) : defaultLogoStyle
    }

    /// Preferred color scheme based on the selected logo variant.
    /// Light variant (white logos) → dark mode for better visibility
    /// Dark variant (black logos) → light mode for better visibility
    /// Other variants → use current appearance/system setting
    private var preferredColorSchemeForVariant: ColorScheme? {
        let style = currentLogoStyle
        switch style.variant {
        case .light:
            // Light variant = white logo, needs dark background
            return .dark
        case .dark:
            // Dark variant = black logo, needs light background
            return .light
        default:
            // Automatic, Standard, Icon, or Wordmark → use explicit color scheme from appearance setting
            // This ensures proper transition when resetting from Light/Dark variant
            switch appearance {
            case .system:
                // Follow system setting - use current environment color scheme
                return colorScheme
            case .light:
                return .light
            case .dark:
                return .dark
            }
        }
    }

    /// Available variant choices for the current scope, filtered by relevance.
    private var availableVariantChoices: [LogoVariantChoice] {
        guard let scope = scope else { return LogoVariantChoice.allCases }

        switch scope {
        case .all:
            // All choices available in "All Icons"
            return LogoVariantChoice.allCases
        case .source(let source):
            // Context-aware: only show relevant variants for this source
            return LogoVariantChoice.allCases.filter { choice in
                guard let relevantSources = choice.relevantSources else { return true }
                return relevantSources.contains(source)
            }
        default:
            // For categories and other views, show all
            return LogoVariantChoice.allCases
        }
    }

    /// Maps category keys to their UI group. Categories in the same group are merged in the sidebar.
    /// Filter button for filtering icons by available variants and sources.
    private var filterButton: some View {
        Menu {
            Toggle(isOn: Binding(
                get: { activeVariantFilters.isEmpty && activeSourceFilters.isEmpty },
                set: { if $0 {
                    activeVariantFilters.removeAll()
                    activeSourceFilters.removeAll()
                } }
            )) {
                Text("Show All", comment: "Filter menu option to show all icons without filtering")
            }

            Divider()

            // Variants section - first
            Section {
                ForEach(availableFilters.filter { $0 != .all }) { filter in
                    Toggle(isOn: Binding(
                        get: { activeVariantFilters.contains(filter) },
                        set: { isOn in
                            if isOn {
                                activeVariantFilters.insert(filter)
                            } else {
                                activeVariantFilters.remove(filter)
                            }
                        }
                    )) {
                        filter.label
                    }
                }
            } header: {
                Text("Variants", comment: "Section header for variant filters in the filter menu")
            }

            // Icon Collections section (only for "All Icons")
            if case .all = scope {
                let enabledLogoSources = sourcePreferences.enabledSources.filter { $0.isLogoCollection }
                if !enabledLogoSources.isEmpty {
                    Section {
                        ForEach(Array(enabledLogoSources).sorted(by: { $0.label < $1.label })) { source in
                            Toggle(isOn: Binding(
                                get: {
                                    // Only show checkmark if actively filtering
                                    !activeSourceFilters.isEmpty && activeSourceFilters.contains(source)
                                },
                                set: { isOn in
                                    if isOn {
                                        // Add this source to active filters
                                        activeSourceFilters.insert(source)
                                    } else {
                                        // Remove this source from active filters
                                        activeSourceFilters.remove(source)
                                    }
                                }
                            )) {
                                Text(source.label)
                            }
                        }
                    } header: {
                        Text("Icon Collections", comment: "Section header for icon collection filters in the filter menu")
                    }
                }

                // System Symbols section
                if sourcePreferences.enabledSources.contains(.sfSymbols) {
                    Section {
                        Toggle(isOn: Binding(
                            get: {
                                // Only show checkmark if actively filtering
                                !activeSourceFilters.isEmpty && activeSourceFilters.contains(.sfSymbols)
                            },
                            set: { isOn in
                                if isOn {
                                    activeSourceFilters.insert(.sfSymbols)
                                } else {
                                    activeSourceFilters.remove(.sfSymbols)
                                }
                            }
                        )) {
                            Text(IconSource.sfSymbols.label)
                        }
                    } header: {
                        Text("System Symbols", comment: "Section header for SF Symbols filter in the filter menu")
                    }
                }
            }
        } label: {
            Label {
                Text("Filter", comment: "Label of the toolbar button that opens variant filtering options.")
            } icon: {
                Image(systemName: "arrow.up.arrow.down")
            }
        }
        .menuStyle(.borderlessButton)
        .controlSize(.large)
        .frame(minWidth: 50)
        .help(Text("Filter icons by sources and variants", comment: "Tooltip of the toolbar filter button."))
    }

    /// Combined rendering controls for both icons and SF Symbols in "All Icons" view.
    private var renderingButton: some View {
        Button {
            isSymbolStylePresented.toggle()
        } label: {
            Label {
                Text("Rendering", comment: "Label of the toolbar button that opens rendering controls for icons and SF Symbols.")
            } icon: {
                Image(systemName: "paintpalette")
            }
        }
        .help(Text("Rendering options for icons and SF Symbols", comment: "Tooltip of the toolbar rendering button."))
        .popover(isPresented: $isSymbolStylePresented, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                // Icons section: only Variant (no Format)
                Form {
                    Section {
                        Picker(selection: Binding(
                            get: { (gridLogoStyle ?? defaultLogoStyle).variant },
                            set: { newVariant in
                                let currentFormat = (gridLogoStyle ?? defaultLogoStyle).format
                                gridLogoStyle = LogoPreviewStyle(variant: newVariant, format: currentFormat)
                            }
                        )) {
                            ForEach(availableVariantChoices) { choice in
                                choice.label.tag(choice)
                            }
                        } label: {
                            Label {
                                Text("Variant", comment: "Label of the picker that chooses the icon variant.")
                            } icon: {
                                Image(systemName: "circle.lefthalf.filled")
                            }
                        }
                    } header: {
                        Text("Icons", comment: "Header for icon rendering section.")
                            .font(.headline)
                    }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .scrollContentBackground(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

                Divider()
                    .padding(.vertical, 8)

                // SF Symbols section
                Form {
                    SymbolStyleSections(style: Binding(
                        get: { gridSymbolStyle ?? defaultSymbolStyle },
                        set: { gridSymbolStyle = $0 }
                    )) {
                        Text("SF Symbols", comment: "Header for SF Symbols rendering section.")
                            .font(.headline)
                    }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .scrollContentBackground(.hidden)
                .fixedSize(horizontal: false, vertical: true)

                // Reset button if any overrides are active
                if (gridLogoStyle != nil && gridLogoStyle != defaultLogoStyle) ||
                   (gridSymbolStyle != nil && gridSymbolStyle != defaultSymbolStyle) {
                    Button {
                        self.gridLogoStyle = nil
                        self.gridSymbolStyle = nil
                    } label: {
                        Text("Reset", comment: "Button that resets all rendering options to defaults.")
                    }
                    .padding(.bottom, 14)
                }
            }
            .frame(width: 380)
            .controlSize(.small)
        }
    }

    /// Variant control for sources with variants (Dashboard Icons, selfh.st, LobeHub: Light/Dark; Devicons: Icon/Wordmark).
    private var logoVariantButton: some View {
        Button {
            isSymbolStylePresented.toggle()
        } label: {
            Label {
                Text("Rendering", comment: "Label of the toolbar button that sets the variant of icons.")
            } icon: {
                Image(systemName: "paintpalette")
            }
        }
        .help(Text("Variant of the icons", comment: "Tooltip of the toolbar button that sets icon variant."))
        .popover(isPresented: $isSymbolStylePresented, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                Form {
                    Section {
                        Picker(selection: Binding(
                            get: { (gridLogoStyle ?? defaultLogoStyle).variant },
                            set: { newVariant in
                                let currentFormat = (gridLogoStyle ?? defaultLogoStyle).format
                                gridLogoStyle = LogoPreviewStyle(variant: newVariant, format: currentFormat)
                            }
                        )) {
                            ForEach(availableVariantChoices) { choice in
                                choice.label.tag(choice)
                            }
                        } label: {
                            Label {
                                Text("Variant", comment: "Label of the picker that chooses the icon variant.")
                            } icon: {
                                Image(systemName: "circle.lefthalf.filled")
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .scrollContentBackground(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

                if let gridLogoStyle, gridLogoStyle.variant != defaultLogoStyle.variant {
                    Button {
                        self.gridLogoStyle = nil
                    } label: {
                        Text("Reset", comment: "Button that resets variant to default.")
                    }
                    .padding(.bottom, 14)
                }
            }
            .frame(width: 280)
            .controlSize(.small)
        }
    }

    /// Rendering mode, weight and colours for SF Symbols only (used in pure SF Symbols views).
    private var symbolStyleButton: some View {
        Button {
            isSymbolStylePresented.toggle()
        } label: {
            Label {
                Text("Rendering", comment: "Label of the toolbar button that sets the rendering mode, weight and colours of SF Symbols.")
            } icon: {
                Image(systemName: "paintpalette")
            }
        }
        .help(Text("Rendering mode, weight and colours of the SF Symbols", comment: "Tooltip of the toolbar button that styles all SF Symbols in the grid."))
        .popover(isPresented: $isSymbolStylePresented, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                SymbolStyleForm(style: Binding(
                    get: { gridSymbolStyle ?? defaultSymbolStyle },
                    set: { gridSymbolStyle = $0 }
                ))
                if let gridSymbolStyle, gridSymbolStyle != defaultSymbolStyle {
                    Button {
                        self.gridSymbolStyle = nil
                    } label: {
                        Text("Reset", comment: "Button in the SF Symbols style popover that restores the default rendering mode, weight and colours.")
                    }
                    .padding(.bottom, 14)
                }
            }
            .frame(width: 380)
            .controlSize(.small)
        }
    }

    // MARK: - Appearance

    /// One button that shows the current mode and cycles System → Dark → Light on each click.
    /// Right-click (or Control-click) gives a menu to pick a mode directly.
    private var appearanceButton: some View {
        Button {
            appearance = appearance.next
        } label: {
            Label {
                Text("Appearance", comment: "Label of the light/dark appearance toolbar button.")
            } icon: {
                appearance.icon
            }
        }
        .accessibilityValue(Text(appearance.name))
        .help(Text(appearance.help))
        .contextMenu {
            Picker(selection: $appearance) {
                // "Light Mode"/"Dark Mode" rather than "Light"/"Dark": those keys are the icon
                // variant names, which are deliberately left untranslated.
                ForEach([AppAppearance.system, .dark, .light], id: \.self) { option in
                    Label {
                        Text(option.name)
                    } icon: {
                        option.icon
                    }
                    .tag(option)
                }
            } label: {
                Text("Appearance", comment: "Label of the light/dark appearance toolbar button.")
            }
            .pickerStyle(.inline)
        }
        // A menu built from SwiftUI isn't always refreshed when only its checkmark changes;
        // a new identity per choice makes sure the right option is ticked.
        .id(appearance)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $scope) {
            Label {
                Text("Home", comment: "Sidebar item and window title for the start screen.")
            } icon: {
                Image(systemName: "house")
            }
            .tag(BrowseScope.home)

            Label {
                Text("All Icons", comment: "Sidebar item and window title showing every icon.")
            } icon: {
                Image(systemName: "square.grid.3x3")
            }
            .badge(catalog.icons.count)
            .tag(BrowseScope.all)

            // Icon Collections section - only show if there are enabled logo sources
            let enabledLogoSources = IconSource.allCases.filter { sourcePreferences.enabledSources.contains($0) && $0.isLogoCollection }
            if !enabledLogoSources.isEmpty {
                Section {
                    ForEach(enabledLogoSources.sorted(by: { $0.label < $1.label })) { source in
                        Label {
                            Text(source.label)
                        } icon: {
                            SourceLogo(source: source)
                        }
                            .badge(catalog.count(for: source))
                            .tag(BrowseScope.source(source))
                            .contextMenu { SourceLinksMenu(source: source) }
                    }
                } header: {
                    Text("Icon Collections", comment: "Sidebar section header for icon collection sources.")
                }
            }

            // System Symbols section - only show if SF Symbols is enabled
            if sourcePreferences.enabledSources.contains(.sfSymbols) {
                Section {
                    Label {
                        Text(IconSource.sfSymbols.label)
                    } icon: {
                        SourceLogo(source: .sfSymbols)
                    }
                        .badge(catalog.count(for: .sfSymbols))
                        .tag(BrowseScope.source(.sfSymbols))
                        .contextMenu { SourceLinksMenu(source: .sfSymbols) }
                } header: {
                    Text("System Symbols", comment: "Sidebar section header for SF Symbols.")
                }
            }
        }
        .id(sidebarRefreshTrigger)
        .navigationSplitViewColumnWidth(min: 190, ideal: 230)
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        let currentScope = scope ?? .home
        if !catalog.isLoading && catalog.icons.isEmpty {
            loadFailed
        } else if currentScope == .home {
            HomeView(
                catalog: catalog,
                onOpen: { selected = $0 },
                onBrowse: { newScope, newQuery in
                    scope = newScope
                    query = newQuery
                },
                searchFocusRequest: homeSearchFocusRequest
            )
            .environment(\.symbolPreviewStyle, defaultSymbolStyle)
            .environment(\.logoPreviewStyle, defaultLogoStyle)
        } else if catalog.isLoading {
            ProgressView {
                Text("Loading icons…", comment: "Progress message while the icon catalogs are downloading.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            BrowseView(
                icons: IconEntry.search(icons(in: currentScope, searching: !query.trimmingCharacters(in: .whitespaces).isEmpty), query: query),
                query: query,
                hasSourceErrors: !catalog.sourceErrors.isEmpty,
                onOpen: { selected = $0 }
            )
            .environment(\.symbolPreviewStyle, currentSymbolStyle)
            .environment(\.logoPreviewStyle, currentLogoStyle)
            // Override color scheme based on selected variant for better logo visibility
            .preferredColorScheme(preferredColorSchemeForVariant)
            // Only the icon lists get the toolbar search field: Home has its own large one.
            .searchable(
                text: $query,
                isPresented: $isSearchPresented,
                placement: .toolbar,
                prompt: Text("Search icons…", comment: "Placeholder of the search field in the toolbar.")
            )
            // New identity per scope, so the grid starts at the top again.
            .id(currentScope)
            .navigationTitle(title(for: currentScope))
        }
    }

    /// ⌘F: the large field on Home, otherwise the toolbar search field.
    private func findIcons() {
        if (scope ?? .home) == .home {
            homeSearchFocusRequest += 1
        } else {
            isSearchPresented = true
        }
    }

    private var loadFailed: some View {
        ContentUnavailableView {
            Label {
                Text("Couldn’t Load Icons", comment: "Title shown when no icon source could be loaded.")
            } icon: {
                Image(systemName: "wifi.exclamationmark")
            }
        } description: {
            VStack(spacing: 4) {
                ForEach(IconSource.allCases) { source in
                    if let message = catalog.sourceErrors[source] {
                        Text("\(source.label): \(message)", comment: "Load error for one icon source. The first variable is the source name, the second the system error message.")
                    }
                }
            }
        } actions: {
            Button {
                Task { await catalog.load() }
            } label: {
                Text("Try Again", comment: "Button that retries loading the icon sources.")
            }
        }
    }

    /// "All Icons" shows all icons including SF Symbols.
    private func icons(in scope: BrowseScope, searching: Bool) -> [IconEntry] {
        var result: [IconEntry]

        switch scope {
        case .home, .all:
            result = catalog.icons
        case .source(let source):
            let icons = catalog.icons.filter { $0.source == source }
            // SF Symbols grouped by category; localized variants (e.g. "0.circle.hi") sort right
            // after their base symbol. Logos stay alphabetical.
            result = source.isSystemSymbols ? icons.sorted(by: IconEntry.symbolOrder) : icons
        case .category(let key):
            // Logo categories only: SF Symbols have their own (e.g. both have "Media").
            result = catalog.icons.filter { $0.source.isLogoCollection && $0.hasCategory(key: key) }
        case .symbolCategory(let key):
            result = catalog.icons
                .filter { $0.isSystemSymbol && $0.categories.contains(key) }
                .sorted { $0.name < $1.name }
        }

        // Apply source filters (only show icons from selected sources)
        if !activeSourceFilters.isEmpty {
            result = result.filter { icon in
                activeSourceFilters.contains(icon.source)
            }
        }

        // Apply variant filters (OR operation: icon must match AT LEAST ONE selected filter)
        if !activeVariantFilters.isEmpty {
            result = result.filter { icon in
                activeVariantFilters.contains { filter in
                    filter.applies(to: icon)
                }
            }
        }

        return result
    }

    /// Source and category names come from the data and are shown as-is.
    private func title(for scope: BrowseScope) -> Text {
        switch scope {
        case .home: return Text("Home", comment: "Sidebar item and window title for the start screen.")
        case .all: return Text("All Icons", comment: "Sidebar item and window title showing every icon.")
        case .source(let source): return Text(source.label)
        case .category(let key): return Text(catalog.categories.first { $0.key == key }?.name ?? key)
        case .symbolCategory(let key): return Text(SFSymbolCategory.displayName(for: key))
        }
    }
}

#Preview {
    let catalog = IconCatalog()
    ContentView(catalog: catalog, router: MainWindowRouter())
        .task { await catalog.load() }
}
