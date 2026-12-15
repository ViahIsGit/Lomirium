// SPDX-License-Identifier: GPL-2.0-or-later

import GuestHostCore
import SwiftUI
import TouchariumCore

/// Fullscreen live Ubuntu Touch guest display powered by `GuestDisplayView` (Metal +
/// 10-finger multitouch + virtual keyboard + Bluetooth keyboard/mouse/trackpad),
/// preserving original unmodified Lomiri inside the guest framebuffer while offering
/// a discreet collapsible iOS 26 Liquid Glass control bar.
struct GuestSessionView: View {
    @Bindable var controller: TouchariumRuntimeController
    @State private var showControlsBar = true

    var body: some View {
        ZStack(alignment: .top) {
            TouchariumTheme.oledBlack.ignoresSafeArea()

            GuestDisplayView(
                keyboardVisible: $controller.virtualKeyboardVisible,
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
                hardwareFocus: !controller.showSettings && !controller.showDeveloperTools && !controller.showGuestFiles,
                viewDidLayout: { metalView, geometry in
                    controller.attachMetalView(metalView, geometry: geometry)
                }
            )
            .ignoresSafeArea(controller.configuration.fullscreenPreferred ? .all : [])

            if controller.sessionState == .booting {
                bootingOverlay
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
    }

    private var bootingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(TouchariumTheme.accentOrange)
            Text("Starting Ubuntu Touch")
                .font(.headline)
                .foregroundStyle(TouchariumTheme.textPrimary)
            Text("Linux 6.18 UML • systemd • D-Bus • Mir • Lomiri")
                .font(.caption)
                .foregroundStyle(TouchariumTheme.textSecondary)
            Button("Open Kernel Console") {
                controller.showDeveloperTools = true
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(TouchariumTheme.accentPurple)
        }
        .padding(20)
        .touchariumGlassCard(cornerRadius: 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var performanceHUDBadge: some View {
        let t = controller.telemetry
        let ramUsedMiB = t.guestMemoryUsedBytes / 1_048_576
        let ramTotalMiB = t.guestMemoryTotalBytes / 1_048_576
        return HStack(spacing: 10) {
            Text(String(format: "%.0f FPS", t.presentedFPS))
                .foregroundStyle(TouchariumTheme.accentOrange)
            Text(String(format: "CPU %.0f%%", t.cpuUtilizationPercent))
            if ramTotalMiB > 0 {
                Text("RAM \(ramUsedMiB)/\(ramTotalMiB)M")
            }
            Text(t.thermalLevel.label)
                .foregroundStyle(t.thermalLevel >= .serious ? TouchariumTheme.statusRed : TouchariumTheme.textSecondary)
        }
        .font(.caption2.monospacedDigit().weight(.semibold))
        .foregroundStyle(TouchariumTheme.textPrimary)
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
                            .foregroundStyle(controller.virtualKeyboardVisible ? TouchariumTheme.accentOrange : TouchariumTheme.textPrimary)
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
                        controller.showGuestFiles = true
                    } label: {
                        Image(systemName: "folder")
                    }
                    .accessibilityLabel("Guest Files")

                    Button {
                        controller.showPerformanceHUD.toggle()
                    } label: {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .foregroundStyle(controller.showPerformanceHUD ? TouchariumTheme.accentPurple : TouchariumTheme.textPrimary)
                    }
                    .accessibilityLabel("Performance HUD")

                    Button {
                        controller.showDeveloperTools = true
                    } label: {
                        Image(systemName: "terminal")
                    }
                    .accessibilityLabel("Console & Developer Tools")

                    Menu {
                        Button("Settings", systemImage: "gearshape") {
                            controller.showSettings = true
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
                .foregroundStyle(TouchariumTheme.textPrimary)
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
                        .fill(TouchariumTheme.textPrimary.opacity(0.45))
                        .frame(width: 44, height: 5)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                }
                .accessibilityLabel("Show Toucharium Control Bar")
            }
        }
        .padding(.top, 8)
    }
}
