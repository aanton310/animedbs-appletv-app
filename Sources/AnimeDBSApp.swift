import SwiftUI
import UIKit

enum ADBSTab: Hashable {
    case home
    case search
    case catalog
    case library
    case account

    var rootReturnTitle: String {
        switch self {
        case .home: return "Inicio"
        case .search: return "Buscar"
        case .catalog: return "Catálogo"
        case .library: return "Biblioteca"
        case .account: return "Cuenta"
        }
    }
}

@main
struct AnimeDBSApp: App {
    var body: some Scene {
        WindowGroup {
            AnimeDBSRootTabContainer()
        }
    }
}

struct AnimeDBSRootTabContainer: View {
    @State private var selectedTab: ADBSTab = .home
    @State private var homePath: [ADBSAppDestination] = []
    @State private var searchPath: [ADBSAppDestination] = []
    @State private var catalogPath: [ADBSAppDestination] = []
    @State private var libraryPath: [ADBSAppDestination] = []
    @State private var searchResetCounter: Int = 0
    @State private var lastTabReselectAt: Date = .distantPast

    private var tabSelection: Binding<ADBSTab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                if newTab == selectedTab {
                    handleTabReselect(newTab)
                } else {
                    selectedTab = newTab
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            NavigationStack(path: $homePath) {
                AnimeDBSHomeView(
                    onOpenAnime: { card in homePath.append(.anime(card)) },
                    onWatchEpisode: { req in homePath.append(.episode(req)) }
                )
                .navigationDestination(for: ADBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $homePath, tab: .home)
                }
            }
            .background(ADBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem {
                Label("Inicio", systemImage: "house.fill")
            }
            .tag(ADBSTab.home)

            NavigationStack(path: $searchPath) {
                AnimeDBSSearchView(
                    onOpenAnime: { card in searchPath.append(.anime(card)) },
                    resetTrigger: searchResetCounter
                )
                .navigationDestination(for: ADBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $searchPath, tab: .search)
                }
            }
            .background(ADBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem {
                Label("Buscar", systemImage: "magnifyingglass")
            }
            .tag(ADBSTab.search)

            NavigationStack(path: $catalogPath) {
                AnimeDBSCatalogView { card in
                    catalogPath.append(.anime(card))
                }
                .navigationDestination(for: ADBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $catalogPath, tab: .catalog)
                }
            }
            .background(ADBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem {
                Label("Catálogo", systemImage: "square.grid.2x2.fill")
            }
            .tag(ADBSTab.catalog)

            NavigationStack(path: $libraryPath) {
                AnimeDBSLibraryView(
                    onOpenAnime: { card in libraryPath.append(.anime(card)) },
                    onWatchEpisode: { req in libraryPath.append(.episode(req)) }
                )
                .navigationDestination(for: ADBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $libraryPath, tab: .library)
                }
            }
            .background(ADBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem {
                Label("Biblioteca", systemImage: "books.vertical.fill")
            }
            .tag(ADBSTab.library)

            NavigationStack {
                AnimeDBSAccountView()
            }
            .background(ADBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem {
                Label("Cuenta", systemImage: "person.crop.circle.fill")
            }
            .tag(ADBSTab.account)
        }
    }

    @ViewBuilder
    private func destinationView(
        for dest: ADBSAppDestination,
        path: Binding<[ADBSAppDestination]>,
        tab: ADBSTab
    ) -> some View {
        Group {
            switch dest {
            case .anime(let card):
                AnimeDBSDetailView(seedCard: card)
            case .episode(let req):
                AnimeDBSEpisodePlayerEntryView(request: req) { seriesCard in
                    path.wrappedValue.append(.anime(seriesCard))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    path.wrappedValue.removeAll()
                    if tab == .search {
                        searchResetCounter += 1
                    }
                } label: {
                    Label("Volver", systemImage: "chevron.backward")
                }
                .accessibilityIdentifier("root_return_button")
            }
        }
    }

