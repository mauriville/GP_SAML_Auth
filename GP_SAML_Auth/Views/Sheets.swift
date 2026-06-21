import SwiftUI

struct NavigationLogSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\ .dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Navigation Log")
                    .font(.headline)
                Spacer()
                Button("Copy") {
                    model.copyText(model.navigationLog.joined(separator: "\n"))
                }
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            ScrollView {
                Text(model.navigationLog.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
        .frame(minWidth: 600, idealWidth: 700, minHeight: 400, idealHeight: 500)
    }
}

struct ArtifactsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\ .dismiss) private var dismiss

    private var sections: [(domain: String, artifacts: [ArtifactRecord])] {
        model.artifactGroups.map { ($0.domain, $0.artifacts) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Artifacts")
                    .font(.headline)
                Spacer()
                if let artifact = model.selectedArtifact {
                    Text("Selected: \(artifact.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Copy Value") {
                        model.copyText(artifact.value)
                    }
                }
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            Text("Recommended artifacts: exact `prelogin-cookie` and `portal-userauthcookie`. Unproven token-like values are classified as `unknown-token`.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)

            if model.selectedArtifact?.isPreferredOpenConnectArtifact == false {
                Text("Selected artifact is not `prelogin-cookie` or `portal-userauthcookie`.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal)
                    .padding(.top, 4)
            }

            ArtifactListView(
                sections: sections,
                onSelect: model.selectArtifact,
                onCopy: model.copyText
            )
        }
        .frame(minWidth: 600, idealWidth: 700, minHeight: 400, idealHeight: 500)
    }
}
