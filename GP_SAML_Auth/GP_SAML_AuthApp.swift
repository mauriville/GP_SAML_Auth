//
//  GP_SAML_AuthApp.swift
//  GP_SAML_Auth
//
//  Created by Mauricio Villegas on 20/6/26.
//

import SwiftUI

@main
struct GP_SAML_AuthApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var store = AccountStore()
    @State private var showNavLog = false
    @State private var showArtifacts = false

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, store: store, showNavLog: $showNavLog, showArtifacts: $showArtifacts)
                .sheet(isPresented: $showNavLog) {
                    NavigationLogSheet(model: model)
                }
                .sheet(isPresented: $showArtifacts) {
                    ArtifactsSheet(model: model)
                }
        }

        Window("SAML Login", id: "saml-webview") {
            SAMLWebViewWindow(model: model)
        }
        .windowResizability(.contentSize)
    }
}
