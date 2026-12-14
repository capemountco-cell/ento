import SwiftUI
import PDFKit
import EntoCore

struct ReportsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("reportPaper") private var paperRaw = PaperSize.usLetter.rawValue
    @State private var configuring: ReportKind?

    private var paper: PaperSize { PaperSize(rawValue: paperRaw) ?? .usLetter }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ScreenHeader(title: "Reports", subtitle: "Export PDF & CSV")
                    .padding(.bottom, 10)
                Text("PAGE OPTION").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4)
                Menu {
                    Picker("Paper", selection: $paperRaw) {
                        Text("US Letter").tag(PaperSize.usLetter.rawValue)
                        Text("A4").tag(PaperSize.a4.rawValue)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Default").font(.body.weight(.medium)).foregroundStyle(.primary)
                            Text(paper.title).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.tertiary)
                    }
                    .card()
                }
                Text("Sets the page size for PDF reports. The company name in the header comes from Settings.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)

                Text("REPORTS").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4).padding(.top, 14)
                VStack(spacing: 0) {
                    ForEach(ReportKind.allCases) { kind in
                        Button { configuring = kind } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "doc.text.fill").foregroundStyle(Color.brandBlue).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text(kind.summary).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 10)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if kind != ReportKind.allCases.last { Divider().padding(.leading, 38) }
                    }
                }
                .card(padding: 14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .sheet(item: $configuring) { ReportSheet(kind: $0, paper: paper).tint(.brandBlue) }
    }
}

struct ReportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var kind: ReportKind
    var paper: PaperSize

    enum Scope: String, CaseIterable { case all = "All Items", low = "Low Stock", out = "Out of Stock", flagged = "Flagged" }
    @State private var scope = Scope.all
    @State private var pdf: Data?
    @State private var shared: SharedFile?
    @State private var showFilters = false
    @State private var filter = ItemFilter()

    private var effectiveFilter: ItemFilter {
        var f = filter
        switch scope {
        case .all: break
        case .low: f.lowStock = true
        case .out: f.outOfStock = true
        case .flagged: f.flagged = true
        }
        return f
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Scope.allCases, id: \.self) { option in
                            Button { scope = option } label: {
                                Text(option.rawValue)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(scope == option ? Color.white : Color.primary)
                                    .padding(.horizontal, 12).frame(minHeight: 36)
                                    .background(scope == option ? Color.brandBlue : Color.fieldFill, in: Capsule())
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                        Button { showFilters = true } label: {
                            Label(filter.isEmpty ? "More" : "More · \(filter.activeCount)", systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                .padding(.horizontal, 12).frame(minHeight: 36)
                                .background(Color.fieldFill, in: Capsule())
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                }
                if let pdf {
                    PDFPreview(data: pdf).ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { export(pdf: true) } label: { Label("Share PDF", systemImage: "doc.richtext") }
                        Button { export(pdf: false) } label: { Label("Share CSV", systemImage: "tablecells") }
                        Button { if let pdf { Exporter.print(pdf, jobName: kind.title) } } label: { Label("Print", systemImage: "printer") }
                    } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export")
                }
            }
            .task(id: effectiveFilter) { render() }
            .sheet(isPresented: $showFilters) { FiltersSheet(filter: $filter) }
            .sheet(item: $shared) { ShareSheet(url: $0.url) }
        }
    }

    private func render() {
        let table = store.data.report(kind, filter: effectiveFilter)
        if kind == .itemCards {
            pdf = ReportRenderer.cardsPDF(items: store.data.items(filter: effectiveFilter), data: store.data, paper: paper, subtitle: table.subtitle)
        } else {
            pdf = ReportRenderer.tablePDF(table, paper: paper)
        }
    }

    private func export(pdf wantsPDF: Bool) {
        let stamp = Date().formatted(.iso8601.year().month().day())
        if wantsPDF {
            guard let pdf else { return }
            shared = Exporter.write(pdf, name: "\(kind.title) \(stamp).pdf").map(SharedFile.init)
        } else {
            let csv = store.data.report(kind, filter: effectiveFilter).csv
            // A byte-order mark makes spreadsheet apps read UTF-8 correctly.
            shared = Exporter.write(Data("\u{FEFF}".utf8) + Data(csv.utf8), name: "\(kind.title) \(stamp).csv").map(SharedFile.init)
        }
    }
}

struct PDFPreview: UIViewRepresentable {
    var data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .secondarySystemBackground
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        view.document = PDFDocument(data: data)
    }
}
