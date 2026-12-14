import CoreGraphics
import CoreText
import Foundation

enum Teleport {
    static let width = 960
    static let height = 540
    static let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

    static func context() -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmap)
    }

    static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    static let duration = 0.24

    struct Silhouette {
        let image: CGImage
        let frame: CGRect
    }

    static func difference(_ foreground: CGImage, from background: CGImage) -> Silhouette? {
        guard let live = context(), let plate = context(),
              let pixels = live.data?.assumingMemoryBound(to: UInt8.self),
              let room = plate.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        live.draw(foreground, in: bounds)
        plate.draw(background, in: bounds)
        let binSize = 16
        var columns = [Int](repeating: 0, count: (width + binSize - 1) / binSize)
        var rows = [Int](repeating: 0, count: (height + binSize - 1) / binSize)
        var samples = 0
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let red = abs(Int(pixels[offset]) - Int(room[offset]))
                let green = abs(Int(pixels[offset + 1]) - Int(room[offset + 1]))
                let blue = abs(Int(pixels[offset + 2]) - Int(room[offset + 2]))
                let delta = max(red, green, blue)
                let opacity = min(255, max(0, (delta - 12) * 9))
                pixels[offset] = UInt8(Int(pixels[offset]) * opacity / 255)
                pixels[offset + 1] = UInt8(Int(pixels[offset + 1]) * opacity / 255)
                pixels[offset + 2] = UInt8(Int(pixels[offset + 2]) * opacity / 255)
                pixels[offset + 3] = UInt8(opacity)
                if opacity > 160 {
                    columns[x / binSize] += 1
                    rows[(height - 1 - y) / binSize] += 1
                    samples += 1
                }
            }
        }

        guard samples >= 400, let image = live.makeImage() else { return nil }
        // Discard sparse differences near the edges, such as webcam noise or a moving shadow.
        func occupiedRange(_ bins: [Int]) -> Range<Int> {
            let margin = samples / 20
            var count = 0
            var lower = 0
            var upper = bins.count
            for (index, bin) in bins.enumerated() {
                count += bin
                if count <= margin { lower = index + 1 }
                if count >= samples - margin {
                    upper = index + 1
                    break
                }
            }
            return (lower * binSize)..<(upper * binSize)
        }
        let x = occupiedRange(columns)
        let y = occupiedRange(rows)
        let frame = CGRect(x: x.lowerBound, y: y.lowerBound, width: x.count, height: y.count)
        return Silhouette(image: image, frame: frame.intersection(bounds))
    }

    static func transition(live: CGImage, plate: CGImage, silhouette: Silhouette?, amount: CGFloat) -> CGImage? {
        if amount <= 0.16 { return live }
        if amount >= 1 { return plate }
        guard let canvas = context() else { return nil }
        let split = unit((amount - 0.16) / 0.34)
        let subject = silhouette?.frame ?? CGRect(x: 355, y: 65, width: 250, height: 350)
        canvas.draw(plate, in: bounds)

        if split < 1 {
            if let silhouette {
                drawStrips(silhouette.image, on: canvas, split: split)
            }
            // Keep the source and plate aligned until the first strips pull apart.
            if split < 0.4 || silhouette == nil {
                canvas.setAlpha(silhouette == nil ? 1 - split : 1 - split / 0.4)
                canvas.draw(live, in: bounds)
            }
        }
        canvas.setAlpha(1)

        // A single burst of tapered ink lines hangs in the empty room for a few frames.
        let tail = unit((amount - 0.23) / 0.77)
        let strength = min(1, tail * 7) * pow(1 - tail, 1.6)
        drawSpeedLines(on: canvas, around: subject, tail: tail, strength: strength)
        drawGlint(on: canvas, around: subject, strength: max(0, 1 - abs(amount - 0.40) / 0.19))
        return canvas.makeImage()
    }

    private static func drawStrips(_ image: CGImage, on canvas: CGContext, split: CGFloat) {
        let bandHeight: CGFloat = 5
        for index in 0..<(height / Int(bandHeight)) {
            let y = CGFloat(index) * bandHeight
            let variation = CGFloat((index * 47 + 19) % 101) / 100
            let offset = split * split * (24 + 195 * variation) * (index.isMultiple(of: 3) ? -1 : 1)
            let stretch = 1 + split * (0.08 + variation * 0.30)
            let expanded = bounds.width * stretch
            let thickness = bandHeight * (1 - split * (0.30 + variation * 0.64))
            canvas.saveGState()
            canvas.clip(to: CGRect(x: 0, y: y, width: bounds.width, height: thickness))
            canvas.setAlpha(1 - split * (0.38 + variation * 0.57))
            canvas.draw(image, in: CGRect(x: (bounds.width - expanded) / 2 + offset,
                                          y: 0, width: expanded, height: bounds.height))
            canvas.restoreGState()
        }
    }

    private static func drawSpeedLines(on canvas: CGContext, around subject: CGRect,
                                       tail: CGFloat, strength: CGFloat) {
        for index in 0..<43 {
            let vertical = CGFloat((index * 47 + 9) % 103) / 102
            let variation = CGFloat((index * 31 + 7) % 97) / 96
            let direction: CGFloat = index.isMultiple(of: 4) ? -1 : 1
            let y = subject.midY + (vertical - 0.5) * max(150, subject.height) * 1.12
            let start = subject.midX + (variation - 0.58) * max(130, subject.width)
                + direction * tail * (35 + 60 * variation)
            let end = start + direction * (45 + variation * 150) * (0.9 + 0.5 * tail)
            let weight: CGFloat = index.isMultiple(of: 6) ? 3.5 : 1.5
            let alpha = strength * (0.42 + variation * 0.58)
            let ink = index.isMultiple(of: 3)
                ? color(0.02, 0.045, 0.085, alpha)
                : color(0.78 + variation * 0.22, 0.90 + variation * 0.10, 1, alpha)
            canvas.setFillColor(ink)
            canvas.beginPath()
            canvas.move(to: CGPoint(x: start, y: y))
            canvas.addLine(to: CGPoint(x: start + (end - start) * 0.24, y: y + weight))
            canvas.addLine(to: CGPoint(x: end, y: y + 0.4))
            canvas.addLine(to: CGPoint(x: start + (end - start) * 0.20, y: y - weight * 0.45))
            canvas.closePath()
            canvas.fillPath()
        }
    }

    private static func drawGlint(on canvas: CGContext, around subject: CGRect, strength: CGFloat) {
        guard strength > 0 else { return }
        let center = CGPoint(x: subject.midX + min(20, subject.width * 0.10),
                             y: min(bounds.maxY - 16, subject.maxY - subject.height * 0.12))
        let radius = 14 + 18 * strength
        let gradient = CGGradient(colorsSpace: colorSpace,
                                  colors: [color(0.94, 0.99, 1, strength * 0.76),
                                           color(0.40, 0.75, 1, strength * 0.25),
                                           color(0.28, 0.63, 1, 0)] as CFArray,
                                  locations: [0, 0.24, 1])
        if let gradient {
            canvas.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                      endCenter: center, endRadius: radius, options: [])
        }
        canvas.setFillColor(color(0.96, 0.99, 1, strength))
        canvas.beginPath()
        canvas.move(to: CGPoint(x: center.x - radius * 1.4, y: center.y))
        canvas.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius * 0.54), control: center)
        canvas.addQuadCurve(to: CGPoint(x: center.x + radius * 1.4, y: center.y), control: center)
        canvas.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius * 0.54), control: center)
        canvas.addQuadCurve(to: CGPoint(x: center.x - radius * 1.4, y: center.y), control: center)
        canvas.fillPath()
    }

    private static func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }

    static func standby() -> CGImage? {
        guard let canvas = context() else { return nil }
        canvas.setFillColor(color(0.063, 0.063, 0.094))
        canvas.fill(bounds)
        let font = CTFontCreateWithName("Menlo" as CFString, 20, nil)
        let label = NSAttributedString(string: "VANISH CAM  /  CAMERA OFF",
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                         NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(0.69, 0.66, 0.80)])
        let line = CTLineCreateWithAttributedString(label)
        let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        canvas.textPosition = CGPoint(x: (Double(width) - lineWidth) / 2, y: 264)
        CTLineDraw(line, canvas)
        return canvas.makeImage()
    }

    static func demoRoom(occupied: Bool) -> CGImage? {
        guard let canvas = context() else { return nil }
        func fill(_ rect: CGRect, _ fill: CGColor) {
            canvas.setFillColor(fill)
            canvas.fill(rect)
        }
        func oval(_ rect: CGRect, _ fill: CGColor) {
            canvas.setFillColor(fill)
            canvas.fillEllipse(in: rect)
        }

        let wall = CGGradient(colorsSpace: colorSpace, colors: [
            color(0.13, 0.12, 0.23), color(0.33, 0.23, 0.40), color(0.27, 0.17, 0.24)
        ] as CFArray, locations: [0, 0.55, 1])!
        canvas.drawLinearGradient(wall, start: CGPoint(x: 0, y: 510), end: CGPoint(x: 960, y: 120),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        fill(CGRect(x: 0, y: 0, width: 960, height: 120), color(0.10, 0.08, 0.15))
        fill(CGRect(x: 0, y: 115, width: 960, height: 6), color(0.27, 0.21, 0.32))
        fill(CGRect(x: 68, y: 208, width: 250, height: 252), color(0.12, 0.10, 0.19))
        fill(CGRect(x: 77, y: 218, width: 232, height: 233), color(0.20, 0.19, 0.36))
        oval(CGRect(x: 153, y: 310, width: 80, height: 80), color(0.95, 0.58, 0.53))
        fill(CGRect(x: 77, y: 276, width: 232, height: 28), color(0.27, 0.23, 0.41))
        fill(CGRect(x: 77, y: 244, width: 232, height: 30), color(0.23, 0.22, 0.39))
        fill(CGRect(x: 186, y: 218, width: 6, height: 233), color(0.12, 0.10, 0.19))
        fill(CGRect(x: 77, y: 319, width: 232, height: 6), color(0.12, 0.10, 0.19))

        fill(CGRect(x: 782, y: 122, width: 7, height: 225), color(0.70, 0.46, 0.39))
        let shade = CGMutablePath()
        shade.move(to: CGPoint(x: 727, y: 340))
        shade.addLine(to: CGPoint(x: 845, y: 340))
        shade.addLine(to: CGPoint(x: 822, y: 405))
        shade.addLine(to: CGPoint(x: 750, y: 405))
        shade.closeSubpath()
        canvas.addPath(shade)
        canvas.setFillColor(color(0.95, 0.64, 0.46))
        canvas.fillPath()
        fill(CGRect(x: 83, y: 83, width: 175, height: 62), color(0.20, 0.15, 0.27))
        for index in 0..<6 {
            let x = CGFloat(128 + index * 14)
            oval(CGRect(x: x, y: 146 + CGFloat((index * 19) % 47), width: 26, height: 53),
                 color(0.26, 0.36 + CGFloat(index) * 0.018, 0.35))
        }

        if occupied {
            oval(CGRect(x: 332, y: -118, width: 294, height: 365), color(0.38, 0.22, 0.57))
            fill(CGRect(x: 454, y: 235, width: 59, height: 51), color(0.67, 0.39, 0.36))
            oval(CGRect(x: 411, y: 243, width: 145, height: 166), color(0.77, 0.48, 0.41))
            oval(CGRect(x: 401, y: 324, width: 166, height: 99), color(0.11, 0.08, 0.17))
            oval(CGRect(x: 406, y: 267, width: 18, height: 67), color(0.11, 0.08, 0.17))
            oval(CGRect(x: 543, y: 267, width: 18, height: 67), color(0.11, 0.08, 0.17))
            fill(CGRect(x: 438, y: 309, width: 34, height: 5), color(0.15, 0.11, 0.21))
            fill(CGRect(x: 497, y: 309, width: 34, height: 5), color(0.15, 0.11, 0.21))
            oval(CGRect(x: 473, y: 274, width: 25, height: 6), color(0.47, 0.24, 0.28))
        }
        return canvas.makeImage()
    }
}
