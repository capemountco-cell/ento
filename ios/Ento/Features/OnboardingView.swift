import SwiftUI
import EntoCore

struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    enum Mode: String, CaseIterable { case create = "New Inventory", join = "Join a Team", link = "Link Device" }

    @State private var mode = Mode.create
    @State private var name = ""
    @State private var inventoryName = ""
    @State private var code = ""
    @State private var withSample = true
    @State private var sync = true
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var canContinue: Bool {
        let hasName = !name.trimmingCharacters(in: .whitespaces).isEmpty
        return hasName && (mode == .create || code.trimmingCharacters(in: .whitespaces).count == 6) && !working
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Manage").foregroundStyle(Color.brandBlue)
                    Text("Your")
                    Text("Inventory")
                }
                .font(.system(size: 46, weight: .heavy))
                .padding(.top, 36)

                Text("Track stock across folders, locations and lists. Works offline and syncs with your team.")
                    .font(.body)
                    .foregroundStyle(.secondary)

                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if mode == .link {
                    Text("Already use Ento on another device? Link this one to open the same inventory as you, with the same role.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    LinkCodeView()
                }

                if mode != .link {
                VStack(spacing: 12) {
                    field("Your name", text: $name, capitalization: .words)
                    if mode == .create {
                        field("Inventory name (e.g. Main Stockroom)", text: $inventoryName, capitalization: .words)
                    } else if mode == .join {
                        field("6-character join code", text: $code, capitalization: .characters)
                            .font(.body.monospaced())
                    }
                }

                if mode == .create {
                    VStack(spacing: 0) {
                        Toggle("Start with a sample inventory", isOn: $withSample)
                            .frame(minHeight: 44)
                        Divider()
                        Toggle("Sync and share with a team", isOn: $sync)
                            .frame(minHeight: 44)
                    }
                    .tint(.brandBlue)
                    .card(padding: 12)
                    Text(sync ? "Your inventory is saved on this device first and backed up to the cloud so teammates can join with a code."
                              : "Everything stays on this device. You can turn sync on later in Settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if mode == .join {
                    Text("Ask an owner or admin for the join code shown under Team in their app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let error {
                    Text(error).font(.footnote).foregroundStyle(Color.negative)
                }

                Button(action: submit) {
                    if working { ProgressView().tint(.white) } else { Text(mode == .create ? "Get Started" : "Join Inventory") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canContinue)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemBackground))
    }

    private func field(_ prompt: String, text: Binding<String>, capitalization: TextInputAutocapitalization) -> some View {
        TextField(prompt, text: text)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .focused($focused)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func submit() {
        focused = false
        error = nil
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .create:
            store.startNewInventory(name: trimmed, inventoryName: inventoryName.trimmingCharacters(in: .whitespaces),
                                    withSample: withSample, sync: sync)
        case .link:
            break
        case .join:
            working = true
            Task {
                do {
                    try await store.joinInventory(name: trimmed, code: code.trimmingCharacters(in: .whitespaces))
                } catch let failure as API.Failure {
                    error = failure.message
                } catch {
                    self.error = "Couldn’t reach the server. Check your connection and try again."
                }
                working = false
            }
        }
    }
}
