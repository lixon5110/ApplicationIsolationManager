import AppKit
import SwiftUI

/// The macOS app bundle uses the same vector artwork as the menu panel.
/// Render at each native iconset size before signing, without a third-party asset tool.
@main
struct RenderIcon {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileNoSuchFile) }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let mark = BrandMark()
            .frame(width: 824, height: 824)
            .shadow(color: .black.opacity(0.25), radius: 15, y: 14)
            .frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: mark)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                renderer.scale = CGFloat(pixels) / 1024
                guard let cg = renderer.cgImage, cg.width == pixels, cg.height == pixels,
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let suffix = scale == 2 ? "@2x" : ""
                let url = output.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
                try png.write(to: url)
            }
        }
    }
}
