// Draws the app icon into an .iconset folder: workspaces stacked like floors of paper, the one in use in coral.
// Run by bundle.sh (`swift appicon.swift <dir>.iconset`), then `iconutil` packs the .icns.
import AppKit

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func clipped(to p: NSBezierPath, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    p.addClip()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

func shadow(_ p: NSBezierPath, blur: CGFloat, drop: CGFloat, _ color: NSColor) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    (s.shadowBlurRadius, s.shadowOffset, s.shadowColor) = (blur, NSSize(width: 0, height: -drop), color)
    s.set()
    NSColor.gray.setFill()
    p.fill()
    NSGraphicsContext.restoreGraphicsState()
}

/// Light caught by the edge, from `top` to `bottom`.
func rim(_ p: NSBezierPath, _ width: CGFloat, _ top: NSColor, _ bottom: NSColor) {
    clipped(to: p) {
        let c = NSGraphicsContext.current!.cgContext
        c.addPath(p.cgPath.copy(strokingWithWidth: width * 2, lineCap: .round, lineJoin: .round, miterLimit: 1))
        c.clip()
        NSGradient(starting: top, ending: bottom)!.draw(in: p.bounds, angle: -90)
    }
}

/// A rounded square lying flat, seen from above at an angle. `part`: of a floor of side 1 around 0.
func flat(_ y: CGFloat, _ side: CGFloat, _ radius: CGFloat, part: NSRect = NSRect(x: -0.5, y: -0.5, width: 1, height: 1)) -> NSBezierPath {
    let r = NSRect(x: part.minX * side, y: part.minY * side, width: part.width * side, height: part.height * side)
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    var t = AffineTransform(translationByX: 512, byY: y)
    t.scale(x: 1, y: 0.56)
    t.rotate(byDegrees: 45)
    p.transform(using: t)
    return p
}

/// Specks of paper. Always the same ones, so that a build gives the same icon.
func grain(_ p: NSBezierPath) {
    var seed: UInt64 = 1
    func random() -> CGFloat {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(seed >> 40) / CGFloat(1 << 24)
    }
    clipped(to: p) {
        for _ in 0..<2600 {
            rgb(random() < 0.5 ? 0xFFFFFF : 0x5A4A36, 0.07).setFill()
            NSRect(x: p.bounds.minX + random() * p.bounds.width, y: p.bounds.minY + random() * p.bounds.height, width: 3, height: 1.6).fill()
        }
    }
}

struct Paper { let light, dark, sheet, gap: Int }  // the top's gradient, then the edges of the sheets

/// A pile of sheets: its side is drawn slice by slice.
func floor(_ y: CGFloat, _ side: CGFloat, thick: Int, _ paper: Paper, fine: Bool) {
    let radius = side * 0.195, depth = CGFloat(thick), top = flat(y, side, radius), bottom = flat(y - depth, side, radius)
    shadow(bottom, blur: 70, drop: 40, rgb(0x4A2C5C, 0.38))
    shadow(bottom, blur: 16, drop: 8, rgb(0x4A2C5C, 0.38))
    let whole = NSBezierPath()
    for k in stride(from: thick, through: 0, by: -1) {
        let slice = flat(y - CGFloat(k), side, radius)
        rgb(fine && k % 7 < 2 ? paper.gap : paper.sheet).blended(withFraction: CGFloat(k) / depth * 0.22, of: rgb(0x5A4A36))!.setFill()
        slice.fill()
        whole.append(slice)
    }
    clipped(to: whole) {  // the side turns away from the light on the right
        NSGradient(colors: [rgb(0xFFFFFF, 0.16), rgb(0, 0), rgb(0, 0.2)])!.draw(in: whole.bounds, angle: 0)
    }
    NSGradient(starting: rgb(paper.light), ending: rgb(paper.dark))!.draw(in: top, angle: -50)
    if fine { grain(top) }
    rim(top, 3, rgb(0xFFFFFF), rgb(0xFFFFFF, 0.5))
}

