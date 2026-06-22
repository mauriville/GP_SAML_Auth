import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: AccountStore
    @Binding var showNavLog: Bool
    @Binding var showArtifacts: Bool
    @Environment(\ .openWindow) private var openWindow
    @State private var selectedCommandKind = OpenConnectCommandKind.preloginCookie
    @State private var selectedAccountID: UUID?

    private var artifactSignature: String {
        model.artifactGroups
            .flatMap(\ .artifacts)
            .map { "\($0.domain)|\($0.name)|\($0.value)|\($0.source.rawValue)|\($0.sourceURL)" }
            .joined(separator: "||")
    }

    private var editableCommand: String {
        _ = artifactSignature
        return model.generatedCommand(for: selectedCommandKind)
    }

    var body: some View {
        NavigationSplitView {
            AccountSidebar(store: store, model: model, selectedAccountID: $selectedAccountID)
        } detail: {
            SidebarView(
                model: model,
                store: store,
                editableCommand: editableCommand,
                selectedCommandKind: $selectedCommandKind,
                selectedAccountID: $selectedAccountID
            )
            .frame(minWidth: 440, minHeight: 720)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        openWindow(id: "saml-webview")
                    } label: {
                        Label("SAML Login", systemImage: "globe")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showArtifacts = true
                    } label: {
                        Label("Artifacts", systemImage: "list.bullet.rectangle")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showNavLog = true
                    } label: {
                        Label("Navigation Log", systemImage: "text.alignleft")
                    }
                }
            }
        }
        .frame(minWidth: 700, minHeight: 720)
        .onChange(of: selectedAccountID) { _, id in
            if let id,
               let account = store.accounts.first(where: { $0.id == id }) {
                DispatchQueue.main.async {
                    model.apply(account: account)
                }
            } else {
                DispatchQueue.main.async {
                    model.portal = ""
                    model.samlUsername = ""
                }
            }
        }
        .onChange(of: store.accounts) { _, accounts in
            if let selectedAccountID,
               !accounts.contains(where: { $0.id == selectedAccountID }) {
                self.selectedAccountID = nil
            }
        }
        .onChange(of: model.shouldOpenSAMLWindow) { _, shouldOpen in
            if shouldOpen {
                openWindow(id: "saml-webview")
            }
        }
    }
}

#Preview {
    ContentView(model: AppModel(), store: AccountStore(), showNavLog: .constant(false), showArtifacts: .constant(false))
}
