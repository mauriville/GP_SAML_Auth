import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: AccountStore
    @Binding var showNavLog: Bool
    @Binding var showArtifacts: Bool
    @Environment(\ .openWindow) private var openWindow
    @State private var editableCommand = ""
    @State private var selectedCommandKind = OpenConnectCommandKind.preloginCookie

    private func refreshEditableCommand() {
        editableCommand = model.generatedCommand(for: selectedCommandKind)
    }

    private var artifactSignature: String {
        model.artifactGroups
            .flatMap(\ .artifacts)
            .map { "\($0.domain)|\($0.name)|\($0.value)|\($0.source.rawValue)|\($0.sourceURL)" }
            .joined(separator: "||")
    }

    var body: some View {
        NavigationSplitView {
            AccountSidebar(store: store, model: model)
        } detail: {
            SidebarView(
                model: model,
                store: store,
                editableCommand: $editableCommand,
                selectedCommandKind: $selectedCommandKind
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
        .onAppear {
            refreshEditableCommand()
        }
        .onChange(of: model.selectedArtifact) { _, _ in
            refreshEditableCommand()
        }
        .onChange(of: model.portal) { _, _ in
            refreshEditableCommand()
        }
        .onChange(of: model.samlUsername) { _, _ in
            refreshEditableCommand()
        }
        .onChange(of: artifactSignature) { _, _ in
            refreshEditableCommand()
        }
        .onChange(of: selectedCommandKind) { _, _ in
            refreshEditableCommand()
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
