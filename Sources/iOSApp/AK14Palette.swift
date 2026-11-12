import SwiftUI
import UIKit

/// Quiet studio surfaces keep the photographs prominent; sage marks active controls.
enum AK14Palette {
    static let pine = Color(red: 0x1E / 255, green: 0x57 / 255, blue: 0x52 / 255)
    static let field = Color(red: 0x4D / 255, green: 0x7F / 255, blue: 0x76 / 255)
    static let cream = Color(red: 0xF9 / 255, green: 0xF6 / 255, blue: 0xF0 / 255)
    static let canvas = Color(red: 0x10 / 255, green: 0x11 / 255, blue: 0x13 / 255)
    static let surface = Color(red: 0x1C / 255, green: 0x1E / 255, blue: 0x21 / 255)
    static let border = Color.white.opacity(0.09)
    static let ink = Color(red: 0xF2 / 255, green: 0xF3 / 255, blue: 0xF1 / 255)
    static let accent = Color(red: 0xB7 / 255, green: 0xD5 / 255, blue: 0xC6 / 255)
}

private struct AK14CardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.background(AK14Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AK14Palette.border, lineWidth: 1))
    }
}

struct AK14PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(AK14Palette.canvas)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(AK14Palette.ink, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
    }
}

extension View {
    func ak14Card() -> some View { modifier(AK14CardSurface()) }
}