/// A cell cut in the top of a floor: its walls, then its bottom.
func hole(_ y: CGFloat, _ side: CGFloat, _ part: NSRect, wall: Int, _ light: Int, _ dark: Int) {
    let p = flat(y, side, 31, part: part)
    clipped(to: p) {
        rgb(wall).setFill()
        p.fill()
        NSGradient(starting: rgb(light), ending: rgb(dark))!.draw(in: flat(y - 20, side, 31, part: part), angle: -90)
        let around = NSBezierPath(rect: p.bounds.insetBy(dx: -200, dy: -200))
        around.append(p)
        around.windingRule = .evenOdd
        shadow(around, blur: 22, drop: 12, rgb(0x3A2E20, 0.5))
    }
    rim(p, 2.5, rgb(0x6A5A40, 0.18), rgb(0xFFFFFF, 0.95))
}

/// On a 1024 grid. `small`, under 64 px: a bigger stack and the coral cell alone, or the cells would blur.
func draw(small: Bool) {
    // macOS icon grid: an 824 px rounded square centered in 1024.
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    shadow(plate, blur: 28, drop: 12, rgb(0, 0.32))
    NSGradient(starting: rgb(small ? 0xCFE0F5 : 0xE3EEFA), ending: rgb(small ? 0x8FB1DC : 0xAFC8E4))!.draw(in: plate, angle: -90)
    clipped(to: plate) {
        let sun = NSPoint(x: 512, y: 900)
        NSGradient(colors: (0...12).map { rgb(0xFFFFFF, (small ? 0.4 : 0.85) * pow(1 - CGFloat($0) / 12, 2)) })!
            .draw(fromCenter: sun, radius: 0, toCenter: sun, radius: 640, options: [])
        let papers = small
            ? [Paper(light: 0x6F97D0, dark: 0x5C86C4, sheet: 0x4F78B6, gap: 0), Paper(light: 0xB4CDEE, dark: 0xA3C0E6, sheet: 0x86A8D6, gap: 0),
               Paper(light: 0xFFFFFF, dark: 0xF4F8FF, sheet: 0xD3DFF0, gap: 0)]
            : [Paper(light: 0xABC5E4, dark: 0x94B1D5, sheet: 0x9CBBE0, gap: 0x7085A2), Paper(light: 0xCFDFF2, dark: 0xBCCFE5, sheet: 0xC6DAF0, gap: 0x8D9AAE),
               Paper(light: 0xF8FAFF, dark: 0xEBEEF3, sheet: 0xF7FAFF, gap: 0xB0B0B8)]
        let side: CGFloat = small ? 490 : 424, low: CGFloat = small ? 352 : 375, step: CGFloat = small ? 168 : 160
        for (i, paper) in papers.enumerated() { floor(low + CGFloat(i) * step, side, thick: small ? 56 : 46, paper, fine: !small) }
        let top = low + 2 * step
        if small { return hole(top, side, NSRect(x: -0.37, y: -0.07, width: 0.44, height: 0.44), wall: 0xC9503A, 0xFF8E76, 0xF87A61) }
        for (x, y) in [(0.03, 0.03), (-0.36, -0.36), (0.03, -0.36)] {
            hole(top, side, NSRect(x: x, y: y, width: 0.33, height: 0.33), wall: 0xC0C5CE, 0xDFE5EE, 0xE3E8F0)
        }
        hole(top, side, NSRect(x: -0.36, y: 0.03, width: 0.33, height: 0.33), wall: 0xB17970, 0xFFBBAC, 0xF8A998)
    }
    rim(plate, 5, rgb(0xFFFFFF, 0.55), rgb(0xFFFFFF, 0.06))
}

func bitmap(_ px: Int, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw()
    NSGraphicsContext.current = nil
    return rep
}

/// Drawn once at full size, then scaled: shadows are in pixels, whatever the size.
func master(small: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 1024, height: 1024))
    image.addRepresentation(bitmap(1024) { draw(small: small) })
    return image
}

let dir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
let full = master(small: false), small = master(small: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let rep = bitmap(px) { (px < 64 ? small : full).draw(in: NSRect(x: 0, y: 0, width: px, height: px)) }
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
    }
}
