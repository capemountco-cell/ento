import SwiftUI
import EntoCore

/// First launch: a welcome screen, then one focused screen per way in.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    enum Step { case welcome, create, join, link }
    /// What a new inventory starts with.
    enum Starter: Hashable { case sample(SampleData.Kind), empty }

    @State private var step = Step.welcome
    @State private var name = ""
    @State private var inventoryName = ""
    @State private var code = ""
    @State private var starter = Starter.sample(.cafe)
    @State private var sync = true
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var hasName: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var cleanCode: String { code.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            switch step {
            case .welcome: welcome
            case .create: create
            case .join: join
            case .link: link
            }
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground))
        .animation(.easeInOut(duration: 0.2), value: step)
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.brandBlue, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text("Ento").font(.title2.weight(.bold))
            }
            .padding(.top, 28)
            .accessibilityElement(children: .combine)

            VStack(spacing: 0) {
                exampleRow("Espresso Beans - House Blend", place: "Espresso Bar", quantity: "18", level: .ok)
                Divider().padding(.leading, 14)
                exampleRow("Bourbon - Buffalo Trace", place: "Back Bar", quantity: "3", level: .low)
                Divider().padding(.leading, 14)
                exampleRow("Oat Milk - Barista Edition", place: "Walk-in Fridge", quantity: "0", level: .out)
            }
            .background(Color.fieldFill.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .padding(.top, 28)
            .accessibilityHidden(true)

            Spacer(minLength: 24)

            Text("Know what you have, and where it is.")
                .font(.system(size: 34, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("Count stock, scan barcodes and get told before you run out. Works offline and stays in step with your team.")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.top, 10)

            VStack(spacing: 10) {
                Button("Create an inventory") { go(.create) }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Join with a code") { go(.join) }
                    .buttonStyle(SecondaryButtonStyle())
                Button { go(.link) } label: {
                    Label("Link this device to my iPhone", systemImage: "qrcode")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .tint(.primary)
            }
            .padding(.top, 24)

            Text("No account or password needed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
    }

    private func exampleRow(_ title: String, place: String, quantity: String, level: StockLevel) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(place).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(quantity)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(level == .ok ? Color.primary : level.color)
                .padding(.horizontal, 10)
                .frame(minWidth: 36, minHeight: 28)
                .background(level == .ok ? Color.fieldFill : level.color.opacity(0.16), in: Capsule())
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 60)
    }

    // MARK: Create

    private var create: some View {
        form(title: "Create an inventory", subtitle: "You will be the owner. Invite your team afterwards.",
             action: "Create inventory", enabled: hasName, submit: submitCreate) {
            labelled("Your name") { field("e.g. Alex Rivera", text: $name, capitalization: .words) }
            labelled("Inventory name") {
                field(defaultInventoryName, text: $inventoryName, capitalization: .words)
            }
            labelled("Start with") {
                VStack(spacing: 8) {
                    ForEach(SampleData.Kind.allCases, id: \.self) { kind in
                        starterRow(.sample(kind), title: "\(kind.title) test inventory", detail: kind.summary,
                                   symbol: kind == .cafe ? "cup.and.saucer" : "wineglass")
                    }
                    starterRow(.empty, title: "Empty inventory", detail: "Add your own items from scratch", symbol: "square.dashed")
                }
            }
            Toggle(isOn: $sync) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync and share with a team").font(.body)
                    Text(sync ? "Backed up to the cloud so teammates and your other devices can join."
                              : "Everything stays on this device. You can turn sync on later.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .tint(.brandBlue)
            .frame(minHeight: 56)
            .padding(.top, 4)
        }
    }

    private var defaultInventoryName: String {
        if case .sample(let kind) = starter { return kind.inventoryName }
        return "e.g. Main Stockroom"
    }

    private func starterRow(_ value: Starter, title: String, detail: String, symbol: String) -> some View {
        let selected = starter == value
        return Button { starter = value } label: {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, color: nil, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? AnyShapeStyle(Color.brandBlue) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 60)
            .background(Color.fieldFill.opacity(selected ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.brandBlue, lineWidth: selected ? 2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Join

    private var join: some View {
        form(title: "Join with a code", subtitle: "Ask an owner or admin for the code shown under Team in their app.",
             action: "Join inventory", enabled: hasName && cleanCode.count == 6, submit: submitJoin) {
            labelled("Join code") {
                TextField("ABC123", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .font(.system(size: 30, weight: .bold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 72)
                    .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: code) { _, new in
                        let cleaned = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6))
                        if cleaned != new { code = cleaned }
                    }
            }
            labelled("Your name") { field("e.g. Alex Rivera", text: $name, capitalization: .words) }
            Text("You join as a Member. An owner or admin can change your role.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Link

    private var link: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heading("Link this device", "Open Ento on the device you already use, go to Team, tap Link a Device and scan this code. "
                            + "This device then opens the same inventory as you, with the same role.")
                    LinkCodeView()
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
            backBar
        }
    }

    // MARK: Building blocks

    private func form<Content: View>(title: String, subtitle: String, action: String, enabled: Bool,
                                     submit: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heading(title, subtitle)
                    content()
                    if let error {
                        Text(error).font(.footnote.weight(.medium)).foregroundStyle(Color.alarm)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 4) {
                Button(action: submit) {
                    if working { ProgressView().tint(.white) } else { Text(action) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!enabled || working)
                backButton
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(.bar)
        }
    }

    private var backBar: some View {
        backButton
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(.bar)
    }

    /// Back sits at the bottom, next to the main button, so one hand reaches both.
    private var backButton: some View {
        Button { go(.welcome) } label: {
            Label("Back", systemImage: "chevron.left")
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .tint(.primary)
    }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 30, weight: .bold))
            Text(subtitle).font(.body).foregroundStyle(.secondary)
        }
        .padding(.top, 20)
        .padding(.bottom, 4)
    }

    private func labelled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold))
            content()
        }
    }

    private func field(_ prompt: String, text: Binding<String>, capitalization: TextInputAutocapitalization) -> some View {
        TextField(prompt, text: text)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .focused($focused)
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func go(_ next: Step) {
        focused = false
        error = nil
        step = next
    }

    // MARK: Actions

    private func submitCreate() {
        focused = false
        var sample: SampleData.Kind?
        if case .sample(let kind) = starter { sample = kind }
        let typed = inventoryName.trimmingCharacters(in: .whitespaces)
        store.startNewInventory(name: name.trimmingCharacters(in: .whitespaces),
                                inventoryName: typed.isEmpty ? (sample?.inventoryName ?? "") : typed,
                                sample: sample, sync: sync)
    }

    private func submitJoin() {
        focused = false
        error = nil
        working = true
        Task {
            do {
                try await store.joinInventory(name: name.trimmingCharacters(in: .whitespaces), code: cleanCode)
            } catch let failure as API.Failure {
                error = failure.message
            } catch {
                self.error = "Couldn’t reach the server. Check your connection and try again."
            }
            working = false
        }
    }
}
