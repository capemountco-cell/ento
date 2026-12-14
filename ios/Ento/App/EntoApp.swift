import SwiftUI
import EntoCore

@main
struct EntoApp: App {
    @State private var store = AppStore()

    init() { Notifier.shared.start() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(.brandBlue)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !store.profile.onboarded {
                OnboardingView()
            } else if sizeClass == .regular {
                SidebarRoot()
            } else {
                TabRoot()
            }
        }
        .overlay(alignment: .top) {
            if let banner = store.banner {
                BannerView(text: banner)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.banner = nil }
                    .task(id: banner) {
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        if store.banner == banner { store.banner = nil }
                    }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.snappy, value: store.banner)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                store.isForeground = true
                store.scheduleSync(after: 0.3)
            case .background:
                store.isForeground = false
                store.saveNow()
            default: break
            }
        }
        .task { await store.runLiveUpdates() }
        .task {
            // A slower safety net behind the live updates.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if scenePhase == .active { await store.sync() }
            }
        }
    }
}

// MARK: - Navigation

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard, items, folders, lists, workflows, transactions, alerts, reports, labels, tags, fields, team, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"; case .items: return "Items"; case .folders: return "Folders"
        case .lists: return "Lists"; case .workflows: return "Workflows"; case .transactions: return "Transactions"
        case .alerts: return "Alerts & Reminders"; case .reports: return "Reports"; case .labels: return "Labels"
        case .tags: return "Tags"; case .fields: return "Custom Fields"; case .team: return "Team"
        case .settings: return "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"; case .items: return "shippingbox"; case .folders: return "folder"
        case .lists: return "list.bullet"; case .workflows: return "arrow.triangle.2.circlepath"
        case .transactions: return "clock.arrow.circlepath"; case .alerts: return "bell"
        case .reports: return "doc.text"; case .labels: return "qrcode"; case .tags: return "tag"
        case .fields: return "slider.horizontal.3"; case .team: return "person.2"; case .settings: return "gearshape"
        }
    }

    @ViewBuilder var root: some View {
        switch self {
        case .dashboard: DashboardView()
        case .items: ItemsView()
        case .folders: FoldersView()
        case .lists: ListsView()
        case .workflows: WorkflowsView()
        case .transactions: TransactionsView(itemID: nil)
        case .alerts: AlertsView()
        case .reports: ReportsView()
        case .labels: LabelsView()
        case .tags: TagsView()
        case .fields: CustomFieldsView()
        case .team: TeamView()
        case .settings: SettingsView()
        }
    }
}

enum ItemPreset: Hashable { case lowStock, outOfStock, flagged }

enum Route: Hashable {
    case item(String)
    case folder(String?)
    case list(String)
    case history(String)
    case transactions(String?)
    case workflowKind(WorkflowKind)
    case workflow(String)
    case section(AppSection)
    case items(ItemPreset)
    case activity

    @ViewBuilder var destination: some View {
        switch self {
        case .item(let id): ItemDetailView(itemID: id)
        case .folder(let id): FolderDetailView(folderID: id)
        case .list(let id): ListDetailView(listID: id)
        case .history(let id): ItemHistoryView(itemID: id)
        case .transactions(let id): TransactionsView(itemID: id)
        case .workflowKind(let kind): WorkflowKindView(kind: kind)
        case .workflow(let id): WorkflowDetailView(workflowID: id)
        case .section(let section): section.root
        case .items(let preset): ItemsView(preset: preset)
        case .activity: ActivityView()
        }
    }
}

/// Lets any screen push onto the stack it lives in (e.g. after a scan).
@Observable
final class Navigator {
    var path = NavigationPath()
    func push(_ route: Route) { path.append(route) }
}

struct SectionStack: View {
    var section: AppSection
    @State private var navigator = Navigator()

    var body: some View {
        NavigationStack(path: Bindable(navigator).path) {
            section.root
                .navigationDestination(for: Route.self) { $0.destination }
        }
        .environment(navigator)
    }
}

struct TabRoot: View {
    @Environment(AppStore.self) private var store
    @State private var selection = AppSection.dashboard

    var body: some View {
        TabView(selection: $selection) {
            SectionStack(section: .dashboard)
                .tabItem { Label("Home", systemImage: "square.grid.2x2.fill") }
                .tag(AppSection.dashboard)
            SectionStack(section: .items)
                .tabItem { Label("Items", systemImage: "shippingbox.fill") }
                .tag(AppSection.items)
            SectionStack(section: .folders)
                .tabItem { Label("Folders", systemImage: "folder.fill") }
                .tag(AppSection.folders)
            SectionStack(section: .lists)
                .tabItem { Label("Lists", systemImage: "list.bullet") }
                .tag(AppSection.lists)
            MoreStack()
                .tabItem { Label("More", systemImage: "ellipsis") }
                .badge(store.attentionCount)
                .tag(AppSection.settings)
        }
    }
}

struct MoreStack: View {
    @State private var navigator = Navigator()
    var body: some View {
        NavigationStack(path: Bindable(navigator).path) {
            MoreView()
                .navigationDestination(for: Route.self) { $0.destination }
        }
        .environment(navigator)
    }
}

struct MoreView: View {
    @Environment(AppStore.self) private var store
    private let sections: [AppSection] = [.workflows, .transactions, .alerts, .reports, .labels, .tags, .fields, .team, .settings]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "More", subtitle: store.profile.teamName)
                    .padding(.bottom, 8)
                ForEach(sections) { section in
                    NavigationLink(value: Route.section(section)) {
                        HStack(spacing: 14) {
                            Image(systemName: section.symbol)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.brandBlue)
                                .frame(width: 28)
                            Text(section.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                            Spacer()
                            if section == .alerts && store.attentionCount > 0 { CountPill(count: store.attentionCount) }
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 28)
                        .card()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
    }
}

/// iPad and Mac layout: every section in a sidebar.
struct SidebarRoot: View {
    @Environment(AppStore.self) private var store
    @State private var selection: AppSection? = .dashboard

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Inventory") {
                    ForEach([AppSection.dashboard, .items, .folders, .lists]) { row($0) }
                }
                Section("Stock") {
                    ForEach([AppSection.workflows, .transactions, .alerts]) { row($0) }
                }
                Section("Output") {
                    ForEach([AppSection.reports, .labels]) { row($0) }
                }
                Section("Setup") {
                    ForEach([AppSection.tags, .fields, .team, .settings]) { row($0) }
                }
            }
            .navigationTitle("Ento")
            .safeAreaInset(edge: .bottom) {
                Text(store.statusLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
        } detail: {
            SectionStack(section: selection ?? .dashboard)
                .id(selection ?? .dashboard)
        }
    }

    private func row(_ section: AppSection) -> some View {
        Label(section.title, systemImage: section.symbol)
            .badge(section == .alerts ? store.attentionCount : 0)
            .tag(section)
    }
}
