// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI

/// Entry point for Lomirium by DKLabs — Native Ubuntu Touch Runtime for iOS.
@main
struct LomiriumApp: App {
    @State private var controller: LomiriumRuntimeController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        MetalShaderCache.removeIfBloatedBeforeFirstUse()
        MesaShaderCache.configureBeforeFirstUse()
        _controller = State(initialValue: LomiriumRuntimeController())
    }

    var body: some Scene {
        WindowGroup {
            HomeView(controller: controller)
                .fullScreenCover(isPresented: $controller.showGuestSession) {
                    GuestSessionView(controller: controller)
                }
                .sheet(
                    item: $controller.activeHomeSheet,
                    onDismiss: { controller.handleHomeSheetDismissed() }
                ) { sheet in
                    switch sheet {
                    case .setupWizard:
                        SetupWizardView(controller: controller)
                            .interactiveDismissDisabled(
                                controller.downloadManager.isDownloading
                                    || controller.downloadManager.isVerifying
                                    || controller.isStorageOperationBusy
                            )
                    case .settings:
                        SettingsView(controller: controller)
                    case .developerTools:
                        DeveloperToolsView(controller: controller)
                    case .guestFiles:
                        GuestFilesSheet(controller: controller)
                    }
                }
                .alert(
                    "Lomirium",
                    isPresented: Binding(
                        get: { !controller.showGuestSession && controller.bannerMessage != nil },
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
