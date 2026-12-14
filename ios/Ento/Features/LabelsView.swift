import SwiftUI
import EntoCore

/// "Print Label": preview, code type, paper, label size and copies.
struct PrintLabelSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var items: [Item]

    @State private var templateID = LabelTemplate.builtIns[0].id
    @State private var codeType = CodeType.qr
    @State private var paper = PaperSize.usLetter
    @State private var copies = 1
    @State private var shared: SharedFile?

    private var template: LabelTemplate {
        var chosen = store.data.labelTemplates.first { $0.id == templateID } ?? LabelTemplate.builtIns[0]
        chosen.codeType = codeType
        return chosen
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TabView {
                        ForEach(items.prefix(12)) { item in
                            Image(uiImage: LabelRenderer.preview(item: item, template: template, currency: store.currency))
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                                .padding(.horizontal, 12)
                                .padding(.top, 14)
                                .padding(.bottom, 34)
                                .accessibilityLabel("Label preview for \(item.name)")
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                Section {
                    Picker("Code Type", selection: $codeType) {
                        ForEach(CodeType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Paper Size", selection: $paper) {
                        ForEach(PaperSize.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Label Size", selection: $templateID) {
                        ForEach(store.data.labelTemplates) { Text("\($0.name)  (\($0.sizeText))").tag($0.id) }
                    }
                    Stepper(value: $copies, in: 1...99) {
                        LabeledContent("Copies", value: "\(copies)")
                    }
                } footer: {
                    Text(summary)
                }
                Section {
                    Button { Exporter.print(makePDF(), jobName: "Ento Labels") } label: {
                        Label("Print", systemImage: "printer").frame(maxWidth: .infinity)
                    }
                    .fontWeight(.semibold)
                    Button { shared = Exporter.write(makePDF(), name: "Ento Labels.pdf").map(SharedFile.init) } label: {
                        Label("Save or Share PDF", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Print Label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
            .onChange(of: templateID) { _, id in
                if let chosen = store.data.labelTemplates.first(where: { $0.id == id }) { codeType = chosen.codeType }
            }
            .sheet(item: $shared) { ShareSheet(url: $0.url) }
        }
    }

    private var summary: String {
        let total = items.count * copies
        guard let page = paper.pointSize else { return "\(total) label\(total == 1 ? "" : "s"), one per page." }
        let sheet = LabelLayout.sheet(labelWidth: template.widthPoints, labelHeight: template.heightPoints, pageWidth: page.width, pageHeight: page.height)
        let pages = LabelLayout.pageCount(labels: total, perPage: sheet.perPage)
        return "\(total) label\(total == 1 ? "" : "s") · \(sheet.perPage) per page · \(pages) page\(pages == 1 ? "" : "s")"
    }

    private func makePDF() -> Data {
        LabelRenderer.pdf(items: items, template: template, paper: paper, copies: copies, currency: store.currency)
    }
}

struct SharedFile: Identifiable {
    var url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Label templates: common sizes plus the team's own.
struct LabelsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: TemplateDraft?
    @State private var showPicker = false
    @State private var printing: PrintJob?

    struct PrintJob: Identifiable { var items: [Item]; var id: String { items.map(\.id).joined() } }

    var body: some View {
        let sample = store.data.items().first ?? Item(name: "Sample Item", price: 12.5, sku: "SKU-0001")
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenHeader(title: "Labels", subtitle: "QR and barcode labels with name, ID and price")
                    .padding(.bottom, 6)
                Button { showPicker = true } label: { Label("Print Labels for Items…", systemImage: "printer") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.data.all(Item.self).isEmpty)
                SectionLabel(text: "Templates").padding(.top, 10)
                ForEach(store.data.labelTemplates) { template in
                    Button { if !template.builtIn && store.can.canConfigure { editing = TemplateDraft(template: template, isNew: false) } } label: {
                        VStack(spacing: 10) {
                            Image(uiImage: LabelRenderer.preview(item: sample, template: template, currency: store.currency))
                                .resizable().scaledToFit()
                                .frame(maxHeight: 120)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
                            HStack {
                                Text(template.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Spacer()
                                Text("\(template.sizeText) · \(template.codeType.title)\(template.builtIn ? "" : " · Custom")")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .card()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.can.canConfigure {
                    Button { editing = TemplateDraft(template: LabelTemplate(name: "", widthMM: 50, heightMM: 30), isNew: true) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New template")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { TemplateEditor(draft: $0, sample: sample).tint(.brandBlue) }
        .sheet(isPresented: $showPicker) {
            ItemPickerSheet(title: "Choose Items") { ids in
                let items = ids.compactMap { store.data.get(Item.self, $0) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { printing = PrintJob(items: items) }
            }
            .tint(.brandBlue)
        }
        .sheet(item: $printing) { PrintLabelSheet(items: $0.items).tint(.brandBlue) }
    }
}

struct TemplateDraft: Identifiable {
    var template: LabelTemplate
    var isNew: Bool
    var id: String { template.id }
}

struct TemplateEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: TemplateDraft
    var sample: Item
    @State private var inches = false
    @State private var width: Double?
    @State private var height: Double?
    @State private var loaded = false

    private var current: LabelTemplate {
        var t = draft.template
        let factor = inches ? 25.4 : 1
        t.widthMM = min(max((width ?? 0) * factor, 15), 300)
        t.heightMM = min(max((height ?? 0) * factor, 10), 300)
        return t
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: LabelRenderer.preview(item: sample, template: current, currency: store.currency))
                        .resizable().scaledToFit()
                        .frame(maxHeight: 150)
                        .frame(maxWidth: .infinity)
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                        .padding(.vertical, 8)
                        .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Template name", text: $draft.template.name)
                    Picker("Units", selection: $inches) {
                        Text("Millimetres").tag(false)
                        Text("Inches").tag(true)
                    }
                    LabeledNumberField(label: "Width", value: $width)
                    LabeledNumberField(label: "Height", value: $height)
                } footer: { Text("Between 15 × 10 mm and 300 × 300 mm.") }
                Section("Content") {
                    Picker("Code Type", selection: $draft.template.codeType) {
                        ForEach(CodeType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Item Name", isOn: $draft.template.showName)
                    Toggle("Item ID", isOn: $draft.template.showID)
                    Toggle("Price", isOn: $draft.template.showPrice)
                }
                if !draft.isNew {
                    Section {
                        Button("Delete Template", role: .destructive) {
                            store.update { $0.remove(LabelTemplate.self, id: draft.template.id) }
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(draft.isNew ? "New Template" : "Edit Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var template = current
                        template.name = template.name.trimmingCharacters(in: .whitespaces)
                        store.update { $0.save(template) }
                        dismiss()
                    }
                    .disabled(draft.template.name.trimmingCharacters(in: .whitespaces).isEmpty || width == nil || height == nil)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                width = draft.template.widthMM; height = draft.template.heightMM
            }
            .onChange(of: inches) { _, useInches in
                let factor = useInches ? 1 / 25.4 : 25.4
                width = width.map { (($0 * factor) * 100).rounded() / 100 }
                height = height.map { (($0 * factor) * 100).rounded() / 100 }
            }
        }
    }
}
