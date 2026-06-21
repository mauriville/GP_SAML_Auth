import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()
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
            SidebarView(
                model: model,
                editableCommand: $editableCommand,
                selectedCommandKind: $selectedCommandKind
            )
        } detail: {
            DetailView(model: model)
        }
        .frame(minWidth: 1320, minHeight: 800)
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
    }
}

#Preview {
    ContentView()
}
