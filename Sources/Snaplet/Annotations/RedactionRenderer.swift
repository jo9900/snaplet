import CoreGraphics

/// Draws an opaque mosaic that never reads the pixels it covers. Averaging or blurring the
/// original content can be reversed, so the tint comes only from the pixels around the area.
enum RedactionRenderer {
    static func draw(_ rect: CGRect, image: CGImage, pointSize: CGSize, in context: CGContext) {
        let scaleX = CGFloat(image.width) / pointSize.width
        let scaleY = CGFloat(image.height) / pointSize.height
        // Cover whole source pixels, so no edge pixel is blended with the original.
        let pixels = CGRect(x: rect.minX * scaleX, y: rect.minY * scaleY,
                            width: rect.width * scaleX, height: rect.height * scaleY)
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !pixels.isEmpty else { return }
        let tint = surroundingColor(of: pixels, in: image)
        let block = max(8 * scaleX, (pixels.width * pixels.height / 2000).squareRoot()).rounded(.up)

        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        func fill(_ area: CGRect, shade: CGFloat) {
            context.setFillColor(CGColor(srgbRed: tint[0] + shade, green: tint[1] + shade,
                                         blue: tint[2] + shade, alpha: 1))
            context.fill(CGRect(x: area.minX / scaleX, y: area.minY / scaleY,
                                width: area.width / scaleX, height: area.height / scaleY))
        }
        fill(pixels, shade: 0)
        // Shift the pattern away from black and white, where shades would be clipped.
        let direction: CGFloat = tint.reduce(0, +) > 1.5 ? -1 : 1
        for row in 0..<Int((pixels.height / block).rounded(.up)) {
            for column in 0..<Int((pixels.width / block).rounded(.up)) {
                let area = CGRect(x: pixels.minX + CGFloat(column) * block, y: pixels.minY + CGFloat(row) * block,
                                  width: block, height: block).intersection(pixels)
                fill(area, shade: direction * noise(column: column, row: row) * 0.28)
            }
        }
    }

    /// A fixed pattern in 0..<1, independent of the image.
    private static func noise(column: Int, row: Int) -> CGFloat {
        var value = UInt32(truncatingIfNeeded: column &* 374_761_393 &+ row &* 668_265_263)
        value = (value ^ (value >> 13)) &* 1_274_126_177
        return CGFloat((value ^ (value >> 16)) & 0xFF) / 256
    }

    private static func surroundingColor(of rect: CGRect, in image: CGImage) -> [CGFloat] {
        let edges = [CGRect(x: rect.minX, y: rect.minY - 1, width: rect.width, height: 1),
                     CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: 1),
                     CGRect(x: rect.minX - 1, y: rect.minY, width: 1, height: rect.height),
                     CGRect(x: rect.maxX, y: rect.minY, width: 1, height: rect.height)]
        let imageRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var sums = [0, 0, 0]
        var count = 0
        for edge in edges where imageRect.contains(edge) {
            guard let strip = image.cropping(to: edge),
                  let context = CGContext(data: nil, width: strip.width, height: strip.height, bitsPerComponent: 8,
                                          bytesPerRow: strip.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.draw(strip, in: CGRect(x: 0, y: 0, width: strip.width, height: strip.height))
            guard let data = context.data else { continue }
            let bytes = data.assumingMemoryBound(to: UInt8.self)
            for pixel in 0..<(strip.width * strip.height) {
                for channel in 0..<3 { sums[channel] += Int(bytes[pixel * 4 + channel]) }
            }
            count += strip.width * strip.height
        }
        guard count > 0 else { return [0.5, 0.5, 0.5] }
        return sums.map { CGFloat($0) / CGFloat(count) / 255 }
    }
}
