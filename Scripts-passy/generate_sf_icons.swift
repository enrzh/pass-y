// Regenerates BitwardenResources/Icons.xcassets PDFs from SF Symbols (template images).
// usage: swift Scripts-passy/generate_sf_icons.swift BitwardenResources/Icons.xcassets
import AppKit

let map: [String: String] = [
    "archive24": "archivebox",
    "arrow-up": "arrow.up", "bank-account24": "building.columns",
    "camera16": "camera", "card24": "creditcard", "check-circle24": "checkmark.circle",
    "check16": "checkmark",
    "chevron-down16": "chevron.down", "chevron-down24": "chevron.down",
    "circle-x16": "xmark.circle", "circle-x24": "xmark.circle", "clock24": "clock",
    "close16": "xmark", "cog16": "gearshape", "cog24": "gearshape", "copy24": "doc.on.doc",
    "external-link16": "arrow.up.right.square",
    "external-link24": "arrow.up.right.square", "eye-slash24": "eye.slash", "eye24": "eye", "file-text24": "doc.text",
    "file-upload24": "square.and.arrow.up", "file24": "doc", "folder24": "folder",
    "globe24": "globe", "horizontal-dots16": "ellipsis",
    "id-card24": "person.text.rectangle", "information-circle24": "info.circle", "key24": "key",
    "locked24": "lock", "minus16": "minus",
    "other": "ellipsis.circle",
    "passkey24": "person.badge.key", "pencil32": "pencil", "plus16": "plus", "plus24": "plus",
    "plus32": "plus",
    "question-circle16": "questionmark.circle",
    "sharedFolder16": "folder.badge.person.crop",
    "sharedFolder24": "folder.badge.person.crop",
    "star24": "star", "sticky-note24": "note.text",
    "trash24": "trash", "unlocked24": "lock.open", "vault-settings": "lock.shield",
    "warning24": "exclamationmark.triangle",
]

let root = CommandLine.arguments[1]
var done = 0
for (name, symbol) in map {
    let dir = "\(root)/\(name).imageset"
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir),
          let pdf = files.first(where: { $0.hasSuffix(".pdf") }) else { print("skip \(name)"); continue }
    let digits = name.filter(\.isNumber)
    let size = CGFloat(Int(digits.suffix(2)) ?? 24)
    let canvas = (size == 12 || size == 16 || size == 24 || size == 32) ? size : 24
    var box = CGRect(x: 0, y: 0, width: canvas, height: canvas)
    let cfg = NSImage.SymbolConfiguration(pointSize: canvas * 0.72, weight: .regular)
    guard let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else {
        print("no symbol \(symbol)"); continue
    }
    // Rasterize the symbol at 12x into a transparent bitmap (vector symbols fill solid in PDF contexts),
    // then embed it in a PDF page so the asset keeps its single-file template format.
    let px = Int(canvas * 12)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let bctx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = bctx
    let s = img.size
    let scale = min(canvas / s.width, canvas / s.height, 1.0) * 12
    let w = s.width * scale, h = s.height * scale
    img.draw(in: CGRect(x: (CGFloat(px) - w) / 2, y: (CGFloat(px) - h) / 2, width: w, height: h),
             from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = rep.cgImage,
          let ctx = CGContext(URL(fileURLWithPath: "\(dir)/\(pdf)") as CFURL, mediaBox: &box, nil) else { continue }
    ctx.beginPDFPage(nil)
    ctx.draw(cg, in: box)
    ctx.endPDFPage(); ctx.closePDF()
    done += 1
}
print("wrote \(done) icons")
