import CoreGraphics
import Foundation

struct CapturedImage {
    let image: CGImage
    let pointSize: CGSize

    /// A cropped CGImage keeps the whole display alive in memory; this copy owns only its pixels.
    static func detached(_ image: CGImage) -> CGImage {
        guard let space = image.colorSpace,
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
    }
}

enum CaptureError: LocalizedError {
    case alreadyCapturing
    case permissionDenied
    case noDisplay
    case invalidRegion

    var errorDescription: String? {
        switch self {
        case .alreadyCapturing: return String(localized: "A screenshot is already in progress.")
        case .permissionDenied: return String(localized: "Screen capture access is required.")
        case .noDisplay: return String(localized: "No available display could be captured.")
        case .invalidRegion: return String(localized: "The selected region could not be captured.")
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .permissionDenied:
            return String(localized: """
                Enable Snaplet in System Settings → Privacy & Security → Screen Recording \
                (or Screen & System Audio Recording), then reopen Snaplet. \
                Snaplet only takes screenshots; it does not record video or audio.
                """)
        case .noDisplay, .invalidRegion: return String(localized: "Try taking the screenshot again.")
        case .alreadyCapturing: return String(localized: "Finish the current selection or press Escape.")
        }
    }
}
