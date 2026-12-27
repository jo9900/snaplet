import AppKit

/// The last used style of each tool family. Highlighter strokes keep their own color and width.
struct AnnotationStyles {
    static let presets: [(name: String, color: NSColor)] = [
        (String(localized: "Red"), NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)),
        (String(localized: "Yellow"), NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)),
        (String(localized: "Green"), NSColor(srgbRed: 0.16, green: 0.71, blue: 0.27, alpha: 1)),
        (String(localized: "Blue"), NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)),
        (String(localized: "Black"), NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    ]

    private let defaults: UserDefaults?
    private var inkColor = Self.presets[0].color
    private var highlightColor = Self.presets[1].color
    private var inkWidth: CGFloat = 3
    private var highlightWidth: CGFloat = 16
    private(set) var fontSize: CGFloat = 24

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        inkColor = readColor("inkColor") ?? inkColor
        highlightColor = readColor("highlightColor") ?? highlightColor
        inkWidth = readSize("inkWidth", in: 1...30) ?? inkWidth
        highlightWidth = readSize("highlightWidth", in: 1...30) ?? highlightWidth
        fontSize = readSize("fontSize", in: 8...200) ?? fontSize
    }

    static func matches(_ first: NSColor, _ second: NSColor) -> Bool {
        guard let first = components(first), let second = components(second) else { return false }
        return zip(first, second).allSatisfy { abs($0 - $1) < 0.01 }
    }

    func color(for tool: AnnotationTool) -> NSColor { tool == .highlighter ? highlightColor : inkColor }
    func strokeWidth(for tool: AnnotationTool) -> CGFloat { tool == .highlighter ? highlightWidth : inkWidth }

    mutating func setColor(_ color: NSColor, for tool: AnnotationTool) {
        if tool == .highlighter { highlightColor = color } else { inkColor = color }
        defaults?.set(Self.components(color), forKey: tool == .highlighter ? "highlightColor" : "inkColor")
    }

    mutating func setStrokeWidth(_ width: CGFloat, for tool: AnnotationTool) {
        if tool == .highlighter { highlightWidth = width } else { inkWidth = width }
        defaults?.set(Double(width), forKey: tool == .highlighter ? "highlightWidth" : "inkWidth")
    }

    mutating func setFontSize(_ size: CGFloat) {
        fontSize = size
        defaults?.set(Double(size), forKey: "fontSize")
    }

    private static func components(_ color: NSColor) -> [Double]? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Double($0) }
    }

    private func readColor(_ key: String) -> NSColor? {
        guard let values = defaults?.array(forKey: key) as? [Double], values.count == 3 else { return nil }
        return NSColor(srgbRed: values[0], green: values[1], blue: values[2], alpha: 1)
    }

    private func readSize(_ key: String, in range: ClosedRange<Double>) -> CGFloat? {
        guard let value = defaults?.object(forKey: key) as? Double, range.contains(value) else { return nil }
        return CGFloat(value)
    }
}
