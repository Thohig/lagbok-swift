// Ritar bakgrunden till skivavbilden (Lagbok.dmg): papperston, rubrik, en pil från
// appens plats till Program-genvägen och en rad med instruktion. Används av tools/dmg.sh.
//
//   swift tools/dmg-bakgrund.swift <utmapp>
//
// Skriver bakgrund.png (600 × 400) och bakgrund@2x.png (1200 × 800). Ikonerna placeras av
// dmg.sh i Finder-koordinater (150, 190) och (450, 190), mätt uppifrån.

import AppKit
import CoreText

let utmapp = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let bredd: CGFloat = 600, höjd: CGFloat = 400

func färg(_ hex: UInt32, _ alfa: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alfa)
}

let papper = färg(0xFAF7EF), bläck = färg(0x1E1E1C), dämpad = färg(0x6B6250)
let linje = färg(0xB8AD94), koppar = färg(0xC47A48)

/// Text centrerad kring x, med baslinjen på y (CG-koordinater, origo nere till vänster).
func text(_ ctx: CGContext, _ s: String, typsnitt: String, storlek: CGFloat, färg: CGColor,
          x: CGFloat, y: CGFloat, kapitäler: Bool = false) {
    var font = CTFontCreateWithName(typsnitt as CFString, storlek, nil)
    if kapitäler {
        let attr = [kCTFontFeatureSettingsAttribute: [[kCTFontOpenTypeFeatureTag: "smcp",
                                                       kCTFontOpenTypeFeatureValue: 1]]]
        let desc = CTFontDescriptorCreateWithAttributes(attr as CFDictionary)
        font = CTFontCreateCopyWithAttributes(font, storlek, nil, desc)
    }
    let sträng = NSAttributedString(string: s, attributes: [
        .font: font, .foregroundColor: färg, .kern: kapitäler ? 1.2 : 0,
    ])
    let rad = CTLineCreateWithAttributedString(sträng)
    let b = CTLineGetTypographicBounds(rad, nil, nil, nil)
    ctx.textPosition = CGPoint(x: x - CGFloat(b) / 2, y: y)
    CTLineDraw(rad, ctx)
}

func rita(_ ctx: CGContext) {
    ctx.setFillColor(papper)
    ctx.fill(CGRect(x: 0, y: 0, width: bredd, height: höjd))

    // Rubrik med tunn linje under, som i appens kolumnhuvuden.
    text(ctx, "Lagbok", typsnitt: "Baskerville", storlek: 30, färg: bläck, x: bredd / 2, y: höjd - 58)
    text(ctx, "Svenska lagar och rättsfall för straff- och processrätt",
         typsnitt: "Baskerville-Italic", storlek: 13, färg: dämpad, x: bredd / 2, y: höjd - 80)
    ctx.setStrokeColor(linje)
    ctx.setLineWidth(1)
    ctx.move(to: CGPoint(x: bredd / 2 - 24, y: höjd - 94))
    ctx.addLine(to: CGPoint(x: bredd / 2 + 24, y: höjd - 94))
    ctx.strokePath()

    // Pil mellan ikonerna (ikonernas mitt ligger 190 pt uppifrån).
    let y = höjd - 190
    ctx.setStrokeColor(koppar)
    ctx.setLineWidth(2)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 232, y: y))
    ctx.addLine(to: CGPoint(x: 364, y: y))
    ctx.strokePath()
    ctx.setFillColor(koppar)
    ctx.move(to: CGPoint(x: 374, y: y))
    ctx.addLine(to: CGPoint(x: 360, y: y + 7))
    ctx.addLine(to: CGPoint(x: 360, y: y - 7))
    ctx.closePath()
    ctx.fillPath()

    // Instruktion under ikonerna och deras namn.
    text(ctx, "Dra Lagbok till Program", typsnitt: "Baskerville", storlek: 15, färg: bläck,
         x: bredd / 2, y: 92, kapitäler: true)
    text(ctx, "Första gången: Systeminställningar → Integritet och säkerhet → Öppna ändå",
         typsnitt: "Baskerville-Italic", storlek: 11.5, färg: dämpad, x: bredd / 2, y: 66)
}

for skala in [1, 2] {
    let w = Int(bredd) * skala, h = Int(höjd) * skala
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(skala), y: CGFloat(skala))
    rita(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = NSSize(width: bredd, height: höjd) // 72 dpi resp. 144 dpi
    let namn = skala == 1 ? "bakgrund.png" : "bakgrund@2x.png"
    try! rep.representation(using: .png, properties: [:])!.write(to: utmapp.appending(path: namn))
}
print("bakgrund.png och bakgrund@2x.png skrivna till \(utmapp.path)")
