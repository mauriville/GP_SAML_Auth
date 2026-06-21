import SwiftUI
import WebKit

struct SAMLWebViewWindow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        WebView(webView: model.webView)
            .frame(minWidth: 500, minHeight: 500)
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Close SAML Login") {
                        NSApplication.shared.keyWindow?.close()
                    }
                }
            }
    }
}
