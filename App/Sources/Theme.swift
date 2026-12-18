import AppKit
import SwiftUI

/// Färgschemat som valts i appen. Klassisk följer systemets ljusa och mörka läge;
/// Oxblod och Koppar är mörka i båda lägena. Namnet är också data-tema i lagbok.css.
enum Färgschema: String, CaseIterable, Identifiable {
    case klassisk, oxblod, koppar

    var id: String { rawValue }

    var namn: String {
        switch self {
        case .klassisk: "Klassisk"
        case .oxblod: "Oxblod"
        case .koppar: "Koppar"
        }
    }

    /// Tvingat utseende, nil = följ systemet.
    var colorScheme: ColorScheme? { self == .klassisk ? nil : .dark }

    fileprivate struct Palett {
        let sidebar, list, page, ink, muted, rule, accent: UInt32
    }

    fileprivate var palett: Palett? {
        switch self {
        case .klassisk: nil
        case .oxblod: Palett(sidebar: 0x1C0C0C, list: 0x231111, page: 0x2A1515, ink: 0xEEDFC8,
                             muted: 0xA88D7C, rule: 0x4F2A24, accent: 0xCFA456)
        case .koppar: Palett(sidebar: 0x0E0D0C, list: 0x131211, page: 0x171615, ink: 0xE6DFD3,
                             muted: 0x948B80, rule: 0x36312C, accent: 0xC47A48)
        }
    }
}

/// Färger och typsnitt för bokutseendet. Värdena följer lagbok.css så att
/// fönstret och lagtexten ser ut som samma uppslag. Vyerna läser färgerna i body,
/// så de byts när vyerna ritas om efter ett nytt färgschema.
enum Theme {
    static var schema: Färgschema = .klassisk

    static var paper: Color { pick(\.page, klassisk: classicPaper) }
    static var listPaper: Color { pick(\.list, klassisk: classicPaper) }
    static var sidebarPaper: Color { pick(\.sidebar, klassisk: classicSidebar) }
    static var ink: Color { pick(\.ink, klassisk: classicInk) }
    static var muted: Color { pick(\.muted, klassisk: classicMuted) }
    static var rule: Color { pick(\.rule, klassisk: classicRule) }
    /// Paragraf- och kapitelnummer; bläck i den klassiska stilen.
    static var accent: Color { pick(\.accent, klassisk: classicInk) }

    static var paperNS: NSColor {
        schema.palett.map { rgb($0.page, alpha: 1) } ?? dynamicNS(light: 0xFAF7EF, dark: 0x1D1B17)
    }

    static func serif(_ size: CGFloat) -> Font { .custom("Baskerville", size: size) }
    static func serifItalic(_ size: CGFloat) -> Font { .custom("Baskerville-Italic", size: size) }
    static func smallCaps(_ size: CGFloat) -> Font { .custom("Baskerville", size: size).smallCaps() }
    /// Rubriker: Big Caslon i Oxblod, annars Baskerville.
    static func display(_ size: CGFloat) -> Font {
        schema == .oxblod ? .custom("BigCaslon-Medium", size: size) : serif(size)
    }

    private static let classicPaper = dynamic(light: 0xFAF7EF, dark: 0x1D1B17)
    private static let classicSidebar = dynamic(light: 0xF3EEE2, dark: 0x191714)
    private static let classicInk = dynamic(light: 0x1E1E1C, dark: 0xE6DFCF)
    private static let classicMuted = dynamic(light: 0x6B6250, dark: 0xA39A86)
    private static let classicRule = dynamic(light: 0xB8AD94, dark: 0x4A4438)

    private static func pick(_ key: KeyPath<Färgschema.Palett, UInt32>, klassisk: Color) -> Color {
        schema.palett.map { Color(nsColor: rgb($0[keyPath: key], alpha: 1)) } ?? klassisk
    }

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

    /// Med i vyn så att updateNSView körs när färgschemat byts.
    let schema: Färgschema

    private func style(_ window: NSWindow?) {
        guard let window else { return }
        window.appearance = schema.colorScheme == .dark ? NSAppearance(named: .darkAqua) : nil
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
