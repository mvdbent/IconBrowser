import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// File type for "Copy Image" of an SF Symbol, like the SF Symbols app.
enum SymbolImageFormat: String, CaseIterable, Identifiable {
    case png, svg
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

/// Symbol scale (small / medium / large), as in `Image.Scale`.
enum SymbolImageScale: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    var imageScale: Image.Scale {
        switch self {
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        }
    }

    var label: Text {
        switch self {
        case .small: return Text("Small", comment: "SF Symbol scale in Copy Image As.")
        case .medium: return Text(String(localized: "sfsymbols.scale.medium", defaultValue: "Medium", comment: "SF Symbol scale in Copy Image As (not the weight Medium)."))
        case .large: return Text("Large", comment: "SF Symbol scale in Copy Image As.")
        }
    }
}

/// The settings of "Copy Image As…"; "Copy Image" uses the last ones. Stored in the preferences.
struct SymbolCopySettings: Equatable {
    var format: SymbolImageFormat = .png
    var pointSize: Double = 100
    var pixelScale: Double = 2
    var symbolScale: SymbolImageScale = .medium

    static let formatKey = "symbolCopyFormat"
    static let pointSizeKey = "symbolCopyPointSize"
    static let pixelScaleKey = "symbolCopyPixelScale"
    static let symbolScaleKey = "symbolCopySymbolScale"

    static var saved: SymbolCopySettings {
        let defaults = UserDefaults.standard
        var settings = SymbolCopySettings()
        if let raw = defaults.string(forKey: formatKey), let format = SymbolImageFormat(rawValue: raw) { settings.format = format }
        if defaults.object(forKey: pointSizeKey) != nil { settings.pointSize = defaults.double(forKey: pointSizeKey) }
        if defaults.object(forKey: pixelScaleKey) != nil { settings.pixelScale = defaults.double(forKey: pixelScaleKey) }
        if let raw = defaults.string(forKey: symbolScaleKey), let scale = SymbolImageScale(rawValue: raw) { settings.symbolScale = scale }
        return settings
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(format.rawValue, forKey: Self.formatKey)
        defaults.set(pointSize, forKey: Self.pointSizeKey)
        defaults.set(pixelScale, forKey: Self.pixelScaleKey)
        defaults.set(symbolScale.rawValue, forKey: Self.symbolScaleKey)
    }
}

