import AppKit

/// Frames of ordinary windows for click-to-capture. Window titles are never read.
enum WindowFrames {
    @MainActor
    static func current() -> [CGRect] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let primary = NSScreen.screens.first,
              let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return frames(from: info, excludingProcess: ProcessInfo.processInfo.processIdentifier,
                      primaryHeight: primary.frame.height)
    }

    /// Window Server coordinates start at the top left of the primary display; AppKit's at the bottom left.
    static func frames(from info: [[String: Any]], excludingProcess ownProcess: Int32,
                       primaryHeight: CGFloat) -> [CGRect] {
        info.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  window[kCGWindowOwnerPID as String] as? Int != Int(ownProcess),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 40, frame.height >= 40 else { return nil }
            return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        }
    }

    /// The visible part of each window on one screen, in that screen's local coordinates.
    static func clipped(_ frames: [CGRect], to screen: CGRect) -> [CGRect] {
        frames.compactMap { frame in
            let visible = frame.intersection(screen)
            guard !visible.isNull, visible.width >= 2, visible.height >= 2 else { return nil }
            return visible.offsetBy(dx: -screen.minX, dy: -screen.minY)
        }
    }
}
