import SwiftUI
import EntoCore

struct WorkflowsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Workflows", subtitle: "Guided, repeatable stock tasks")
                    .padding(.bottom, 8)
                ForEach(WorkflowKind.allCases, id: \.self) { kind in
                    NavigationLink(value: Route.workflowKind(kind)) {
                        HStack(spacing: 14) {
                            IconTile(symbol: kind.symbol, color: kind.color, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                Text(kind.summary).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            CountPill(count: store.data.workflows(of: kind, open: true).count)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .card(padding: 12)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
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

struct WorkflowRow: View {
    @Environment(AppStore.self) private var store
    var workflow: Workflow
    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: workflow.kind.symbol, color: workflow.kind.color, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(workflow.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                Text("\(workflow.kind.singular) · \(workflow.doneCount) of \(workflow.lines.count) done")
                    .font(.footnote).foregroundStyle(.secondary)
                ProgressView(value: workflow.progress).tint(workflow.isCompleted ? Color.gain : Color.brandBlue)
            }
            Image(systemName: workflow.isCompleted ? "checkmark.circle.fill" : "chevron.right")
                .font(workflow.isCompleted ? .body : .footnote.weight(.semibold))
                .foregroundStyle(workflow.isCompleted ? AnyShapeStyle(Color.gain) : AnyShapeStyle(.tertiary))
        }
        .frame(minHeight: 52)
        .card(padding: 14)
    }
}

struct WorkflowKindView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    var kind: WorkflowKind
    @State private var showEditor = false

    var body: some View {
        let open = store.data.workflows(of: kind, open: true)
        let done = store.data.workflows(of: kind, open: false)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: kind.title, subtitle: "\(open.count) open · \(done.count) completed")
                    .padding(.bottom, 8)
                if open.isEmpty && done.isEmpty {
                    EmptyState(symbol: kind.symbol, title: "No \(kind.title) Yet", message: description,
                               actionTitle: store.can.canEdit ? "New \(kind.singular)" : nil) { showEditor = true }
                }
                if !open.isEmpty {
                    SectionLabel(text: "Open")
                    ForEach(open) { workflow in
                        NavigationLink(value: Route.workflow(workflow.id)) { WorkflowRow(workflow: workflow) }.buttonStyle(.plain)
                    }
                }
                if !done.isEmpty {
                    SectionLabel(text: "Completed").padding(.top, 10)
                    ForEach(done) { workflow in
                        NavigationLink(value: Route.workflow(workflow.id)) { WorkflowRow(workflow: workflow) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .bottomAction("New \(kind.singular)", isVisible: store.can.canEdit) { showEditor = true }
        .tint(.primary)
        .sheet(isPresented: $showEditor) {
            WorkflowEditor(kind: kind) { navigator.push(.workflow($0.id)) }.tint(.brandBlue)
        }
    }

    private var description: String {
        switch kind {
        case .pickList: return "List what a job needs, then pick each item and stock goes out as you confirm."
        case .restockList: return "Plan what to replenish; each confirmed line records a Stock In."
        case .stockCount: return "Count a set of items and record any differences."
        case .stockIn: return "Receive several items in one go."
        case .stockOut: return "Take several items out in one go."
        case .move: return "Move several items between two folders."
        }
    }
}

struct WorkflowEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var kind: WorkflowKind
    var onCreate: (Workflow) -> Void

    @State private var name = ""
    @State private var note = ""
    @State private var from: String?
    @State private var to: String?
    @State private var lines: [WorkflowLine] = []
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("\(kind.singular) name", text: $name)
                    if kind.needsSource { LocationPicker(title: "From", selection: $from) }
                    if kind.needsDestination { LocationPicker(title: kind == .stockCount ? "Location" : "To", selection: $to) }
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...3)
                }
                Section {
                    ForEach($lines) { $line in
                        HStack(spacing: 12) {
                            if let item = store.data.get(Item.self, line.itemID) {
                                ItemThumbnail(item: item, size: 40, cornerRadius: 8)
                                Text(item.name).lineLimit(2)
                            }
                            Spacer()
                            if kind != .stockCount {
                                Stepper(value: $line.quantity, in: 1...9999) {
                                    Text(Fmt.number(line.quantity)).monospacedDigit().frame(minWidth: 30, alignment: .trailing)
                                }
                                .fixedSize()
                            }
                        }
                    }
                    .onDelete { lines.remove(atOffsets: $0) }
                    Button { showPicker = true } label: { Label("Add Items", systemImage: "plus") }
                    if kind == .restockList {
                        Button {
                            let existing = Set(lines.map(\.itemID))
                            lines += store.data.reorderSuggestions().filter { !existing.contains($0.item.id) }
                                .map { WorkflowLine(itemID: $0.item.id, quantity: $0.suggested) }
                        } label: { Label("Add Low-Stock Items", systemImage: "exclamationmark.triangle") }
                    }
                    if kind == .stockCount {
                        Button {
                            let existing = Set(lines.map(\.itemID))
                            lines += store.data.items(inFolder: to).filter { !existing.contains($0.id) }.map { WorkflowLine(itemID: $0.id) }
                        } label: { Label("Add Everything at This Location", systemImage: "folder") }
                    }
                } header: { Text("Items") } footer: {
                    Text(lines.isEmpty ? "Add at least one item." : "\(lines.count) item\(lines.count == 1 ? "" : "s")")
                }
            }
            .navigationTitle("New \(kind.singular)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create)
                        .disabled(lines.isEmpty || (kind == .move && from == to))
                }
            }
            .sheet(isPresented: $showPicker) {
                ItemPickerSheet(excluded: Set(lines.map(\.itemID))) { ids in
                    lines += ids.map { WorkflowLine(itemID: $0, quantity: 1) }
                }
            }
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let title = trimmed.isEmpty ? "\(kind.singular) · \(Date().formatted(date: .abbreviated, time: .omitted))" : trimmed
        let workflow = Workflow(kind: kind, name: title, note: note, fromFolderID: kind.needsSource ? from : nil,
                                toFolderID: kind.needsDestination ? to : nil, lines: lines, createdBy: store.me.id)
        let me = store.me
        store.update {
            $0.save(workflow)
            $0.log("Created \(kind.singular.lowercased()) “\(title)”", by: me)
        }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onCreate(workflow) }
    }
}

