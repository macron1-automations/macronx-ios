import SwiftUI

struct SettingsSheet: View {
    @Environment(MacronXStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var endpointText: String = ""
    @State private var tokenText: String = ""
    @State private var showToken = false
    @State private var testStatus: TestStatus = .idle
    @State private var isSaving = false

    enum TestStatus: Equatable {
        case idle
        case testing
        case success(ConnectionTestResult)
        case failure(String)
    }

    private var normalizedPreview: String {
        EndpointConfig.normalizeURL(endpointText)
    }

    private var isValidEndpoint: Bool {
        EndpointConfig.isValidEndpoint(endpointText)
    }

    private var hasTokenInput: Bool {
        !tokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canTest: Bool {
        isValidEndpoint && hasTokenInput && testStatus != .testing
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://localhost:3000", text: $endpointText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .onChange(of: endpointText) { _, _ in
                            if testStatus != .idle { testStatus = .idle }
                        }

                    if !endpointText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: isValidEndpoint ? "link" : "exclamationmark.circle")
                                .foregroundStyle(isValidEndpoint ? Color.secondary : Color.red)
                            Text(isValidEndpoint ? normalizedPreview : "Enter a valid host (e.g. http://192.168.1.10:3000)")
                                .font(.caption)
                                .foregroundStyle(isValidEndpoint ? Color.secondary : Color.red)
                                .textSelection(.enabled)
                        }
                    }
                } header: {
                    Text("MacronX Server Endpoint")
                } footer: {
                    Text("Both HTTP and HTTPS hosts are supported, including local network addresses. Trailing `/api/v1` is stripped automatically.")
                }

                Section {
                    HStack(spacing: 8) {
                        Group {
                            if showToken {
                                TextField("Bearer API token", text: $tokenText)
                            } else {
                                SecureField("Bearer API token", text: $tokenText)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onChange(of: tokenText) { _, _ in
                            if testStatus != .idle { testStatus = .idle }
                        }

                        Button {
                            showToken.toggle()
                        } label: {
                            Image(systemName: showToken ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showToken ? "Hide API token" : "Reveal API token")
                    }

                    Button {
                        Task { await runConnectionTest() }
                    } label: {
                        HStack {
                            Label("Test Connection", systemImage: "antenna.radiowaves.left.and.right")
                            Spacer()
                            if testStatus == .testing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(!canTest)

                    testStatusRow
                } header: {
                    Text("Authentication")
                } footer: {
                    Text("Stored securely in the device Keychain and sent as `Authorization: Bearer <token>` to the configured server origin.")
                }

                Section {
                    ForEach(store.savedHosts, id: \.self) { host in
                        Button {
                            endpointText = host
                            testStatus = .idle
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(EndpointConfig.displayHost(for: host))
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(host)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if EndpointConfig.normalizeURL(store.baseURL) == host {
                                    Text("Active")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.green)
                                }
                                if EndpointConfig.normalizeURL(endpointText) == host {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if !EndpointConfig.defaultPresetHosts.contains(host) {
                                Button {
                                    store.removeHost(host)
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    }
                } header: {
                    Text("Saved Endpoints")
                }

                Section {
                    Button("Reset to Default (localhost:3000)") {
                        endpointText = EndpointConfig.defaultHost
                        testStatus = .idle
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveAndReconnect() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!isValidEndpoint || isSaving)
                }
            }
            .onAppear {
                endpointText = store.baseURL
                tokenText = store.apiToken
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var testStatusRow: some View {
        switch testStatus {
        case .idle, .testing:
            EmptyView()
        case .success(let result):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connected")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                    Text("\(result.inboxCount) inbox item\(result.inboxCount == 1 ? "" : "s") · \(result.tagCount) tag\(result.tagCount == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .failure(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func runConnectionTest() async {
        testStatus = .testing
        let result = await store.testConnection(to: endpointText, token: tokenText)
        switch result {
        case .success(let stats):
            testStatus = .success(stats)
        case .failure(let error):
            testStatus = .failure(error.localizedDescription)
        }
    }

    private func saveAndReconnect() async {
        isSaving = true
        defer { isSaving = false }
        await store.applySettings(endpoint: endpointText, token: tokenText)
        dismiss()
    }
}
