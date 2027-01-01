import AppKit
import WrkspacesCore

/// Menu bar icons, picked under the grid. All are template images, so macOS
/// tints them for light and dark menu bars like its own icons. They only move on a switch (`flashed`).
enum IconStyle: String, CaseIterable {
    case window, blob, flower, ring, stack

    static var saved: IconStyle {
        get { UserDefaults.standard.string(forKey: "icon").flatMap(IconStyle.init) ?? .stack }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "icon") }
    }
}

func mascot(_ style: IconStyle, workspace n: Int, of count: Int) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        switch style {
        case .window: drawWindow(n)
        case .blob: drawBlob(n)
        case .flower: drawFlower(n, of: count)
        case .ring: drawRing(n, of: count)
        case .stack: drawStack()
        }
        return true
    }
    image.isTemplate = true
    return image
}

/// The icon during a switch: in `color`, fading back to `plain`. The stack moves too: `rise` goes from 0 to 1
/// as the workspace picked comes up on top.
func flashed(_ style: IconStyle, workspace n: Int, of count: Int, _ color: NSColor, plain: NSColor, rise: CGFloat) -> NSImage {
    guard style == .stack else { return tinted(mascot(style, workspace: n, of: count), color) }
    return NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        drawStack(rise: rise, picked: color, others: plain)
        return true
    }
}

/// Template images draw black outside the menu bar: coloured here instead.
func tinted(_ icon: NSImage, _ color: NSColor) -> NSImage {
    NSImage(size: icon.size, flipped: false) { r in
        icon.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        return true
    }
}

private let center = NSPoint(x: 9, y: 9)

/// Eyes look left on workspaces 1–3, ahead on 4–6 and right on 7–9.
private func lookOffset(_ n: Int) -> CGFloat { CGFloat((n - 1) / 3 - 1) * 1.5 }

private func punch(_ draw: () -> Void) {
    NSGraphicsContext.current?.compositingOperation = .destinationOut
    draw()
    NSGraphicsContext.current?.compositingOperation = .sourceOver
}

/// A little window with eyes.
private func drawWindow(_ n: Int) {
    NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 14, height: 13), xRadius: 3.5, yRadius: 3.5).fill()
    // Hollow out the window below its title bar.
    punch { NSBezierPath(roundedRect: NSRect(x: 3.5, y: 3.5, width: 11, height: 7.5), xRadius: 2, yRadius: 2).fill() }
    for x in [6.5, 11.5] {
        NSBezierPath(ovalIn: NSRect(x: x - 1.25 + lookOffset(n), y: 5.25, width: 2.5, height: 2.5)).fill()
    }
}

/// A round blob with punched-out eyes.
private func drawBlob(_ n: Int) {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 2, y: 2.5))
    p.curve(to: NSPoint(x: 9, y: 15.5), controlPoint1: NSPoint(x: 1, y: 10), controlPoint2: NSPoint(x: 4, y: 15.5))
    p.curve(to: NSPoint(x: 16, y: 2.5), controlPoint1: NSPoint(x: 14, y: 15.5), controlPoint2: NSPoint(x: 17, y: 10))
    p.close()
    p.fill()
    punch {
        for x in [6.5, 11.5] {
            NSBezierPath(ovalIn: NSRect(x: x - 1.5 + lookOffset(n), y: 6, width: 3, height: 3)).fill()
        }
    }
}

/// One petal per workspace: 1 at the top, then clockwise. The current one is solid,
/// the others faint (template images only have alpha to play with).
private func drawFlower(_ n: Int, of count: Int) {
    for i in 0..<count {
        let t = NSAffineTransform()
        t.translateX(by: center.x, yBy: center.y)
        t.rotate(byDegrees: 90 - CGFloat(i) * 360 / CGFloat(count))
        let petal = NSBezierPath(ovalIn: NSRect(x: 2, y: -1.9, width: 6.8, height: 3.8))
        petal.transform(using: t as AffineTransform)
        NSColor.black.withAlphaComponent(i + 1 == n ? 1 : 0.3).setFill()
        petal.fill()
    }
    NSColor.black.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 1.7, y: center.y - 1.7, width: 3.4, height: 3.4)).fill()
}

/// One ring segment per workspace, the first n of them thick.
private func drawRing(_ n: Int, of count: Int) {
    let step = 360 / CGFloat(count)
    for i in 0..<count {
        let start = 90 - CGFloat(i) * step - 3
        let p = NSBezierPath()
        p.appendArc(withCenter: center, radius: 6.5, startAngle: start, endAngle: start - step + 6, clockwise: true)
        p.lineWidth = i < n ? 3 : 1
        p.lineCapStyle = .round
        p.stroke()
    }
}

/// Three floors, the top one in use: one per workspace would blur from 7 up. The one picked goes up
/// while the last one goes down: they pass each other where they overlap, so the swap does not show.
private func drawStack(rise t: CGFloat = 1, picked: NSColor = .black, others: NSColor = .black) {
    let low: CGFloat = 4.6, step: CGFloat = 4.4
    let up = (y: low + step * (1 + t), color: picked)
    let down = (y: low + step * (2 - t), color: others.withAlphaComponent(1 - 0.4 * t))
    for floor in [(y: low, color: others.withAlphaComponent(0.35))] + (t < 0.5 ? [up, down] : [down, up]) {
        let corners = [NSPoint(x: 9, y: floor.y + 3.7), NSPoint(x: 16.5, y: floor.y), NSPoint(x: 9, y: floor.y - 3.7), NSPoint(x: 1.5, y: floor.y)]
        let p = NSBezierPath()
        p.move(to: NSPoint(x: (corners[3].x + corners[0].x) / 2, y: (corners[3].y + corners[0].y) / 2))
        for i in 0..<4 { p.appendArc(from: corners[i], to: corners[(i + 1) % 4], radius: 1.1) }
        p.close()
        punch {  // a gap all around, or the floors would run into one another
            NSColor.black.set()
            p.lineWidth = 2
            p.stroke()
            p.fill()
        }
        floor.color.setFill()
        p.fill()
    }
}

let updateAmber = NSColor(srgbRed: 0.96, green: 0.65, blue: 0.14, alpha: 1)  // #F5A524: seen, without alarming
