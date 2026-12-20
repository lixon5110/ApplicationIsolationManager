import AppKit
import SwiftUI
import IsolationCore

enum Ink {
    // Fixed sRGB pairs ensure secondary and colored text are readable in both appearances.
    static func pair(_ day: UInt32, _ night: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let canvas = pair(0xF5F7F9, 0x171B21)
    static let surface = pair(0xFFFFFF, 0x222831)
    static let sidebar = pair(0xEDF2F5, 0x1B2028)
    static let title = pair(0x172D3A, 0xF1F6FB)
    static let subtle = pair(0x536577, 0xB3C1CF)
    static let teal = pair(0x056D71, 0x76E6D9)
    static let blue = pair(0x285EA6, 0x97C3FF)
    static let amber = pair(0x96480D, 0xFFBF77)
    static let red = pair(0xA83A41, 0xFF9B9E)
    static let line = pair(0xDDE4EA, 0x39424F)
    static let solid = Color(red: 0.015, green: 0.40, blue: 0.42)
    static let night = Color(red: 0.055, green: 0.155, blue: 0.215)
}

extension Role {
    var ink: Color {
        switch self {
        case .deny: Ink.red
        case .allow: Ink.teal
        case .observer: Ink.blue
        }
    }
}

extension IsolationCore.Event.Category {
    var ink: Color {
        switch self {
        case .activity: Ink.teal
        case .warning: Ink.amber
        case .settings: Ink.blue
        }
    }

    var symbol: String {
        switch self {
        case .activity: "waveform.path.ecg"
        case .warning: "exclamationmark.triangle"
        case .settings: "slider.horizontal.3"
        }
    }
}

struct SmallAction: View {
    let symbol: String
    let name: String
    var selected = false
    var tint = Ink.subtle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(UtilityStyle(tint: selected ? Ink.teal : tint, selected: selected))
        .help(name)
        .accessibilityLabel(name)
    }
}

struct UtilityStyle: ButtonStyle {
    var tint = Ink.teal
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        UtilityContent(configuration: configuration, tint: tint, selected: selected)
    }

    private struct UtilityContent: View {
        var configuration: ButtonStyle.Configuration
        var tint: Color
        var selected: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .foregroundStyle(tint)
                .background(tint.opacity(configuration.isPressed ? 0.20 : (hovering || selected ? 0.11 : 0)),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(enabled ? 1 : 0.45)
                .onHover { hovering = $0 }
        }
    }
}

struct PrimaryAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(configuration.isPressed ? Ink.night : Ink.solid,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.48)
    }
}

struct Separator: View {
    var body: some View {
        Rectangle().fill(Ink.line).frame(height: 1).accessibilityHidden(true)
    }
}

extension View {
    func surface(radius: CGFloat = 13) -> some View {
        background(Ink.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Ink.line, lineWidth: 0.8).allowsHitTesting(false)
            }
    }
}

struct PrivacyNote: View {
    let message: String
    var tint: Color = Ink.subtle
    var symbol: String = "info.circle"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(message).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout).foregroundStyle(tint)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
