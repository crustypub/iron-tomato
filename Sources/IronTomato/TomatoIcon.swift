import AppKit

enum TomatoIcon {
    /// Monochrome silhouette for the menu bar. Template images follow the menu bar appearance.
    static let template: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            let body = NSBezierPath(ovalIn: NSRect(x: 2.1, y: 1.8, width: 13.8, height: 11.4))
            body.fill()

            let center = NSPoint(x: 9, y: 12.6)
            let crown = NSBezierPath()
            for index in 0..<10 {
                let angle = CGFloat(index) * .pi / 5 + .pi / 2
                let isTip = index % 2 == 0
                let radiusX: CGFloat = isTip ? 4.4 : 1.3
                let radiusY: CGFloat = isTip ? 2.4 : 0.9
                let point = NSPoint(x: center.x + cos(angle) * radiusX, y: center.y + sin(angle) * radiusY)
                if index == 0 {
                    crown.move(to: point)
                } else {
                    crown.line(to: point)
                }
            }
            crown.close()
            crown.fill()

            let stem = NSBezierPath()
            stem.move(to: NSPoint(x: 9, y: 13.0))
            stem.curve(
                to: NSPoint(x: 11.2, y: 17.0),
                controlPoint1: NSPoint(x: 9.0, y: 14.6),
                controlPoint2: NSPoint(x: 10.0, y: 16.2)
            )
            stem.lineWidth = 1.7
            stem.lineCapStyle = .round
            stem.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