    private func handleTabReselect(_ tab: ADBSTab) {
        let now = Date()
        guard now.timeIntervalSince(lastTabReselectAt) > 0.35 else { return }
        lastTabReselectAt = now

        switch tab {
        case .home:
            homePath.removeAll()
        case .search:
            if !searchPath.isEmpty {
                searchPath.removeAll()
            } else {
                searchResetCounter += 1
            }
        case .catalog:
            catalogPath.removeAll()
        case .library:
            libraryPath.removeAll()
        case .account:
            break
        }
    }
}

private struct ADBSTabReselectBridge: UIViewControllerRepresentable {
    let onReselect: () -> Void

    func makeUIViewController(context: Context) -> ADBSTabBridgeViewController {
        let vc = ADBSTabBridgeViewController()
        vc.onReselect = onReselect
        return vc
    }

    func updateUIViewController(_ uiViewController: ADBSTabBridgeViewController, context: Context) {
        uiViewController.onReselect = onReselect
        uiViewController.attachIfPossible()
    }
}

private final class ADBSTabBridgeViewController: UIViewController {
    var onReselect: (() -> Void)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachIfPossible()
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        attachIfPossible()
    }

    func attachIfPossible() {
        guard let tbc = tabBarController, let onReselect else { return }
        ADBSTabBarBridgeCoordinator.install(on: tbc, onReselect: onReselect)
    }
}

private final class ADBSTabBarBridgeCoordinator: NSObject, UITabBarControllerDelegate, UIGestureRecognizerDelegate {
    private static var associatedKey: UInt8 = 0

    weak var tabBarController: UITabBarController?
    weak var originalDelegate: UITabBarControllerDelegate?
    var onReselect: () -> Void
    private var lastTrigger: Date = .distantPast

    private init(tabBarController: UITabBarController, onReselect: @escaping () -> Void) {
        self.tabBarController = tabBarController
        self.onReselect = onReselect
        super.init()
    }

    static func install(on tbc: UITabBarController, onReselect: @escaping () -> Void) {
        if let existing = objc_getAssociatedObject(tbc, &associatedKey) as? ADBSTabBarBridgeCoordinator {
            existing.onReselect = onReselect
            if tbc.delegate !== existing {
                existing.originalDelegate = tbc.delegate
                tbc.delegate = existing
            }
            return
        }

        let coordinator = ADBSTabBarBridgeCoordinator(tabBarController: tbc, onReselect: onReselect)
        if tbc.delegate !== coordinator {
            coordinator.originalDelegate = tbc.delegate
            tbc.delegate = coordinator
        }

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(handleSelectPress(_:)))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = coordinator
        tbc.view.addGestureRecognizer(tap)

        objc_setAssociatedObject(tbc, &associatedKey, coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @objc private func handleSelectPress(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let tbc = tabBarController else { return }
        let focusedView = (UIFocusSystem.focusSystem(for: tbc.view)?.focusedItem as? UIView)
            ?? (tbc.view.window?.windowScene?.focusSystem?.focusedItem as? UIView)
        guard let focusedView, Self.isFocusedInTabBar(focusedView, in: tbc) else { return }
        triggerReselect()
    }

    private func triggerReselect() {
        let now = Date()
        guard now.timeIntervalSince(lastTrigger) > 0.25 else { return }
        lastTrigger = now
        DispatchQueue.main.async {
            self.onReselect()
        }
    }

    private static func isFocusedInTabBar(_ focusedView: UIView, in tbc: UITabBarController) -> Bool {
        if focusedView.isDescendant(of: tbc.tabBar) { return true }
        var cursor: UIView? = focusedView
        while let view = cursor {
            let className = NSStringFromClass(type(of: view))
            if className.contains("TabBar") || className.contains("_UITab") { return true }
            if view === tbc.view { break }
            cursor = view.superview
        }
        if let selectedView = tbc.selectedViewController?.view,
           focusedView.isDescendant(of: tbc.view),
           !focusedView.isDescendant(of: selectedView) {
            return true
        }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        let allowed = originalDelegate?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
        if allowed && viewController === tabBarController.selectedViewController {
            triggerReselect()
        }
        return allowed
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        originalDelegate?.tabBarController?(tabBarController, didSelect: viewController)
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: aSelector) { return originalDelegate }
        return super.forwardingTarget(for: aSelector)
    }
}
