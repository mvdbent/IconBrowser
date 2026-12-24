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
}

struct ContentView: View {
    @State private var catalog = IconCatalog()
    @State private var scope: BrowseScope? = .home
    @State private var query = ""
    @State private var selected: IconEntry?
    /// Categories start collapsed to keep the sidebar short.
    @State private var categoriesExpanded = false
    /// Back/forward history of the scopes shown in the window, like Finder or Music.
    @State private var backStack: [BrowseScope] = []
    @State private var forwardStack: [BrowseScope] = []
    /// Set while a back/forward step changes `scope`, so that change isn't recorded as new history.
    @State private var isNavigatingHistory = false
    @AppStorage("appearance") private var appearance: AppAppearance = .system
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .frame(minWidth: 820, minHeight: 560)
        .searchable(text: $query, placement: .toolbar, prompt: Text("Search icons…", comment: "Placeholder of the search field in the toolbar."))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                historyButtons
            }
            ToolbarItem {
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
            recordHistory(from: oldValue, to: newValue)
        }
        .task {
            await catalog.load()
        }
        .sheet(item: $selected) { icon in
            IconDetailView(icon: icon, systemColorScheme: colorScheme)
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

    // MARK: - Appearance

    /// Toggles between light and dark. The icon shows the mode you switch to.
    private var appearanceButton: some View {
        let isDark = colorScheme == .dark
        let title: LocalizedStringResource = isDark
            ? LocalizedStringResource("Switch to Light Mode", comment: "Toolbar button that switches the app to light mode.")
            : LocalizedStringResource("Switch to Dark Mode", comment: "Toolbar button that switches the app to dark mode.")
        return Button {
            appearance = isDark ? .light : .dark
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: isDark ? "sun.max" : "moon")
            }
        }
        .help(Text(title))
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

            Section {
                ForEach(IconSource.allCases) { source in
                    Label {
                        Text(source.label)
                    } icon: {
                        SourceLogo(source: source)
                    }
                        .badge(catalog.count(for: source))
                        .tag(BrowseScope.source(source))
                }
            } header: {
                Text("Sources", comment: "Sidebar section header listing the icon sources.")
            }

            if !catalog.categories.isEmpty {
                Section(isExpanded: $categoriesExpanded) {
                    ForEach(catalog.categories) { category in
                        Label(category.name, systemImage: "tag")
                            .badge(category.count)
                            .tag(BrowseScope.category(category.key))
                    }
                } header: {
                    Text("Categories", comment: "Collapsible sidebar section header listing icon categories.")
                }
            }
        }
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
                }
            )
        } else if catalog.isLoading {
            ProgressView {
                Text("Loading icons…", comment: "Progress message while the icon catalogs are downloading.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            BrowseView(
                icons: IconEntry.search(icons(in: currentScope), query: query),
                query: query,
                hasSourceErrors: !catalog.sourceErrors.isEmpty,
                onOpen: { selected = $0 }
            )
            // New identity per scope, so the grid starts at the top again.
            .id(currentScope)
            .navigationTitle(title(for: currentScope))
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

    private func icons(in scope: BrowseScope) -> [IconEntry] {
        switch scope {
        case .home, .all:
            return catalog.icons
        case .source(let source):
            return catalog.icons.filter { $0.source == source }
        case .category(let key):
            return catalog.icons.filter { $0.hasCategory(key: key) }
        }
    }

    /// Source and category names come from the data and are shown as-is.
    private func title(for scope: BrowseScope) -> Text {
        switch scope {
        case .home: return Text("Home", comment: "Sidebar item and window title for the start screen.")
        case .all: return Text("All Icons", comment: "Sidebar item and window title showing every icon.")
        case .source(let source): return Text(source.label)
        case .category(let key): return Text(catalog.categories.first { $0.key == key }?.name ?? key)
        }
    }
}

#Preview {
    ContentView()
}
