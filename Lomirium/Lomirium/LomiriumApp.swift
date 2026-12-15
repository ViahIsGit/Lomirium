// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI

/// Entry point for Lomirium by DKLabs — Native Ubuntu Touch Runtime for iOS.
@main
struct LomiriumApp: App {
    @State private var controller = LomiriumRuntimeController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HomeView(controller: controller)
                .fullScreenCover(isPresented: $controller.showGuestSession) {
                    GuestSessionView(controller: controller)
                }
                .sheet(isPresented: $controller.showSetupWizard) {
                    SetupWizardView(controller: controller)
                        .interactiveDismissDisabled(controller.downloadManager.isDownloading || controller.downloadManager.isVerifying)
                }
                .sheet(isPresented: $controller.showSettings) {
                    SettingsView(controller: controller)
                }
                .sheet(isPresented: $controller.showDeveloperTools) {
                    DeveloperToolsView(controller: controller)
                }
                .sheet(isPresented: $controller.showGuestFiles) {
                    GuestFilesSheet(controller: controller)
                }
                .alert(
                    "Lomirium",
                    isPresented: Binding(
                        get: { controller.bannerMessage != nil },
                        set: { if !$0 { controller.bannerMessage = nil } }
                    )
                ) {
                    Button("OK", role: .cancel) {
                        controller.bannerMessage = nil
                    }
                } message: {
                    Text(controller.bannerMessage ?? "")
                }
                .onChange(of: scenePhase) { _, newPhase in
                    controller.handleScenePhaseChange(newPhase)
                }
        }
    }
}
