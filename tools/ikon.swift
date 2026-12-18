// Ritar appikonen "Sigillet" som en Icon Composer-ikon (.icon).
//
//   swift tools/ikon.swift App/Sources/AppIcon.icon
//
// Ikonen består av en bakgrundsfärg och två lager i 1024 × 1024:
//   sigill.png       – kopparsigill med präglat §, för ljust och standardläge
//   sigill-mork.png  – bara ringar och § i koppar, för macOS mörka ikonläge
// macOS lägger själv på formen, skuggan och glaseffekten. I tonat och genomskinligt
// läge färgar systemet om lagren.

import AppKit
import CoreText

let utmapp = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.icon")

func färg(_ hex: UInt32, _ alfa: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alfa)
}

func cirkel(_ ctx: CGContext, r: CGFloat) -> CGRect {
    CGRect(x: 512 - r, y: 512 - r, width: 2 * r, height: 2 * r)
}

/// Ritar sigillet på en genomskinlig 1024-duk; ikonens form fyller hela duken.
func rita(_ ctx: CGContext, mörk: Bool) {
    let koppar = färg(mörk ? 0xD8894F : 0xC47A48)

    if !mörk {
        // Skivan med en mörkare yttre rand.
        ctx.setFillColor(färg(0x9C5D35))
        ctx.fillEllipse(in: cirkel(ctx, r: 338))
        ctx.setFillColor(koppar)
        ctx.fillEllipse(in: cirkel(ctx, r: 326))
    } else {
        ctx.setStrokeColor(koppar)
        ctx.setLineWidth(10)
        ctx.strokeEllipse(in: cirkel(ctx, r: 330))
    }

    // Två präglade ringar.
    let ringfärg = mörk ? koppar : färg(0x7A4426)
    for (r, bredd) in [(283.0, 12.0), (256.0, 4.5)] {
        ctx.setStrokeColor(ringfärg)
        ctx.setLineWidth(bredd)
        ctx.strokeEllipse(in: cirkel(ctx, r: r))
    }

    // Paragraftecknet, centrerat i sigillet.
    let typsnitt = CTFontCreateWithName("BigCaslon-Medium" as CFString, 410, nil)
    let text = NSAttributedString(string: "§", attributes: [
        .font: typsnitt,
        .foregroundColor: mörk ? koppar : färg(0x2A170C),
    ])
    let rad = CTLineCreateWithAttributedString(text)
    let ruta = CTLineGetImageBounds(rad, ctx)
    ctx.textPosition = CGPoint(x: 512 - ruta.midX, y: 512 - ruta.midY)
    CTLineDraw(rad, ctx)
}

func png(mörk: Bool) -> Data {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    rita(ctx, mörk: mörk)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let tillgångar = utmapp.appending(path: "Assets")
try FileManager.default.createDirectory(at: tillgångar, withIntermediateDirectories: true)
try png(mörk: false).write(to: tillgångar.appending(path: "sigill.png"))
try png(mörk: true).write(to: tillgångar.appending(path: "sigill-mork.png"))

let ikon: [String: Any] = [
    "fill": ["solid": "srgb:0.09020,0.08627,0.08235,1.00000"],              // #171615
    "fill-specializations": [
        ["appearance": "dark", "value": ["solid": "srgb:0.04314,0.03922,0.03529,1.00000"]],  // #0B0A09
    ],
    "groups": [
        [
            "layers": [
                [
                    "image-name": "sigill.png",
                    "name": "sigill",
                    "hidden-specializations": [["appearance": "dark", "value": true]],
                ],
                [
                    "image-name": "sigill-mork.png",
                    "name": "sigill-mork",
                    "hidden-specializations": [["value": true], ["appearance": "dark", "value": false]],
                ],
            ],
            "shadow": ["kind": "neutral", "opacity": 0.5],
            "translucency": ["enabled": false, "value": 0.5],
        ],
    ],
    "supported-platforms": ["squares": ["macOS"]],
]
try JSONSerialization.data(withJSONObject: ikon, options: [.prettyPrinted, .sortedKeys])
    .write(to: utmapp.appending(path: "icon.json"))
print("Skrev \(utmapp.path)")
