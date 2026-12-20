import SwiftUI

/// A local preference may disable our glass treatments. It never overrides
/// the system accessibility settings in the opposite direction.
struct GlassPolicy: Equatable {
    let enabled: Bool
    let systemRequiresSolid: Bool

    init(preferred: Bool = true, reduceTransparency: Bool = false, increasedContrast: Bool = false) {
        systemRequiresSolid = reduceTransparency || increasedContrast
        enabled = preferred && !systemRequiresSolid
    }
}

extension EnvironmentValues {
    @Entry var aimGlass = GlassPolicy()
}

struct AIMAppearance: ViewModifier {
    @ObservedObject var model: DesktopModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.environment(\.aimGlass, GlassPolicy(preferred: model.preferGlass,
                                                   reduceTransparency: reduceTransparency,
                                                   increasedContrast: contrast == .increased))
            .tint(Ink.teal)
    }
}

/// Preserve the popover or sheet's native material. Avoid stacking a second
/// full-screen material above the one supplied by macOS.
struct FloatingBackdrop: View {
    @Environment(\.aimGlass) private var glass

    var body: some View {
        if glass.enabled {
            LinearGradient(colors: [Ink.teal.opacity(0.065), .clear, Ink.blue.opacity(0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Ink.canvas
        }
    }
}

struct SidebarBackdrop: View {
    @Environment(\.aimGlass) private var glass

    var body: some View {
        if glass.enabled {
            ZStack {
                Ink.sidebar.opacity(0.55)
                LinearGradient(colors: [Ink.teal.opacity(0.095), .clear, Ink.blue.opacity(0.07)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        } else {
            Ink.sidebar
        }
    }
}

struct ProminentAction: ViewModifier {
    @Environment(\.aimGlass) private var glass

    @ViewBuilder func body(content: Content) -> some View {
        if glass.enabled {
            content.buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .fontWeight(.semibold)
                .tint(Ink.solid)
        } else {
            content.buttonStyle(PrimaryAction())
        }
    }
}

struct SecondaryAction: ViewModifier {
    @Environment(\.aimGlass) private var glass

    @ViewBuilder func body(content: Content) -> some View {
        if glass.enabled {
            content.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// One group of related actions with a shared glass surface, above the content.
struct PanelToolbar: View {
    @ObservedObject var model: DesktopModel
    var settings: () -> Void
    @Environment(\.aimGlass) private var glass

    var body: some View {
        HStack(spacing: 3) {
            SmallAction(symbol: model.maskNames ? "eye.slash.fill" : "eye",
                        name: model.maskNames ? "显示面板应用名称" : "遮挡面板应用名称",
                        selected: model.maskNames) { model.setMaskNames(!model.maskNames) }
            SmallAction(symbol: "arrow.clockwise", name: "刷新状态") { model.refresh() }
            SmallAction(symbol: "gearshape", name: "偏好设置", action: settings)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .glassEffect(glass.enabled ? .regular : .identity, in: Capsule())
        .accessibilityElement(children: .contain)
    }
}
