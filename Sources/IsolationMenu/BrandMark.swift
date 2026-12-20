import SwiftUI

/// A pair of window outlines shared by the status panel, sidebar and Finder icon.
struct BrandMark: View {
    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 100
            let radius = 23 * unit
            let blue = Color(red: 0.055, green: 0.22, blue: 0.35)
            let mint = Color(red: 0.53, green: 1, blue: 0.88)
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.08, green: 0.47, blue: 0.53), blue],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 9 * unit, style: .continuous)
                    .stroke(.white.opacity(0.95), lineWidth: unit * 5)
                    .frame(width: unit * 47, height: unit * 39)
                    .offset(x: -unit * 10, y: -unit * 10)
                RoundedRectangle(cornerRadius: 9 * unit, style: .continuous)
                    .fill(blue)
                    .overlay {
                        RoundedRectangle(cornerRadius: 9 * unit, style: .continuous)
                            .stroke(mint, lineWidth: unit * 5)
                        HStack(spacing: 4 * unit) {
                            Circle().fill(mint).frame(width: unit * 5, height: unit * 5)
                            Capsule().fill(mint).frame(width: unit * 14, height: unit * 5)
                        }
                    }
                    .frame(width: unit * 47, height: unit * 39)
                    .offset(x: unit * 10, y: unit * 10)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.26), lineWidth: 1.4 * unit)
            }
            .frame(width: unit * 100, height: unit * 100)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
