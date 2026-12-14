import SwiftUI
import EntoCore

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var showScanner = false
    @State private var showNewItem = false
    @State private var newItemCode = ""

    var body: some View {
        let totals = store.data.totals()
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ScreenHeader(title: store.profile.teamName, subtitle: store.statusLine)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    NavigationLink(value: Route.section(.items)) {
                        StatTile(title: "Items", value: Fmt.number(Double(totals.items)), symbol: "shippingbox", color: nil)
                    }
                    NavigationLink(value: Route.section(.items)) {
                        StatTile(title: "Total Units", value: Fmt.number(totals.units), symbol: "square.stack.3d.up", color: nil)
                    }
                    NavigationLink(value: Route.section(.reports)) {
                        StatTile(title: "Total Value", value: Fmt.money(totals.value, currency: store.currency), symbol: "banknote", color: nil)
                    }
                    NavigationLink(value: Route.items(.lowStock)) {
                        StatTile(title: "Low Stock", value: "\(totals.lowStock + totals.outOfStock)", symbol: "exclamationmark.triangle.fill",
                                 color: totals.lowStock + totals.outOfStock > 0 ? Color.caution : nil)
                    }
                }
                .buttonStyle(.plain)

                HStack(spacing: 12) {
                    NavigationLink(value: Route.section(.workflows)) {
                        QuickActionLabel(title: "Workflows", symbol: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.plain)
                    if store.can.canEdit {
                        QuickAction(title: "Add Item", symbol: "plus") { newItemCode = ""; showNewItem = true }
                    }
                    // The most used action sits under the right thumb and is the only filled one.
                    QuickAction(title: "Scan", symbol: "barcode.viewfinder", prominent: true) { showScanner = true }
                }

                let alerts = store.triggeredAlerts
                let reminders = store.dueReminders
                if !alerts.isEmpty || !reminders.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("Needs Attention", route: .section(.alerts))
                        ForEach(alerts.prefix(3)) { alert in
                            NavigationLink(value: Route.item(alert.item.id)) {
                                AttentionRow(symbol: "bell.fill", color: alert.alert.condition == .outOfStock ? Color.alarm : Color.caution,
                                             title: alert.message, subtitle: alert.alert.condition.title)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(reminders.prefix(3)) { reminder in
                            AttentionRow(symbol: "calendar", color: nil, title: reminder.title,
                                         subtitle: "\(reminder.kind.title) · due \(reminder.dueDate.formatted(date: .abbreviated, time: .omitted))")
                        }
                    }
                }

                let open = store.data.all(Workflow.self).filter { !$0.isCompleted }.sorted { $0.createdAt > $1.createdAt }
                if !open.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("In Progress", route: .section(.workflows))
                        ForEach(open.prefix(3)) { workflow in
                            NavigationLink(value: Route.workflow(workflow.id)) { WorkflowRow(workflow: workflow) }
                                .buttonStyle(.plain)
                        }
                    }
                }

                let recent = Array(store.data.transactionLog().prefix(5))
                VStack(alignment: .leading, spacing: 4) {
                    sectionHeader("Recent Activity", route: .section(.transactions))
                    if recent.isEmpty {
                        Text("Stock movements will appear here.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    }
                    ForEach(recent) { txn in
                        TransactionRow(txn: txn, showsLine: txn.id != recent.last?.id)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .refreshable { await store.sync() }
        .fullScreenCover(isPresented: $showScanner) {
            ScanFlow { result in
                switch result {
                case .found(let item): navigator.push(.item(item.id))
                case .create(let code): newItemCode = code; showNewItem = true
                }
            }
        }
        .sheet(isPresented: $showNewItem) {
            ItemEditor(item: nil, prefilledCode: newItemCode) { navigator.push(.item($0.id)) }
        }
    }

    private func sectionHeader(_ title: String, route: Route) -> some View {
        HStack {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            NavigationLink(value: route) {
                Text("See All").font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var symbol: String
    var color: Color?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IconTile(symbol: symbol, color: color, size: 32)
            Text(value)
                .font(.system(size: 26, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(color ?? Color.primary)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
        .card(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

struct QuickActionLabel: View {
    var title: String
    var symbol: String
    var prominent = false
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title3.weight(.semibold))
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(prominent ? Color.white : Color.primary)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(prominent ? Color.brandBlue : Color.fieldFill, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct QuickAction: View {
    var title: String
    var symbol: String
    var prominent = false
    var action: () -> Void
    var body: some View {
        Button(action: action) { QuickActionLabel(title: title, symbol: symbol, prominent: prominent) }
            .buttonStyle(.plain)
    }
}

struct AttentionRow: View {
    var symbol: String
    var color: Color?
    var title: String
    var subtitle: String
    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, color: color, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12)
    }
}
