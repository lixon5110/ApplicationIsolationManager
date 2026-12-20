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
    }
}

/// Let the popover, toolbar and sheet supply their own material.
struct FloatingBackdrop: View {
    @Environment(\.aimGlass) private var glass
    var body: some View {
        glass.enabled ? Color.clear : Ink.canvas
    }
}

struct ProminentAction: ViewModifier {
    @Environment(\.aimGlass) private var glass
    @ViewBuilder func body(content: Content) -> some View {
        if glass.enabled {
            content.buttonStyle(.glassProminent).buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.borderedProminent)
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
