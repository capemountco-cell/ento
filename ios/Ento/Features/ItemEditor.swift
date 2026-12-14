import SwiftUI
import PhotosUI
import EntoCore

/// Creates or edits an item.
struct ItemEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var item: Item?
    var prefilledCode: String
    var folderID: String? = nil
    var onSave: (Item) -> Void

    @State private var draft = Item(name: "")
    @State private var initialQuantity: Double?
    @State private var initialFolder: String?
    @State private var loaded = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var scanTarget: ScanTarget?
    @State private var newFieldName = ""
    @State private var newFieldType = FieldType.text
    @State private var newTagName = ""

    enum ScanTarget: Identifiable {
        case upc, sku, serial, field(String), itemField(String)
        var id: String {
            switch self {
            case .upc: return "upc"; case .sku: return "sku"; case .serial: return "serial"
            case .field(let id): return "f" + id; case .itemField(let id): return "i" + id
            }
        }
    }

    private var isNew: Bool { item == nil }

    var body: some View {
        NavigationStack {
            Form {
                photoSection
                Section("Details") {
                    TextField("Name", text: $draft.name)
                    TextField("Description", text: $draft.details, axis: .vertical).lineLimit(1...5)
                    TextField("Brand", text: $draft.brand)
                    HStack {
                        TextField("Type (e.g. Coffee, Spirits)", text: $draft.type)
                        let types = store.data.itemTypes
                        if !types.isEmpty {
                            Menu {
                                ForEach(types, id: \.self) { type in Button(type) { draft.type = type } }
                            } label: { Image(systemName: "chevron.up.chevron.down").frame(width: 44, height: 44) }
                            .accessibilityLabel("Choose existing type")
                        }
                    }
                    LabeledNumberField(label: "Price", placeholder: "0.00", value: $draft.price)
                    LabeledNumberField(label: "Cost", placeholder: "0.00", value: $draft.cost)
                    LabeledContent("Unit") { TextField("units", text: $draft.unit).multilineTextAlignment(.trailing).textInputAutocapitalization(.never) }
                }
                Section {
                    codeField("SKU", text: $draft.sku, target: .sku)
                    codeField("UPC / GTIN", text: $draft.upc, target: .upc)
                    codeField("Serial Number", text: $draft.serial, target: .serial)
                    LabeledContent("Internal ID", value: draft.code)
                } header: { Text("Identification") } footer: {
                    if !draft.upc.isEmpty, draft.upc.allSatisfy(\.isNumber), !Barcodes.isValidGTIN(draft.upc) {
                        Text("This UPC/GTIN has an invalid check digit. You can still save it.").foregroundStyle(Color.caution)
                    }
                }
                Section {
                    if isNew {
                        LabeledNumberField(label: "Opening Quantity", value: $initialQuantity)
                        LocationPicker(title: "Location", selection: $initialFolder)
                    }
                    LabeledNumberField(label: "Min Level", placeholder: "None", value: $draft.minLevel)
                    Toggle("Flagged", isOn: $draft.flagged)
                } header: { Text("Stock") } footer: {
                    Text("Low-stock filters and alerts use the min level.")
                }
                if !isNew {
                    Section("Folders") {
                        ForEach(store.data.folderTree()) { row in
                            let included = draft.folderIDs.contains(row.id)
                            Button {
                                if included { draft.folderIDs.removeAll { $0 == row.id } } else { draft.folderIDs.append(row.id) }
                            } label: {
                                HStack {
                                    Image(systemName: "folder").foregroundStyle(Color(hex: row.value.colorHex))
                                    Text(row.value.name).foregroundStyle(.primary)
                                    Spacer()
                                    let quantity = store.data.quantity(of: draft.id, in: row.id)
                                    if quantity != 0 { Text(Fmt.number(quantity)).foregroundStyle(.secondary) }
                                    if included || quantity != 0 { Image(systemName: "checkmark").fontWeight(.semibold) }
                                }
                                .padding(.leading, CGFloat(row.depth) * 18)
                            }
                        }
                        if store.data.folderTree().isEmpty { Text("No folders yet.").foregroundStyle(.secondary) }
                    }
                }
                tagSection
                systemFieldSection
                itemFieldSection
                Section("Notes") {
                    TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(2...8)
                }
            }
            .navigationTitle(isNew ? "New Item" : "Edit Item")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .bottomAction(isNew ? "Save Item" : "Save Changes", systemImage: "checkmark",
                          isEnabled: !draft.name.trimmingCharacters(in: .whitespaces).isEmpty, action: save)
            .onAppear(perform: load)
            .onChange(of: pickerItems) { _, items in importPhotos(items) }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    if let id = store.addPhoto(image) { draft.photoIDs.append(id) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(item: $scanTarget) { target in
                ScannerSheet(title: "Scan Code") { code in apply(code, to: target) }
            }
        }
    }

    // MARK: Sections

    private var photoSection: some View {
        Section("Photos") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(draft.photoIDs, id: \.self) { id in
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if let image = PhotoStore.shared.image(id, thumbnail: true) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                } else { Color.fieldFill }
                            }
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous))
                            Button { draft.photoIDs.removeAll { $0 == id } } label: {
                                Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .frame(width: 44, height: 44, alignment: .topTrailing)
                            .accessibilityLabel("Remove photo")
                        }
                    }
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 6, matching: .images) {
                        addTile("photo.on.rectangle", "Library")
                    }
                    .buttonStyle(.plain)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { addTile("camera", "Camera") }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func addTile(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3)
            Text(title).font(.caption)
        }
        .foregroundStyle(Color.brandBlue)
        .frame(width: 84, height: 84)
        .background(Color.brandBlue.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous))
    }

    private func codeField(_ title: String, text: Binding<String>, target: ScanTarget) -> some View {
        HStack {
            TextField(title, text: text).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button { scanTarget = target } label: { Image(systemName: "barcode.viewfinder").frame(width: 44, height: 36) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Scan \(title)")
        }
    }

    private var tagSection: some View {
        Section("Tags") {
            let tags = store.data.all(Tag.self).sorted { $0.name.lowercased() < $1.name.lowercased() }
            if !tags.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(tags) { tag in
                        let on = draft.tagIDs.contains(tag.id)
                        Button {
                            if on { draft.tagIDs.removeAll { $0 == tag.id } } else { draft.tagIDs.append(tag.id) }
                        } label: {
                            Text(tag.name)
                                .font(.subheadline)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .padding(.horizontal, 12).frame(minHeight: 34)
                                .background(on ? Color.brandBlue : Color.fieldFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            HStack {
                TextField("New tag", text: $newTagName)
                Button("Add") {
                    let name = newTagName.trimmingCharacters(in: .whitespaces)
                    let tag = Tag(name: name, colorHex: Palette.choices.randomElement() ?? "8E8E93")
                    store.update { $0.save(tag) }
                    draft.tagIDs.append(tag.id)
                    newTagName = ""
                }
                .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder private var systemFieldSection: some View {
        let fields = store.data.all(CustomField.self).sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
        if !fields.isEmpty {
            Section("Custom Fields") {
                ForEach(fields) { field in
                    FieldInput(name: field.name, type: field.type, options: field.options,
                               value: Binding(get: { draft.fieldValues[field.id] ?? "" },
                                              set: { draft.fieldValues[field.id] = $0.isEmpty ? nil : $0 })) {
                        scanTarget = .field(field.id)
                    }
                }
            }
        }
    }

    private var itemFieldSection: some View {
        Section {
            ForEach($draft.itemFields) { $field in
                FieldInput(name: field.name, type: field.type, options: field.options, value: $field.value) {
                    scanTarget = .itemField(field.id)
                }
            }
            .onDelete { draft.itemFields.remove(atOffsets: $0) }
            HStack {
                TextField("Field name", text: $newFieldName)
                Picker("Type", selection: $newFieldType) {
                    ForEach(FieldType.allCases.filter { $0 != .list }, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                Button("Add") {
                    draft.itemFields.append(ItemField(name: newFieldName.trimmingCharacters(in: .whitespaces), type: newFieldType))
                    newFieldName = ""
                }
                .disabled(newFieldName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: { Text("Fields for This Item Only") } footer: {
            Text("System-wide fields are managed under Custom Fields.")
        }
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let item {
            draft = item
        } else {
            draft = Item(name: "")
            initialFolder = folderID
            let code = prefilledCode.trimmingCharacters(in: .whitespaces)
            if !code.isEmpty {
                if code.allSatisfy(\.isNumber) && [8, 12, 13, 14].contains(code.count) { draft.upc = code } else { draft.sku = code }
            }
        }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        pickerItems = []
        Task {
            for entry in items {
                if let data = try? await entry.loadTransferable(type: Data.self), let image = UIImage(data: data),
                   let id = store.addPhoto(image) {
                    draft.photoIDs.append(id)
                }
            }
        }
    }

    private func apply(_ code: String, to target: ScanTarget) {
        switch target {
        case .upc: draft.upc = code
        case .sku: draft.sku = code
        case .serial: draft.serial = code
        case .field(let id): draft.fieldValues[id] = code
        case .itemField(let id):
            if let index = draft.itemFields.firstIndex(where: { $0.id == id }) { draft.itemFields[index].value = code }
        }
    }

    private func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        if draft.unit.trimmingCharacters(in: .whitespaces).isEmpty { draft.unit = "units" }
        let me = store.me
        if isNew {
            var saved = draft
            store.update { saved = $0.addItem(draft, initialQuantity: initialQuantity ?? 0, in: initialFolder, actor: me) }
            onSave(saved)
        } else {
            store.update {
                $0.save(draft)
                $0.log("Edited item “\(draft.name)”", by: me)
            }
            onSave(draft)
        }
        dismiss()
    }
}

/// Input for one typed custom field.
struct FieldInput: View {
    var name: String
    var type: FieldType
    var options: [String]
    @Binding var value: String
    var onScan: () -> Void

    var body: some View {
        switch type {
        case .text:
            LabeledContent(name) { TextField("—", text: $value).multilineTextAlignment(.trailing) }
        case .number, .amount:
            LabeledContent(name) {
                TextField(type == .amount ? "0.00" : "0", text: $value).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
        case .barcode:
            LabeledContent(name) {
                HStack {
                    TextField("—", text: $value).multilineTextAlignment(.trailing).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button(action: onScan) { Image(systemName: "barcode.viewfinder").frame(width: 44, height: 36) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Scan \(name)")
                }
            }
        case .list:
            Picker(name, selection: $value) {
                Text("—").tag("")
                ForEach(options, id: \.self) { Text($0).tag($0) }
                if !value.isEmpty && !options.contains(value) { Text(value).tag(value) }
            }
        case .notes:
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.footnote).foregroundStyle(.secondary)
                TextField("Notes", text: $value, axis: .vertical).lineLimit(1...5)
            }
        }
    }
}

/// System camera for taking an item photo.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
