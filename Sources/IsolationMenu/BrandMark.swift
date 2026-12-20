import SwiftUI

/// Overlapping window outlines shared by the status panel, sidebar and Finder icon.
struct BrandMark: View {
    private let blue = Color(red: 0.035, green: 0.16, blue: 0.32)
    private let mint = Color(red: 0.49, green: 1, blue: 0.88)

    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 100
            let tile = RoundedRectangle(cornerRadius: 23 * unit, style: .continuous)
            ZStack {
                tile.fill(LinearGradient(colors: [Color(red: 0.08, green: 0.65, blue: 0.67),
                                                  Color(red: 0.035, green: 0.34, blue: 0.46), blue],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                tile.fill(RadialGradient(colors: [mint.opacity(0.22), .clear],
                                         center: .bottomTrailing, startRadius: 0, endRadius: 86 * unit))
                window(unit: unit, front: false)
                    .offset(x: -unit * 11, y: -unit * 11)
                window(unit: unit, front: true)
                    .offset(x: unit * 11, y: unit * 11)
                tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.58), .white.opacity(0.07),
                                                          mint.opacity(0.32)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: 1.25 * unit)
            }
            .frame(width: unit * 100, height: unit * 100)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func window(unit: CGFloat, front: Bool) -> some View {
        let outline = RoundedRectangle(cornerRadius: unit * 10, style: .continuous)
        return ZStack {
            if front {
                outline.fill(LinearGradient(colors: [Color(red: 0.02, green: 0.45, blue: 0.52), blue],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack(spacing: 4 * unit) {
                    Circle().fill(mint).frame(width: unit * 5, height: unit * 5)
                    Capsule().fill(mint).frame(width: unit * 14, height: unit * 5)
                }
            } else {
                outline.fill(.white.opacity(0.12))
            }
            outline.stroke(front ? mint : .white, lineWidth: 5 * unit)
        }
        .frame(width: unit * 48, height: unit * 40)
        .shadow(color: blue.opacity(0.4), radius: unit * 3, y: unit * 2)
    }
}
