import AppKit

enum StatusItemArtwork {
    static func symbol(_ name: String, accessibilityDescription: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        image?.isTemplate = true
        return image
    }

    static func progressRing(progress: Double, state: FocusClock.State) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let oval = rect.insetBy(dx: 2.5, dy: 2.5)
            NSColor.secondaryLabelColor.withAlphaComponent(0.35).setStroke()
            let background = NSBezierPath(ovalIn: oval)
            background.lineWidth = 2
            background.stroke()

            NSColor.labelColor.setStroke()
            let foreground = NSBezierPath()
            let start: CGFloat = 90
            let amount: CGFloat
            switch state {
            case .idle: amount = 0
            case .completed: amount = 360
            default: amount = CGFloat(min(1, max(0, progress))) * 360
            }
            foreground.appendArc(
                withCenter: NSPoint(x: rect.midX, y: rect.midY),
                radius: oval.width / 2,
                startAngle: start,
                endAngle: start - amount,
                clockwise: true
            )
            foreground.lineWidth = 2
            foreground.lineCapStyle = .round
            foreground.stroke()

            if state == .paused {
                let pause = NSString(string: "Ⅱ")
                pause.draw(
                    at: NSPoint(x: 5.5, y: 3.5),
                    withAttributes: [
                        .font: NSFont.systemFont(ofSize: 8, weight: .bold),
                        .foregroundColor: NSColor.labelColor
                    ]
                )
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