/// Renders an SF Symbol in a preview style to PNG or SVG and puts it on the pasteboard.
///
/// There's no public API for a symbol's outlines, so SVG goes through PDF: SwiftUI's
/// `ImageRenderer` draws symbols as vector paths into a PDF context, and `PDFPathsToSVG`
/// reads those paths (public CGPDF scanner API) and writes them as SVG.
@MainActor
enum SymbolExport {
    /// Copies the symbol as an image in the given settings. Returns `false` if rendering failed.
    @discardableResult
    static func copyImage(name: String, style: SymbolPreviewStyle, settings: SymbolCopySettings) -> Bool {
        let item = NSPasteboardItem()
        switch settings.format {
        case .png:
            guard let png = pngData(name: name, style: style, settings: settings) else { return false }
            item.setData(png, forType: .png)
        case .svg:
            guard let svg = svg(name: name, style: style, settings: settings) else { return false }
            item.setData(Data(svg.utf8), forType: NSPasteboard.PasteboardType(UTType.svg.identifier))
            // Also as text, so it can be pasted into code editors and design tools.
            item.setString(svg, forType: .string)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
        return true
    }

    /// Copy Name: the name (e.g. "speaker.plus") as text, plus the symbol as an image in the same
    /// pasteboard item, like Copy for logos (link and image). Text editors and code paste the
    /// name; image apps (Preview, design tools) paste the image.
    ///
    /// The image follows the Copy Image settings (format, size, scale). With SVG it goes in as
    /// SVG data only, not as text, so the text stays the name; a PNG is added after it for apps
    /// that can't read SVG (such as Preview).
    @discardableResult
    static func copyNameAndImage(name: String, style: SymbolPreviewStyle) -> SymbolImageFormat {
        let item = NSPasteboardItem()
        let settings = SymbolCopySettings.saved
        // The preferred format first: apps take the first type they understand.
        if settings.format == .svg, let svg = svg(name: name, style: style, settings: settings) {
            item.setData(Data(svg.utf8), forType: NSPasteboard.PasteboardType(UTType.svg.identifier))
        }
        var pngSettings = settings
        pngSettings.format = .png
        if let png = pngData(name: name, style: style, settings: pngSettings) {
            item.setData(png, forType: .png)
        }
        item.setString(name, forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
        return settings.format
    }

    /// Saves the symbol to a file with a save panel that has the Copy Image As options below it
    /// (like Export in Preview). Starts from, and keeps, the same settings as Copy Image.
    /// Returns `nil` when cancelled, otherwise whether writing succeeded, with the format used.
    static func save(name: String, style: SymbolPreviewStyle) async -> (saved: Bool, format: SymbolImageFormat)? {
        let options = SymbolSaveOptions(settings: SymbolCopySettings.saved)
        let panel = NSSavePanel()
        options.panel = panel
        panel.nameFieldStringValue = "\(name).\(options.settings.format.rawValue)"
        // Show "speaker.plus.svg" instead of "speaker.plus", so you can see the format.
        panel.isExtensionHidden = false
        options.applyFormat()
        let accessory = NSHostingView(rootView: SymbolSaveAccessory(options: options))
        accessory.frame.size = accessory.fittingSize
        panel.accessoryView = accessory

        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url else { return nil }

        var settings = options.settings
        settings.pointSize = min(max(settings.pointSize, 1), 2000)
        settings.pixelScale = min(max(settings.pixelScale, 1), 8)
        settings.save()

        let data: Data?
        switch settings.format {
        case .png: data = pngData(name: name, style: style, settings: settings)
        case .svg: data = svg(name: name, style: style, settings: settings).map { Data($0.utf8) }
        }
        guard let data, (try? data.write(to: url)) != nil else { return (false, settings.format) }
        return (true, settings.format)
    }

    static func pngData(name: String, style: SymbolPreviewStyle, settings: SymbolCopySettings) -> Data? {
        let renderer = ImageRenderer(content: content(name: name, style: style, settings: settings))
        renderer.scale = max(settings.pixelScale, 1)
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    static func svg(name: String, style: SymbolPreviewStyle, settings: SymbolCopySettings) -> String? {
        let renderer = ImageRenderer(content: content(name: name, style: style, settings: settings))
        let data = NSMutableData()
        var pageSize = CGSize.zero
        renderer.render { size, draw in
            pageSize = size
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        guard pageSize != .zero else { return nil }
        return PDFPathsToSVG.convert(pdf: data as Data, size: pageSize)
    }

    /// The symbol as drawn for export: point size, weight, scale and colours. Semantic colours
    /// (Primary, Secondary, …) follow the app's current light or dark appearance.
    private static func content(name: String, style: SymbolPreviewStyle, settings: SymbolCopySettings) -> some View {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return Image(systemName: name)
            .font(.system(size: max(settings.pointSize, 1), weight: style.weight.fontWeight))
            .imageScale(settings.symbolScale.imageScale)
            .modifier(SymbolRendering(mode: style.mode, primary: style.primary.color, accent: style.accent.color))
            .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

// MARK: - Save panel options

/// The options below the save panel, and the panel they update when the format changes.
@MainActor
@Observable
private final class SymbolSaveOptions {
    var settings: SymbolCopySettings {
        didSet { if settings.format != oldValue.format { applyFormat() } }
    }
    weak var panel: NSSavePanel?

    init(settings: SymbolCopySettings) {
        self.settings = settings
    }

    /// Limits the panel to the chosen type and swaps the extension in the file name (.png ↔ .svg).
    func applyFormat() {
        guard let panel else { return }
        let type: UTType = settings.format == .svg ? .svg : .png
        panel.allowedContentTypes = [type]
        let base = (panel.nameFieldStringValue as NSString).deletingPathExtension
        let current = (panel.nameFieldStringValue as NSString).pathExtension.lowercased()
        // Only replace a real format extension: "speaker.plus" has no .png/.svg to drop.
        let stem = SymbolImageFormat(rawValue: current) != nil ? base : panel.nameFieldStringValue
        panel.nameFieldStringValue = "\(stem).\(settings.format.rawValue)"
    }
}

/// Format, point size, pixel scale and symbol scale, in the layout of Copy Image As.
private struct SymbolSaveAccessory: View {
    @Bindable var options: SymbolSaveOptions

    var body: some View {
        Form {
            Picker(selection: $options.settings.format) {
                ForEach(SymbolImageFormat.allCases) { format in
                    Text(verbatim: format.label).tag(format)
                }
            } label: {
                Text("Format:", comment: "Label of the file format picker below the save panel of an SF Symbol.")
            }
            .fixedSize()

            TextField(value: $options.settings.pointSize, format: .number.precision(.fractionLength(0...1))) {
                Text("Point Size:", comment: "Label of the point size field in Copy Image As.")
            }
            .frame(width: 160)

            TextField(value: $options.settings.pixelScale, format: .number.precision(.fractionLength(0...1))) {
                Text("Pixel Scale:", comment: "Label of the pixel scale field in Copy Image As (1 = 1 pixel per point, 2 = Retina).")
            }
            .frame(width: 160)
            // SVG is a vector format: it has no pixels.
            .disabled(options.settings.format == .svg)

            Picker(selection: $options.settings.symbolScale) {
                ForEach(SymbolImageScale.allCases) { scale in
                    scale.label.tag(scale)
                }
            } label: {
                Text("Symbol Scale:", comment: "Label of the symbol scale picker in Copy Image As.")
            }
            .fixedSize()
        }
        .formStyle(.columns)
        .padding(16)
    }
}

// MARK: - PDF paths → SVG

/// Converts the vector paths of a one-page PDF (as drawn by `ImageRenderer`) to SVG: filled and
/// stroked paths with their colour and opacity, including nested form objects. Images,
/// text and shadings aren't needed for SF Symbols and are skipped.
private final class PDFPathsToSVG {
    private struct GraphicsState {
        var transform = CGAffineTransform.identity
        var fill = (r: 0.0, g: 0.0, b: 0.0)
        var stroke = (r: 0.0, g: 0.0, b: 0.0)
        var fillAlpha = 1.0
        var strokeAlpha = 1.0
        var lineWidth = 1.0
    }

    private var state = GraphicsState()
    private var stack: [GraphicsState] = []
    private var path = ""
    /// Last point in user space (before the transform), for the `v` and `y` curve operators.
    private var currentPoint = CGPoint.zero
    private var elements: [String] = []
    private let height: Double
    /// Resources (ExtGState, XObject) of the content stream being scanned.
    private var resources: [CGPDFDictionaryRef] = []

    private init(height: Double) {
        self.height = height
    }

    static func convert(pdf: Data, size: CGSize) -> String? {
        guard let provider = CGDataProvider(data: pdf as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let converter = PDFPathsToSVG(height: size.height)
        if let pageDictionary = page.dictionary {
            var pageResources: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(pageDictionary, "Resources", &pageResources), let pageResources {
                converter.resources.append(pageResources)
            }
        }
        let stream = CGPDFContentStreamCreateWithPage(page)
        converter.scan(stream)
        guard !converter.elements.isEmpty else { return nil }

        let w = format(size.width), h = format(size.height)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(w)" height="\(h)" viewBox="0 0 \(w) \(h)">
        \(converter.elements.joined(separator: "\n"))
        </svg>

        """
    }

    // MARK: Scanning

    private func scan(_ stream: CGPDFContentStreamRef) {
        let table = Self.operatorTable
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
    }

    private static func converter(_ info: UnsafeMutableRawPointer?) -> PDFPathsToSVG? {
        info.map { Unmanaged<PDFPathsToSVG>.fromOpaque($0).takeUnretainedValue() }
    }

    private static func numbers(_ scanner: CGPDFScannerRef, count: Int) -> [Double]? {
        var values: [Double] = []
        for _ in 0..<count {
            var value: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &value) else { return nil }
            values.append(Double(value))
        }
        return values.reversed()
    }

    /// All numbers on the operand stack (colour operators take 1, 3 or 4).
    private static func allNumbers(_ scanner: CGPDFScannerRef) -> [Double] {
        var values: [Double] = []
        var value: CGPDFReal = 0
        while CGPDFScannerPopNumber(scanner, &value) { values.append(Double(value)) }
        return values.reversed()
    }

    private static func name(_ scanner: CGPDFScannerRef) -> String? {
        var pointer: UnsafePointer<CChar>?
        guard CGPDFScannerPopName(scanner, &pointer), let pointer else { return nil }
        return String(cString: pointer)
    }

    private static let operatorTable: CGPDFOperatorTableRef = {
        let table = CGPDFOperatorTableCreate()!

        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            guard let c = converter(info) else { return }
            c.stack.append(c.state)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            guard let c = converter(info), let saved = c.stack.popLast() else { return }
            c.state = saved
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 6) else { return }
            let matrix = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
            c.state.transform = matrix.concatenating(c.state.transform)
        }
        CGPDFOperatorTableSetCallback(table, "w") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 1) else { return }
            c.state.lineWidth = n[0]
        }

        // Paths
        CGPDFOperatorTableSetCallback(table, "m") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 2) else { return }
            c.append("M", [CGPoint(x: n[0], y: n[1])])
        }
        CGPDFOperatorTableSetCallback(table, "l") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 2) else { return }
            c.append("L", [CGPoint(x: n[0], y: n[1])])
        }
        CGPDFOperatorTableSetCallback(table, "c") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 6) else { return }
            c.append("C", [CGPoint(x: n[0], y: n[1]), CGPoint(x: n[2], y: n[3]), CGPoint(x: n[4], y: n[5])])
        }
        CGPDFOperatorTableSetCallback(table, "v") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 4) else { return }
            c.append("C", [c.currentPoint, CGPoint(x: n[0], y: n[1]), CGPoint(x: n[2], y: n[3])])
        }
        CGPDFOperatorTableSetCallback(table, "y") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 4) else { return }
            let end = CGPoint(x: n[2], y: n[3])
            c.append("C", [CGPoint(x: n[0], y: n[1]), end, end])
        }
        CGPDFOperatorTableSetCallback(table, "h") { _, info in
            converter(info)?.path += "Z"
        }
        CGPDFOperatorTableSetCallback(table, "re") { scanner, info in
            guard let c = converter(info), let n = numbers(scanner, count: 4) else { return }
            let (x, y, w, h) = (n[0], n[1], n[2], n[3])
            c.append("M", [CGPoint(x: x, y: y)])
            c.append("L", [CGPoint(x: x + w, y: y)])
            c.append("L", [CGPoint(x: x + w, y: y + h)])
            c.append("L", [CGPoint(x: x, y: y + h)])
            c.path += "Z"
        }

        // Painting
        CGPDFOperatorTableSetCallback(table, "f") { _, info in converter(info)?.paint(fill: true, evenOdd: false, stroke: false) }
        CGPDFOperatorTableSetCallback(table, "F") { _, info in converter(info)?.paint(fill: true, evenOdd: false, stroke: false) }
        CGPDFOperatorTableSetCallback(table, "f*") { _, info in converter(info)?.paint(fill: true, evenOdd: true, stroke: false) }
        CGPDFOperatorTableSetCallback(table, "B") { _, info in converter(info)?.paint(fill: true, evenOdd: false, stroke: true) }
        CGPDFOperatorTableSetCallback(table, "B*") { _, info in converter(info)?.paint(fill: true, evenOdd: true, stroke: true) }
        CGPDFOperatorTableSetCallback(table, "b") { _, info in
            converter(info)?.path += "Z"
            converter(info)?.paint(fill: true, evenOdd: false, stroke: true)
        }
        CGPDFOperatorTableSetCallback(table, "b*") { _, info in
            converter(info)?.path += "Z"
            converter(info)?.paint(fill: true, evenOdd: true, stroke: true)
        }
        CGPDFOperatorTableSetCallback(table, "S") { _, info in converter(info)?.paint(fill: false, evenOdd: false, stroke: true) }
        CGPDFOperatorTableSetCallback(table, "s") { _, info in
            converter(info)?.path += "Z"
            converter(info)?.paint(fill: false, evenOdd: false, stroke: true)
        }
        CGPDFOperatorTableSetCallback(table, "n") { _, info in converter(info)?.path = "" }

        // Colours (sRGB, grey or CMYK, depending on the number of operands)
        for op in ["sc", "scn", "rg", "g", "k"] {
            CGPDFOperatorTableSetCallback(table, op) { scanner, info in
                guard let c = converter(info), let rgb = rgb(allNumbers(scanner)) else { return }
                c.state.fill = rgb
            }
        }
        for op in ["SC", "SCN", "RG", "G", "K"] {
            CGPDFOperatorTableSetCallback(table, op) { scanner, info in
                guard let c = converter(info), let rgb = rgb(allNumbers(scanner)) else { return }
                c.state.stroke = rgb
            }
        }

        // Opacity from the graphics state dictionary
        CGPDFOperatorTableSetCallback(table, "gs") { scanner, info in
            guard let c = converter(info), let key = name(scanner),
                  let gs = c.resource(category: "ExtGState", key: key) else { return }
            var alpha: CGPDFReal = 1
            if CGPDFDictionaryGetNumber(gs, "ca", &alpha) { c.state.fillAlpha = Double(alpha) }
            if CGPDFDictionaryGetNumber(gs, "CA", &alpha) { c.state.strokeAlpha = Double(alpha) }
        }

        // Nested form objects
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            guard let c = converter(info), let key = name(scanner) else { return }
            c.drawForm(named: key, scanner: scanner)
        }

        return table
    }()

    private static func rgb(_ components: [Double]) -> (r: Double, g: Double, b: Double)? {
        switch components.count {
        case 1: return (components[0], components[0], components[0])
        case 3: return (components[0], components[1], components[2])
        case 4:
            let k = components[3]
            return ((1 - components[0]) * (1 - k), (1 - components[1]) * (1 - k), (1 - components[2]) * (1 - k))
        default: return nil
        }
    }

    // MARK: Helpers

    private func resource(category: String, key: String) -> CGPDFDictionaryRef? {
        for dictionary in resources.reversed() {
            var group: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(dictionary, category, &group), let group else { continue }
            var item: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(group, key, &item), let item { return item }
        }
        return nil
    }

    private func drawForm(named key: String, scanner: CGPDFScannerRef) {
        for dictionary in resources.reversed() {
            var xobjects: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(dictionary, "XObject", &xobjects), let xobjects else { continue }
            var stream: CGPDFStreamRef?
            guard CGPDFDictionaryGetStream(xobjects, key, &stream), let stream,
                  let formDictionary = CGPDFStreamGetDictionary(stream) else { continue }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(formDictionary, "Subtype", &subtype), let subtype,
                  String(cString: subtype) == "Form" else { return }   // images are skipped

            stack.append(state)
            var matrix: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(formDictionary, "Matrix", &matrix), let matrix, CGPDFArrayGetCount(matrix) == 6 {
                var m = [CGPDFReal](repeating: 0, count: 6)
                for i in 0..<6 { CGPDFArrayGetNumber(matrix, i, &m[i]) }
                let transform = CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5])
                state.transform = transform.concatenating(state.transform)
            }
            var formResources: CGPDFDictionaryRef?
            let hasResources = CGPDFDictionaryGetDictionary(formDictionary, "Resources", &formResources)
            if hasResources, let formResources { resources.append(formResources) }

            let parent = CGPDFScannerGetContentStream(scanner)
            let content = CGPDFContentStreamCreateWithStream(stream, formResources ?? formDictionary, parent)
            scan(content)
            CGPDFContentStreamRelease(content)

            if hasResources { resources.removeLast() }
            state = stack.popLast() ?? GraphicsState()
            return
        }
    }

    /// Adds a path command; points are in user space and transformed to SVG coordinates
    /// (PDF's origin is bottom-left, SVG's top-left).
    private func append(_ command: String, _ points: [CGPoint]) {
        path += command
        for point in points {
            let p = point.applying(state.transform)
            path += Self.format(p.x) + " " + Self.format(height - p.y) + " "
        }
        if let last = points.last { currentPoint = last }
    }

    private func paint(fill: Bool, evenOdd: Bool, stroke: Bool) {
        defer { path = "" }
        guard !path.isEmpty else { return }
        var attributes: [String] = []
        if fill {
            attributes.append("fill=\"\(Self.hex(state.fill))\"")
            if state.fillAlpha < 1 { attributes.append("fill-opacity=\"\(Self.format(state.fillAlpha))\"") }
            if evenOdd { attributes.append("fill-rule=\"evenodd\"") }
        } else {
            attributes.append("fill=\"none\"")
        }
        if stroke {
            // Line width scaled with the transform (uniform scale is enough for symbols).
            let scale = sqrt(abs(state.transform.a * state.transform.d - state.transform.b * state.transform.c))
            attributes.append("stroke=\"\(Self.hex(state.stroke))\"")
            attributes.append("stroke-width=\"\(Self.format(state.lineWidth * scale))\"")
            if state.strokeAlpha < 1 { attributes.append("stroke-opacity=\"\(Self.format(state.strokeAlpha))\"") }
        }
        elements.append("<path d=\"\(path.trimmingCharacters(in: .whitespaces))\" \(attributes.joined(separator: " "))/>")
    }

    private static func hex(_ color: (r: Double, g: Double, b: Double)) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(color.r), byte(color.g), byte(color.b))
    }

    private static func format(_ value: Double) -> String {
        var text = String(format: "%.3f", value)
        while text.contains(".") && (text.hasSuffix("0") || text.hasSuffix(".")) { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    private static func format(_ value: CGFloat) -> String {
        format(Double(value))
    }
}
