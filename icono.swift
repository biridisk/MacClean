// Dibuja el icono, con el mismo fondo y tamaño de símbolo que el de MacDiag. Uso: swift icono.swift <carpeta.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let side = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let size = CGFloat(side)
    let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.1, dy: size * 0.1)
    NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.55, blue: 0.93, alpha: 1),
               ending: NSColor(srgbRed: 0.06, green: 0.29, blue: 0.59, alpha: 1))!
        .draw(in: NSBezierPath(roundedRect: tile, xRadius: size * 0.18, yRadius: size * 0.18), angle: -90)
    let style = NSImage.SymbolConfiguration(pointSize: size * 0.45, weight: .medium).applying(.init(paletteColors: [.white]))
    let symbol = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)!.withSymbolConfiguration(style)!
    let fit = tile.width * 0.64 / max(symbol.size.width, symbol.size.height)
    let drawn = NSSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
    symbol.draw(in: NSRect(x: (size - drawn.width) / 2, y: (size - drawn.height) / 2, width: drawn.width, height: drawn.height))
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}
