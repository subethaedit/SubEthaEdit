//  SubEthaEditApp.swift
//  SubEthaEdit-iOS

import SwiftUI

@main
struct SubEthaEditApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ConnectionsView()
                .environment(model)
                .onOpenURL { url in
                    model.open(url)
                }
                .alert("Can’t Connect", isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.alertMessage ?? "")
                }
        }
    }
}
