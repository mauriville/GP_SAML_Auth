import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: AccountStore
    let editableCommand: String
    @Binding var selectedCommandKind: OpenConnectCommandKind
    @Binding var selectedAccountID: UUID?
    @State private var showSaveAlert = false
    @State private var saveLabel = ""

    private var hasSelection: Bool {
        selectedAccountID != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Portal") {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("Portal", text: $model.portal)
                            .textFieldStyle(.roundedBorder)

                        TextField("SAML Username", text: $model.samlUsername)
                            .textFieldStyle(.roundedBorder)

                        if model.samlUsername.isEmpty {
                            Text("OpenConnect usually needs the SAML username. Capture `saml-username` or enter your corporate email manually.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        HStack {
                            Button("Prelogin") {
                                Task {
                                    await model.runPrelogin()
                                }
                            }
                            .disabled(model.isLoading)

                            if model.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                            }

                            Spacer()

                            Button("Save") {
                                saveLabel = ""
                                showSaveAlert = true
                            }
                            .disabled(model.portal.isEmpty)

                            if hasSelection {
                                Button("Delete", role: .destructive) {
                                    if let selectedAccountID,
                                       let account = store.accounts.first(where: { $0.id == selectedAccountID }) {
                                        store.remove(account)
                                        self.selectedAccountID = nil
                                        DispatchQueue.main.async {
                                            model.portal = ""
                                            model.samlUsername = ""
                                        }
                                    }
                                }
                                .tint(.red)
                            }
                        }

                        if let errorMessage = model.errorMessage {
                            Text(errorMessage)
                                .foregroundStyle(.red)
                                .font(.callout)
                        }
                    }
                }
                .alert("Save Account", isPresented: $showSaveAlert) {
                    TextField("Label", text: $saveLabel)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") {
                        store.add(label: saveLabel, portal: model.portal, email: model.samlUsername)
                    }
                    .disabled(saveLabel.isEmpty)
                } message: {
                    Text("Enter a name for this account.")
                }

                GroupBox("Prelogin Response") {
                    LabeledContent("Status", value: model.prelogin.status.ifEmpty("-"))
                    LabeledContent("Browser", value: model.prelogin.samlDefaultBrowser.ifEmpty("-"))
                    LabeledContent("Auth Method", value: model.prelogin.samlAuthMethod.ifEmpty("-"))
                    LabeledContent("Region", value: model.prelogin.region.ifEmpty("-"))
                    LabeledContent("Reference ID", value: model.prelogin.referenceID.ifEmpty("-"))
                    LabeledContent("SAML Auth Status", value: model.prelogin.samlAuthStatus.ifEmpty("-"))
                    LabeledContent("SAML SLO", value: model.prelogin.samlSLO.ifEmpty("-"))
                    LabeledContent("Captured SAML Username", value: model.capturedSAMLUsername.ifEmpty("-"))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Decoded SAML URL")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextField("Decoded SAML URL", text: $model.decodedSAMLURLText, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                GroupBox("OpenConnect Command") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Generated only. Not executed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Picker("Command Type", selection: $selectedCommandKind) {
                            Text("Prelogin Cookie").tag(OpenConnectCommandKind.preloginCookie)
                            Text("Portal Userauth").tag(OpenConnectCommandKind.portalUserauthCookie)
                            Text("Legacy Cookie").tag(OpenConnectCommandKind.legacyCookieOnStdin)
                        }
                        .pickerStyle(.segmented)

                        if selectedCommandKind == .legacyCookieOnStdin {
                            Text("Legacy only. Not recommended for this portal.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        if !model.commandWarning.isEmpty {
                            Text(model.commandWarning)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        TextField(
                            "Generated command",
                            text: Binding(
                                get: { editableCommand },
                                set: { _ in }
                            ),
                            axis: .vertical
                        )
                            .font(.system(.body, design: .monospaced))
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            Button("Copy prelogin-cookie command") {
                                model.copyText(model.generatedCommand(for: .preloginCookie))
                            }

                            Button("Copy portal-userauthcookie command") {
                                model.copyText(model.generatedCommand(for: .portalUserauthCookie))
                            }

                            Button("Copy legacy cookie-on-stdin command") {
                                model.copyText(model.generatedCommand(for: .legacyCookieOnStdin))
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }
}
