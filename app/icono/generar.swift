// Genera el ícono de Kindle 4 All: "K4ALL" en DIN Condensed sobre una tapa
// blanca, con el 4 en naranja Amazon y el resto en azul Kindle.
// Uso: swift app/icono/generar.swift <salida.png> <lado en px>
import AppKit

let args = CommandLine.arguments
let output = args[1]
let side = CGFloat(Double(args[2]) ?? 1024)
let kindleBlue = NSColor(srgbRed: 0x00 / 255, green: 0xA8 / 255, blue: 0xE1 / 255, alpha: 1)
let amazonOrange = NSColor(srgbRed: 0xFF / 255, green: 0x99 / 255, blue: 0x00 / 255, alpha: 1)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let k = side / 1024

// Tapa blanca con la proporción de los íconos de macOS (824 de 1024) y sombra suave.
let plate = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
let path = NSBezierPath(roundedRect: plate, xRadius: 185 * k, yRadius: 185 * k)
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
shadow.shadowBlurRadius = 24 * k
shadow.shadowOffset = NSSize(width: 0, height: -10 * k)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.white.setFill()
path.fill()
NSGraphicsContext.restoreGraphicsState()
NSColor.black.withAlphaComponent(0.06).setStroke()
path.lineWidth = 2 * k
path.stroke()

// Texto: se ajusta el tamaño para que ocupe el 80% del ancho de la tapa.
let font = NSFont(name: "DINCondensed-Bold", size: 100) ?? NSFont.boldSystemFont(ofSize: 100)
func text(size: CGFloat) -> NSAttributedString {
    let f = NSFont(descriptor: font.fontDescriptor, size: size)!
    let s = NSMutableAttributedString()
    for (part, color) in [("K", kindleBlue), ("4", amazonOrange), ("ALL", kindleBlue)] {
        s.append(NSAttributedString(string: part, attributes: [.font: f, .foregroundColor: color, .kern: size * 0.01]))
    }
    return s
}
let label = text(size: 100 * (plate.width * 0.80) / text(size: 100).size().width)
let gap = 44 * k  // entre el texto y la raya
let barHeight = 26 * k

/// Dibuja texto y raya con el texto en `origin`.
func drawLogo(at origin: NSPoint) {
    label.draw(at: origin)
    let textBox = label.boundingRect(with: NSSize(width: 4000, height: 4000), options: [.usesLineFragmentOrigin, .usesDeviceMetrics])
    let width = textBox.width * 0.64
    let bar = NSBezierPath(
        roundedRect: NSRect(x: origin.x + textBox.midX - width / 2, y: origin.y + textBox.minY - gap - barHeight,
            width: width, height: barHeight), xRadius: barHeight / 2, yRadius: barHeight / 2)
    amazonOrange.setFill()
    bar.fill()
}

/// Caja de los píxeles que de verdad se pintan (no la caja de la fuente, que
/// trae aire arriba de las letras), para centrar a ojo humano.
func inkBox(drawnAt origin: NSPoint) -> NSRect {
    let probe = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: probe)
    drawLogo(at: origin)
    NSGraphicsContext.restoreGraphicsState()
    var minX = Int(side), minY = Int(side), maxX = -1, maxY = -1
    for y in 0..<Int(side) {
        for x in 0..<Int(side) where (probe.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    // colorAt cuenta y desde arriba; NSRect desde abajo.
    return NSRect(x: CGFloat(minX), y: side - CGFloat(maxY + 1), width: CGFloat(maxX - minX + 1), height: CGFloat(maxY - minY + 1))
}

let start = NSPoint(x: plate.minX, y: plate.minY + plate.height * 0.4)
let ink = inkBox(drawnAt: start)
drawLogo(at: NSPoint(x: start.x + plate.midX - ink.midX, y: start.y + plate.midY - ink.midY))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
