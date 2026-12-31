import AppKit
import SwiftUI

// Visual identity, "quiet workshop": warm earth tones over native macOS. Single source for UI and icon.
extension NSColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let clay = Color(nsColor: NSColor(hex: 0xC2703D))
    static let clayDark = Color(nsColor: NSColor(hex: 0x8E4A22))
    /// Keep awake while it is on, with espresso text on top. Same in light and dark mode.
    static let cappuccino = Color(nsColor: NSColor(hex: 0xC9A27E))
    static let espresso = Color(nsColor: NSColor(hex: 0x2E1C10))
    /// Code and Console background: near-black in dark mode, the icon's warm cream in light mode.
    static let consoleBackground = adaptive(dark: 0x16130F, light: 0xF3EDE4)
    /// Commands on that background: clay in dark mode, dark clay in light mode for contrast on cream.
    static let commandText = adaptive(dark: 0xC2703D, light: 0x8E4A22)

    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
    }
    static let success = Color(nsColor: NSColor(hex: 0x3FA66B))
    static let warning = Color(nsColor: NSColor(hex: 0xD9A23A))
    static let danger = Color(nsColor: NSColor(hex: 0xD2553F))
}

extension Font {
    /// Commands, paths, sizes and Console output: SF Mono with tabular digits so columns line up.
    static func mono(_ style: Font.TextStyle = .body) -> Font { .system(style, design: .monospaced).monospacedDigit() }
}

/// A titled card whose header and rows share the same left and right edges. The native group box insets its rows
/// but not its header, so buttons in the two never line up.
struct AlignedGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            configuration.label.padding(.horizontal, 12)
            // Stacked first: the modifiers would otherwise give each row a card of its own.
            VStack(alignment: .leading, spacing: 8) { configuration.content }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

// App icon: layered clay strata with a `>_<` face rising from the top layer. No mole, so it never
// reads as an official Mole product. bundle.sh renders it via `Groundwork --render-icon out.png`.
private let size: CGFloat = 1024

@MainActor let appIcon = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = 20
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(hex: 0xF3EDE4).setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Strata, darkest at the bottom, each top edge a gentle wave.
    NSGraphicsContext.saveGraphicsState()
    squircle.addClip()
    let layers: [(UInt32, CGFloat)] = [(0xD9955F, 540), (0xC2703D, 430), (0xA85B2E, 320), (0x8E4A22, 210)]
    for (i, (hex, top)) in layers.enumerated() {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 100, y: 100))
        path.line(to: CGPoint(x: 100, y: top))
        let swing: CGFloat = i.isMultiple(of: 2) ? 18 : -18
        path.curve(to: CGPoint(x: 924, y: top),
                   controlPoint1: CGPoint(x: 370, y: top + swing), controlPoint2: CGPoint(x: 650, y: top - swing))
        path.line(to: CGPoint(x: 924, y: 100))
        path.close()
        NSColor(hex: hex).setFill()
        path.fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Centred on the glyphs' ink (not the text box): horizontally in the icon, vertically in the cream band
    // between the top stratum (~560) and the top of the body (924).
    let font = NSFont.monospacedSystemFont(ofSize: 250, weight: .bold)
    let face = NSAttributedString(string: ">_<", attributes: [.font: font, .foregroundColor: NSColor(hex: 0x16130F)])
    let line = CTLineCreateWithAttributedString(face)
    let ctx = NSGraphicsContext.current!.cgContext
    let ink = CTLineGetImageBounds(line, ctx)
    ctx.textPosition = CGPoint(x: size / 2 - ink.midX, y: (560 + 924) / 2 - ink.midY)
    CTLineDraw(line, ctx)
    return true
}

@MainActor func renderIcon(to path: String) throws {
    let rep = NSBitmapImageRep(data: appIcon.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
