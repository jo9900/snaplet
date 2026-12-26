import AppKit

enum AnnotationRenderer {
    /// The caller supplies a context with its origin at the top left, measured in image points.
    /// A backdrop is the same image, already scaled for faster repeated drawing.
    static func draw(image: CGImage, backdrop: CGImage? = nil, pointSize: CGSize, annotations: [Annotation],
                     in context: CGContext, excluding excludedID: UUID? = nil) {
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: pointSize))
        context.saveGState()
        context.translateBy(x: 0, y: pointSize.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(backdrop ?? image, in: CGRect(origin: .zero, size: pointSize))
        context.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        for annotation in annotations where annotation.id != excludedID {
            switch annotation.tool {
            case .text:
                (annotation.text as NSString).draw(at: annotation.start, withAttributes: annotation.attributes)
            case .step:
                drawStep(annotation, in: context)
            case .redact:
                RedactionRenderer.draw(annotation.bounds, image: image, pointSize: pointSize, in: context)
            default:
                context.saveGState()
                if annotation.tool == .highlighter { context.setAlpha(0.4) }
                context.setStrokeColor(annotation.color.cgColor)
                context.setLineWidth(annotation.strokeWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.addPath(annotation.shapePath())
                context.strokePath()
                context.restoreGState()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    private static func drawStep(_ step: Annotation, in context: CGContext) {
        context.setFillColor(step.color.cgColor)
        context.fillEllipse(in: step.bounds)
        let rgb = step.color.usingColorSpace(.sRGB) ?? .black
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        // Shrink longer numbers so they stay inside the circle.
        let size = step.fontSize * (step.text.count > 2 ? 0.7 : 1)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .bold),
            .foregroundColor: luminance > 0.6 ? NSColor.black : NSColor.white
        ]
        let label = step.text as NSString
        let labelSize = label.size(withAttributes: attributes)
        label.draw(at: CGPoint(x: step.bounds.midX - labelSize.width / 2, y: step.bounds.midY - labelSize.height / 2),
                   withAttributes: attributes)
    }

    static func render(image: CGImage, pointSize: CGSize, annotations: [Annotation]) -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: CGFloat(image.width) / pointSize.width,
                        y: -CGFloat(image.height) / pointSize.height)
        draw(image: image, pointSize: pointSize, annotations: annotations, in: context)
        return context.makeImage()
    }
}