struct WorkflowDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    var workflowID: String

    @State private var processing: WorkflowLine?
    @State private var showScanner = false
    @State private var showPicker = false
    @State private var confirmDelete = false

    var body: some View {
        if let workflow = store.data.get(Workflow.self, workflowID) {
            content(workflow)
        } else {
            EmptyState(symbol: "arrow.triangle.2.circlepath", title: "Workflow Not Found", message: "It was deleted.").screen()
        }
    }

    private func content(_ workflow: Workflow) -> some View {
        let editable = store.can.canEdit && !workflow.isCompleted
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: workflow.name, subtitle: subtitle(workflow))
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(workflow.isCompleted ? "Completed" : "\(workflow.doneCount) of \(workflow.lines.count) done")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(workflow.isCompleted ? Color.gain : Color.primary)
                        Spacer()
                        if let completed = workflow.completedAt {
                            Text(completed.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: workflow.progress).tint(workflow.isCompleted ? Color.gain : Color.brandBlue)
                    if !workflow.note.isEmpty { Text(workflow.note).font(.footnote).foregroundStyle(.secondary) }
                }
                .card()
                .padding(.vertical, 6)

                ForEach(workflow.lines) { line in
                    Button { if editable && !line.isDone { processing = line } } label: { lineRow(line, workflow: workflow) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if editable && !line.isDone {
                                Button(role: .destructive) {
                                    var copy = workflow
                                    copy.lines.removeAll { $0.id == line.id }
                                    store.update { $0.save(copy) }
                                } label: { Label("Remove Line", systemImage: "minus.circle") }
                            }
                        }
                }

                if editable {
                    Button { showScanner = true } label: { Label("Scan to Process", systemImage: "barcode.viewfinder") }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.top, 10)
                    if workflow.kind != .stockCount && workflow.lines.contains(where: { !$0.isDone }) {
                        Button("Process All Remaining") { processAll(workflow) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                if workflow.isCompleted && store.can.canEdit {
                    Button {
                        var copy: Workflow?
                        store.update { copy = $0.repeatWorkflow(workflow.id, actor: store.me) }
                        if let copy { navigator.push(.workflow(copy.id)) }
                    } label: { Label("Run Again", systemImage: "arrow.clockwise") }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.can.canEdit {
                    Menu {
                        if !workflow.isCompleted {
                            Button { showPicker = true } label: { Label("Add Items", systemImage: "plus") }
                            Button { store.update { $0.complete(workflowID: workflow.id, actor: store.me) } } label: {
                                Label("Mark Completed", systemImage: "checkmark.circle")
                            }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More actions")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $processing) { line in
            ProcessLineSheet(workflow: workflow, line: line).tint(.brandBlue)
        }
        .sheet(isPresented: $showPicker) {
            ItemPickerSheet(excluded: Set(workflow.lines.map(\.itemID))) { ids in
                var copy = workflow
                copy.lines += ids.map { WorkflowLine(itemID: $0, quantity: 1) }
                store.update { $0.save(copy) }
            }
            .tint(.brandBlue)
        }
        .fullScreenCover(isPresented: $showScanner) {
            ScanFlow(allowCreate: false) { result in
                guard case .found(let item) = result else { return }
                if let line = workflow.lines.first(where: { $0.itemID == item.id && !$0.isDone }) {
                    processing = line
                } else {
                    store.banner = "“\(item.name)” has no open line in this workflow."
                }
            }
        }
        .confirmationDialog("Delete this workflow?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.update { $0.remove(Workflow.self, id: workflow.id) }
                dismiss()
            }
        } message: { Text("Stock already processed stays as recorded.") }
    }

    private func subtitle(_ workflow: Workflow) -> String {
        var parts = [workflow.kind.singular]
        if workflow.kind.needsSource { parts.append("from \(store.data.path(ofFolder: workflow.fromFolderID))") }
        if workflow.kind.needsDestination {
            parts.append("\(workflow.kind == .stockCount ? "at" : "to") \(store.data.path(ofFolder: workflow.toFolderID))")
        }
        return parts.joined(separator: " ")
    }

    private func lineRow(_ line: WorkflowLine, workflow: Workflow) -> some View {
        let item = store.data.items[line.itemID]
        let place = workflow.kind.needsSource ? workflow.fromFolderID : workflow.toFolderID
        let onHand = store.data.quantity(of: line.itemID, in: place)
        return HStack(spacing: 12) {
            Image(systemName: line.isDone ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(line.isDone ? Color.gain : Color(uiColor: .tertiaryLabel))
            if let item { ItemThumbnail(item: item, size: 44, cornerRadius: 9) }
            VStack(alignment: .leading, spacing: 2) {
                Text(item?.name ?? "Deleted item").font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                Text("On hand here: \(Fmt.number(onHand))").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let processed = line.processed {
                    Text(processed == 0 && workflow.kind != .stockCount ? "Skipped" : Fmt.number(processed))
                        .font(.body.weight(.semibold)).monospacedDigit()
                    Text(workflow.kind == .stockCount ? "counted" : "done").font(.caption).foregroundStyle(.secondary)
                } else if workflow.kind == .stockCount {
                    Text("Count").font(.subheadline.weight(.medium)).foregroundStyle(Color.brandBlue)
                } else {
                    Text(Fmt.number(line.quantity)).font(.body.weight(.semibold)).monospacedDigit()
                    Text("planned").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(minHeight: 48)
        .card(padding: 12)
        .opacity(line.isDone ? 0.65 : 1)
    }

    private func processAll(_ workflow: Workflow) {
        var failures = 0
        let me = store.me
        for line in workflow.lines where !line.isDone {
            do {
                try store.data.process(workflowID: workflow.id, lineID: line.id, quantity: line.quantity, actor: me)
            } catch {
                failures += 1
            }
        }
        store.update { _ in }
        if failures > 0 { store.banner = "\(failures) line\(failures == 1 ? "" : "s") couldn’t be processed — not enough stock." }
    }
}

struct ProcessLineSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var workflow: Workflow
    var line: WorkflowLine
    @State private var quantity: Double?
    @FocusState private var focused: Bool

    var body: some View {
        let item = store.data.items[line.itemID]
        let place = workflow.kind.needsSource ? workflow.fromFolderID : workflow.toFolderID
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        if let item { ItemThumbnail(item: item, size: 48, cornerRadius: 10) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item?.name ?? "Deleted item").font(.body.weight(.medium))
                            Text("\(store.data.path(ofFolder: place)) · on hand \(Fmt.number(store.data.quantity(of: line.itemID, in: place)))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    LabeledContent(workflow.kind == .stockCount ? "Counted" : "Quantity") {
                        NumberField(title: "0", value: $quantity)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.semibold))
                            .focused($focused)
                    }
                } footer: {
                    if workflow.kind != .stockCount { Text("Planned: \(Fmt.number(line.quantity))") }
                }
                Section {
                    Button("Confirm") { submit(quantity ?? 0) }
                        .frame(maxWidth: .infinity)
                        .fontWeight(.semibold)
                        .disabled(quantity == nil || (workflow.kind != .stockCount && (quantity ?? 0) <= 0))
                    if workflow.kind != .stockCount {
                        Button("Skip This Line", role: .destructive) { submit(0) }.frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(workflow.kind.transactionType.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                if workflow.kind != .stockCount { quantity = line.quantity }
                focused = true
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit(_ amount: Double) {
        let me = store.me
        if store.attempt({ try $0.process(workflowID: workflow.id, lineID: line.id, quantity: amount, actor: me) }) { dismiss() }
    }
}
