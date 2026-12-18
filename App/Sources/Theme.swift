import AppKit
import SwiftUI

/// Färger och typsnitt för bokutseendet. Värdena följer lagbok.css så att
/// fönstret och lagtexten ser ut som samma uppslag, i både ljust och mörkt läge.
enum Theme {
    static let paper = dynamic(light: 0xFAF7EF, dark: 0x1D1B17)
    static let sidebarPaper = dynamic(light: 0xF3EEE2, dark: 0x191714)
    static let ink = dynamic(light: 0x1E1E1C, dark: 0xE6DFCF)
    static let muted = dynamic(light: 0x6B6250, dark: 0xA39A86)
    static let rule = dynamic(light: 0xB8AD94, dark: 0x4A4438)

    static let paperNS = dynamicNS(light: 0xFAF7EF, dark: 0x1D1B17)

    static func serif(_ size: CGFloat) -> Font { .custom("Baskerville", size: size) }
    static func serifItalic(_ size: CGFloat) -> Font { .custom("Baskerville-Italic", size: size) }
    static func smallCaps(_ size: CGFloat) -> Font { .custom("Baskerville", size: size).smallCaps() }

    // MARK: -

    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: dynamicNS(light: light, dark: dark, lightAlpha: lightAlpha, darkAlpha: darkAlpha))
    }

    private static func dynamicNS(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    private static func rgb(_ hex: UInt32, alpha: CGFloat) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

/// Ger fönstret pappersbakgrund och en genomskinlig titelrad utan titeltext.
struct BookWindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { style(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { style(view.window) }
    }

    private func style(_ window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Theme.paperNS
        window.toolbar?.showsBaselineSeparator = false
    }
}

extension View {
    /// Ingen titeltext i verktygsfältet, inte heller när SwiftUI sätter titeln på nytt.
    @ViewBuilder
    func hidingToolbarTitle() -> some View {
        if #available(macOS 15.0, *) {
            toolbar(removing: .title)
        } else {
            self
        }
    }
}
