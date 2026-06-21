import SwiftUI
import WebKit

struct DetailView: View {
    @ObservedObject var model: AppModel

    private var artifactSections: [(domain: String, artifacts: [ArtifactRecord])] {
        model.artifactGroups.map { ($0.domain, $0.artifacts) }
    }

    var body: some View {
        VStack(spacing: 0) {
            WebView(webView: model.webView)

            Divider()

            HStack {
                Text("Artifacts")
                    .font(.headline)
                Spacer()
                if let artifact = model.selectedArtifact {
                    Text("Selected: \(artifact.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("Copy Selected Value") {
                        model.copyText(artifact.value)
                    }
                }
            }
            .padding([.horizontal, .top])

            Text("Recommended artifacts for OpenConnect are only exact `prelogin-cookie` and `portal-userauthcookie`. Unproven token-like values are classified as `unknown-token`.")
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
                sections: artifactSections,
                onSelect: model.selectArtifact,
                onCopy: model.copyText
            )
        }
    }
}

struct WebView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
    }
}

struct ArtifactListView: View {
    let sections: [(domain: String, artifacts: [ArtifactRecord])]
    let onSelect: (ArtifactRecord) -> Void
    let onCopy: (String) -> Void

    var body: some View {
        List {
            ForEach(sections, id: \.domain) { section in
                Section(section.domain) {
                    ForEach(section.artifacts) { artifact in
                        ArtifactRow(artifact: artifact, onSelect: onSelect, onCopy: onCopy)
                    }
                }
            }
        }
    }
}

struct ArtifactBadge: View {
    let artifact: ArtifactRecord

    var body: some View {
        if let label = artifact.candidateLabel {
            Text(label)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(artifact.badgeColor.opacity(0.15))
                .clipShape(Capsule())
        }
    }
}

struct ArtifactRow: View {
    let artifact: ArtifactRecord
    let onSelect: (ArtifactRecord) -> Void
    let onCopy: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.name)
                        .font(.headline)
                    TextField("Artifact value", text: .constant(artifact.value), axis: .vertical)
                        .font(.system(.caption, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                }
                Spacer()
                ArtifactBadge(artifact: artifact)
            }

            Text("Source: \(artifact.source.rawValue) | URL: \(artifact.sourceURL) | Captured: \(artifact.capturedAt.formatted(date: .omitted, time: .standard)) | Phase: \(artifact.isAfterSAMLCompletion ? "after SAML" : "before SAML")")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Select") {
                    onSelect(artifact)
                }
                .buttonStyle(.bordered)

                Button("Copy") {
                    onCopy(artifact.value)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }
}
