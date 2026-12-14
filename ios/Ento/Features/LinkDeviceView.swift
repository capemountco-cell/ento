import SwiftUI
import EntoCore

/// Shown on a new device: a QR code another signed-in device scans to link
/// this one to the same inventory, as the same person.
struct LinkCodeView: View {
    @Environment(AppStore.self) private var store
    @State private var offer: PairingOffer?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 16) {
            Group {
                if let offer, let image = LabelRenderer.codeImage(offer.payload, type: .qr) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityLabel("Link code")
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.fieldFill)
                        .overlay { if problem == nil { ProgressView() } }
                }
            }
            .frame(width: 240, height: 240)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))

            if let problem {
                Text(problem).font(.footnote).foregroundStyle(Color.negative).multilineTextAlignment(.center)
                Button("Try Again") { self.problem = nil; offer = nil }
                    .frame(minHeight: 44)
            } else {
                HStack(spacing: 8) {
                    Circle().fill(Color.positive).frame(width: 8, height: 8)
                    Text("Waiting for your other device").font(.subheadline).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                step(1, "Open Ento on a device that already has your inventory.")
                step(2, "Go to More, then Team, then Link a Device.")
                step(3, "Point its camera at this code.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 14)
        }
        .frame(maxWidth: .infinity)
        .task(id: offer == nil && problem == nil) { await run() }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.brandBlue)
                .frame(width: 24, height: 24)
                .background(Color.brandBlue.opacity(0.12), in: Circle())
            Text(text).font(.subheadline)
        }
    }

    /// Gets a code, then checks every two seconds whether it was scanned.
    /// Codes last five minutes; a fresh one replaces an expired one.
    private func run() async {
        guard problem == nil else { return }
        while !Task.isCancelled {
            do {
                let current: PairingOffer
                if let offer, offer.expires > Date().addingTimeInterval(5) {
                    current = offer
                } else {
                    current = try await store.startPairing()
                    offer = current
                }
                try await Task.sleep(nanoseconds: 2_000_000_000)
                switch try await store.checkPairing(current) {
                case .linked: return
                case .expired: offer = nil
                case .pending: break
                }
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                problem = "Couldn’t reach the server. Check your connection."
                return
            }
        }
    }
}

/// Shown under Team on a signed-in device: scan the code on a new device to link it.
struct LinkDeviceCard: View {
    @Environment(AppStore.self) private var store
    @State private var scanning = false
    @State private var pending: Scanned?
    @State private var working = false

    private struct Scanned: Identifiable {
        let id: String
        let token: String
        let deviceName: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Link a Device", systemImage: "qrcode.viewfinder").font(.headline)
            Text("Use Ento on your Mac, iPad or another iPhone as you, with the same role. On that device choose Link Device on the welcome screen, then scan its code here.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                scanning = true
            } label: {
                if working { ProgressView().tint(.white) } else { Text("Scan Code") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(working)
        }
        .card(padding: 16)
        .fullScreenCover(isPresented: $scanning) {
            ScannerSheet(title: "Link a Device") { code in
                // Let the scanner finish closing before the confirmation appears.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let link = PairingOffer.parse(code) {
                        pending = Scanned(id: link.id, token: link.token, deviceName: link.deviceName)
                    } else {
                        store.banner = "That isn’t an Ento link code."
                    }
                }
            }
        }
        .alert("Link this \(pending?.deviceName ?? "device")?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { link in
            Button("Link") { approve(link) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It will open “\(store.profile.teamName)” as \(store.me.name) (\(store.role.title)) and stay in sync with this device.")
        }
    }

    private func approve(_ link: Scanned) {
        working = true
        Task {
            do {
                let name = try await store.approvePairing(id: link.id, token: link.token)
                store.banner = "\(name) linked. It will finish setting up in a moment."
                store.update { $0.log("Linked a device (\(name))", by: store.me) }
            } catch let failure as API.Failure {
                store.banner = failure.message
            } catch {
                store.banner = "Couldn’t reach the server. Check your connection and try again."
            }
            working = false
        }
    }
}
