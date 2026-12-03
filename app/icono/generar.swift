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
var size: CGFloat = 100
let probe = text(size: 100).size()
size = 100 * (plate.width * 0.80) / probe.width
let label = text(size: size)
let bounds = label.boundingRect(with: NSSize(width: 4000, height: 4000), options: [.usesLineFragmentOrigin, .usesDeviceMetrics])
// Centrado óptico según el dibujo real de las letras, no la caja de la fuente.
let origin = NSPoint(
    x: plate.midX - bounds.width / 2 - bounds.minX,
    y: plate.midY - bounds.height / 2 - bounds.minY + 35 * k)  // sube para centrar texto y raya juntos
label.draw(at: origin)

// Raya naranja debajo, como la sonrisa de Amazon pero recta.
let bar = NSBezierPath(roundedRect: NSRect(x: plate.midX - bounds.width * 0.32, y: origin.y + bounds.minY - 70 * k,
    width: bounds.width * 0.64, height: 26 * k), xRadius: 13 * k, yRadius: 13 * k)
amazonOrange.setFill()
bar.fill()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
