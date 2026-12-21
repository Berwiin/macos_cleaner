// Nakreslí ikonu aplikace Čistič do PNG 1024 × 1024.
// Spuštění: xcrun swift ikona.swift vystup.png

import AppKit

let strana = 1024
guard CommandLine.arguments.count > 1,
      let obraz = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: strana, pixelsHigh: strana,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let kontext = NSGraphicsContext(bitmapImageRep: obraz)
else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = kontext

// Podklad: zaoblený čtverec s přechodem modrá → fialová
let plocha = NSRect(x: 100, y: 100, width: 824, height: 824)
let tvar = NSBezierPath(roundedRect: plocha, xRadius: 185, yRadius: 185)
let prechod = NSGradient(
    starting: NSColor(calibratedRed: 0.20, green: 0.56, blue: 1.00, alpha: 1),
    ending: NSColor(calibratedRed: 0.50, green: 0.27, blue: 0.96, alpha: 1))
prechod?.draw(in: tvar, angle: -90)

// Symbol: bílé jiskry
if let symbol = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 430, weight: .semibold)) {
    let velikost = symbol.size
    let bily = NSImage(size: velikost, flipped: false) { r in
        symbol.draw(in: r)
        NSColor.white.set()
        r.fill(using: .sourceAtop)
        return true
    }
    let cil = NSRect(x: (CGFloat(strana) - velikost.width) / 2,
                     y: (CGFloat(strana) - velikost.height) / 2,
                     width: velikost.width, height: velikost.height)
    bily.draw(in: cil)
}

NSGraphicsContext.restoreGraphicsState()

guard let png = obraz.representation(using: .png, properties: [:]) else { exit(1) }
do {
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
} catch {
    exit(1)
}
