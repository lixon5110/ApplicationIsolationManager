import AppKit
import IsolationCore
import SwiftUI

enum Ink {
    // State colors are always paired with words or symbols.
    static let warning = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.76, blue: 0.43, alpha: 1)
            : NSColor(srgbRed: 0.59, green: 0.27, blue: 0, alpha: 1)
    })
    static let running = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.42, green: 0.9, blue: 0.64, alpha: 1)
            : NSColor(srgbRed: 0.05, green: 0.44, blue: 0.26, alpha: 1)
    })
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let content = Color(nsColor: .textBackgroundColor)
}

extension IsolationCore.Event.Category {
    var symbol: String {
        switch self {
        case .activity: "app.dashed"
        case .warning: "exclamationmark.triangle.fill"
        case .settings: "slider.horizontal.3"
        }
    }
}

/// Resolve local artwork through Launch Services. Never request icons for
/// masked rows. The fallback depicts a role, not a second app identity.
struct AppArtwork: View {
    let id: String?
    let role: Role
    var size: CGFloat = 32
    var fallbackChat = false
    @State private var icon: NSImage?
    @State private var loadedID: String?

    var body: some View {
        Group {
            if let icon, let id, loadedID == id {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else if id == Policy.exampleID || fallbackChat {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .symbolRenderingMode(.hierarchical).foregroundStyle(Ink.running)
                    .font(.system(size: size * 0.74, weight: .medium))
            } else {
                Image(systemName: role == .observer ? "cursorarrow.motionlines" : "macwindow")
                    .font(.system(size: size * 0.68, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: id) {
            icon = nil
            loadedID = nil
            guard let id,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            icon = NSWorkspace.shared.icon(forFile: url.path)
            loadedID = id
        }
    }
}

struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(configuration: configuration)
    }

    private struct HoverRow: View {
        let configuration: ButtonStyle.Configuration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .background(.primary.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.065 : 0)),
                            in: RoundedRectangle(cornerRadius: 10))
                .onHover { hovered = $0 }
        }
    }
}

struct SymbolButton: View {
    let symbol: String
    let name: String
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .help(name)
    }
}

struct SupportingText: View {
    let text: String
    var warning = false

    var body: some View {
        Text(text).font(.callout)
            .foregroundStyle(warning ? Ink.warning : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
