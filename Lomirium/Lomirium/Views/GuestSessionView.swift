// SPDX-License-Identifier: GPL-2.0-or-later

import GuestHostCore
import SwiftUI
import LomiriumCore

/// Fullscreen live Ubuntu Touch guest display powered by `GuestDisplayView` (Metal +
/// 10-finger multitouch + virtual keyboard + Bluetooth keyboard/mouse/trackpad),
/// preserving original unmodified Lomiri inside the guest framebuffer while offering
/// a discreet collapsible iOS 26 Liquid Glass control bar.
struct GuestSessionView: View {
    @Bindable var controller: LomiriumRuntimeController
    @State private var showControlsBar = true

    var body: some View {
        ZStack(alignment: .top) {
            LomiriumTheme.oledBlack.ignoresSafeArea()

            GuestDisplayView(
                keyboardVisible: Binding(
                    get: { controller.virtualKeyboardVisible && !controller.isAnySheetPresented },
                    set: { controller.virtualKeyboardVisible = $0 }
                ),
                scale: controller.resolvedDisplayScale(),
                accessibility: GuestDisplayAccessibility(
                    label: "Ubuntu Touch Display",
                    value: controller.sessionState.badgeText,
                    hint: "Direct touch area for Lomiri and Ubuntu Touch applications",
                    directTouch: true,
                    takesFocus: !showControlsBar
                ),
                touchDidBegin: {
                    if showControlsBar && controller.sessionState == .running {
                        withAnimation(.easeOut(duration: 0.22)) {
                            showControlsBar = false
                        }
                    }
                },
                hardwareInput: controller.configuration.hardwareKeyboardAndPointerEnabled
                    ? controller.hardwareInput
                    : nil,
                hardwareFocus: !controller.isAnySheetPresented,
                viewDidLayout: { metalView, geometry in
                    controller.attachMetalView(metalView, geometry: geometry)
                }
            )
            .ignoresSafeArea(.container, edges: controller.configuration.fullscreenPreferred ? .all : [])

            if controller.sessionState == .booting {
                BootingOverlayCard(controller: controller)
            } else if case .failed(let message) = controller.sessionState {
                failedOverlay(message: message)
            }

            if controller.showPerformanceHUD && controller.sessionState.isActive {
                performanceHUDBadge
                    .padding(.top, showControlsBar ? 62 : 12)
            }

            topControlOverlay
        }
        .statusBarHidden(controller.configuration.fullscreenPreferred && !showControlsBar)
        .persistentSystemOverlays(controller.configuration.fullscreenPreferred && !showControlsBar ? .hidden : .automatic)
        .preferredColorScheme(.dark)
        .onDisappear {
            controller.virtualKeyboardVisible = false
            controller.clearDetachedMetalViewIfIdle()
        }
        .sheet(
            item: $controller.activeSessionSheet,
            onDismiss: { controller.handleSessionSheetDismissed() }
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
                get: { controller.showGuestSession && controller.bannerMessage != nil },
                set: { if !$0 { controller.bannerMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                controller.bannerMessage = nil
            }
        } message: {
            Text(controller.bannerMessage ?? "")
        }
    }

    private func failedOverlay(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.largeTitle)
                .foregroundStyle(LomiriumTheme.statusRed)
            Text("Guest Session Stopped")
                .font(.headline)
                .foregroundStyle(LomiriumTheme.textPrimary)
            Text(message)
                .font(.footnote)
                .foregroundStyle(LomiriumTheme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Kernel Console & Logs") {
                    controller.presentSheet(.developerTools)
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentPurple)

                Button("Return to Home") {
                    controller.showGuestSession = false
                    controller.clearDetachedMetalViewIfIdle()
                }
                .buttonStyle(.bordered)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(22)
        .padding(.horizontal, 16)
        .touchariumGlassCard(cornerRadius: 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var performanceHUDBadge: some View {
        let t = controller.telemetry
        let ramUsedMiB = t.guestMemoryUsedBytes / 1_048_576
        let ramTotalMiB = t.guestMemoryTotalBytes / 1_048_576
        return HStack(spacing: 10) {
            Text(String(format: "%.0f FPS", t.presentedFPS))
                .foregroundStyle(LomiriumTheme.accentOrange)
            Text(String(format: "CPU %.0f%%", t.cpuUtilizationPercent))
            if ramTotalMiB > 0 {
                Text("RAM \(ramUsedMiB)/\(ramTotalMiB)M")
            }
            Text(t.thermalLevel.label)
                .foregroundStyle(t.thermalLevel >= .serious ? LomiriumTheme.statusRed : LomiriumTheme.textSecondary)
        }
        .font(.caption2.monospacedDigit().weight(.semibold))
        .foregroundStyle(LomiriumTheme.textPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .touchariumGlassCapsule(interactive: false)
    }

    private var topControlOverlay: some View {
        HStack {
            if showControlsBar {
                HStack(spacing: 12) {
                    Button {
                        controller.showGuestSession = false
                    } label: {
                        Image(systemName: "house.fill")
                    }
                    .accessibilityLabel("Return to Home")

                    Button {
                        controller.virtualKeyboardVisible.toggle()
                        controller.triggerHaptic()
                    } label: {
                        Image(systemName: controller.virtualKeyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                            .foregroundStyle(controller.virtualKeyboardVisible ? LomiriumTheme.accentOrange : LomiriumTheme.textPrimary)
                    }
                    .accessibilityLabel("Toggle Virtual Keyboard")

                    if controller.configuration.sharedClipboardEnabled {
                        Menu {
                            Button("Send iOS Clipboard to Ubuntu Touch", systemImage: "arrow.down.doc") {
                                Task { await controller.syncClipboardToGuest() }
                            }
                            Button("Copy Ubuntu Touch Clipboard to iOS", systemImage: "arrow.up.doc") {
                                Task { await controller.syncClipboardFromGuest() }
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .accessibilityLabel("Shared Clipboard")
                    }

                    Button {
                        controller.presentSheet(.guestFiles)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .accessibilityLabel("Guest Files")

                    Button {
                        controller.showPerformanceHUD.toggle()
                    } label: {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .foregroundStyle(controller.showPerformanceHUD ? LomiriumTheme.accentPurple : LomiriumTheme.textPrimary)
                    }
                    .accessibilityLabel("Performance HUD")

                    Button {
                        controller.presentSheet(.developerTools)
                    } label: {
                        Image(systemName: "terminal")
                    }
                    .accessibilityLabel("Console & Developer Tools")

                    Menu {
                        Button("Settings", systemImage: "gearshape") {
                            controller.presentSheet(.settings)
                        }
                        Button("Restart Ubuntu Touch", systemImage: "arrow.clockwise") {
                            controller.restartUbuntuTouch()
                        }
                        Button("Stop Ubuntu Touch", systemImage: "power", role: .destructive) {
                            controller.stopUbuntuTouch()
                        }
                        Button("Hide Control Bar", systemImage: "eye.slash") {
                            withAnimation(.easeOut(duration: 0.2)) {
                                showControlsBar = false
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Session Actions")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LomiriumTheme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .touchariumGlassCapsule(interactive: true)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        showControlsBar = true
                    }
                } label: {
                    Capsule()
                        .fill(LomiriumTheme.textPrimary.opacity(0.45))
                        .frame(width: 44, height: 5)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                }
                .accessibilityLabel("Show Lomirium Control Bar")
            }
        }
        .padding(.top, 8)
    }
}

/// Isolated subview so 4 Hz live kernel console updates only redraw this card
/// without re-evaluating `GuestDisplayView` or triggering `MTKView` layout passes.
private struct BootingOverlayCard: View {
    var controller: LomiriumRuntimeController

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(LomiriumTheme.accentOrange)
            Text("Starting Ubuntu Touch")
                .font(.headline)
                .foregroundStyle(LomiriumTheme.textPrimary)
            Text("Linux 6.18 UML • systemd • D-Bus • Mir • Lomiri")
                .font(.caption)
                .foregroundStyle(LomiriumTheme.textSecondary)

            if !controller.recentConsoleTail.isEmpty {
                Text(controller.recentConsoleTail)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(LomiriumTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(6)
                    .padding(10)
                    .background(LomiriumTheme.oledBlack.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                Button("Open Kernel Console") {
                    controller.presentSheet(.developerTools)
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentPurple)

                Button("Hide / Home") {
                    controller.showGuestSession = false
                }
                .buttonStyle(.bordered)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(20)
        .padding(.horizontal, 12)
        .touchariumGlassCard(cornerRadius: 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
