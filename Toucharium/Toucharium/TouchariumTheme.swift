// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI

/// Visual design system for Toucharium ("Horizon" by DKLabs):
/// pure OLED black backdrop, subtle neutral grays, electric purple and vibrant orange
/// accents, Dynamic Type compliance, and native iOS 26 Liquid Glass containers.
enum TouchariumTheme {
    static let oledBlack = Color(red: 0.0, green: 0.0, blue: 0.0)
    static let surfacePrimary = Color(red: 0.075, green: 0.075, blue: 0.095)
    static let surfaceSecondary = Color(red: 0.115, green: 0.115, blue: 0.145)
    static let borderSubtle = Color.white.opacity(0.11)
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.68, green: 0.68, blue: 0.74)
    static let textTertiary = Color(red: 0.46, green: 0.46, blue: 0.52)

    static let accentPurple = Color(red: 0.545, green: 0.361, blue: 0.965) // #8B5CF6
    static let accentOrange = Color(red: 0.976, green: 0.451, blue: 0.086) // #F97316
    static let statusGreen = Color(red: 0.133, green: 0.773, blue: 0.369)
    static let statusAmber = Color(red: 0.961, green: 0.620, blue: 0.043)
    static let statusRed = Color(red: 0.937, green: 0.267, blue: 0.267)

    static var horizonGradient: LinearGradient {
        LinearGradient(
            colors: [accentPurple, accentOrange],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var subtleHorizonGlow: RadialGradient {
        RadialGradient(
            colors: [
                accentPurple.opacity(0.24),
                accentOrange.opacity(0.10),
                oledBlack
            ],
            center: .top,
            startRadius: 16,
            endRadius: 420
        )
    }
}

struct TouchariumGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var interactive: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            content
                .background(TouchariumTheme.surfacePrimary.opacity(0.65), in: shape)
                .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
                .overlay(
                    shape.strokeBorder(TouchariumTheme.borderSubtle, lineWidth: 0.75)
                )
        } else {
            content
                .background(TouchariumTheme.surfacePrimary, in: shape)
                .overlay(
                    shape.strokeBorder(TouchariumTheme.borderSubtle, lineWidth: 0.75)
                )
        }
    }
}

struct TouchariumGlassCapsuleModifier: ViewModifier {
    var interactive: Bool = true

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(TouchariumTheme.borderSubtle, lineWidth: 0.75))
        }
    }
}

extension View {
    func touchariumGlassCard(cornerRadius: CGFloat = 22, interactive: Bool = false) -> some View {
        modifier(TouchariumGlassCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func touchariumGlassCapsule(interactive: Bool = true) -> some View {
        modifier(TouchariumGlassCapsuleModifier(interactive: interactive))
    }
}
