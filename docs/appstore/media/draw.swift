import Cocoa
// draw CAPTURES OUTDIR: the four App Store pictures and the layers of the video, no window opens.
// The bars are drawn from vector in the layout of the captures (places are points of the 1280x720 screen); the Settings rows are cut one to one from captures.
let src = CommandLine.arguments[1], out = CommandLine.arguments[2]
func hex(_ v: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a) }
let ink = hex(0x1d1d1f), grey = hex(0x6e6e73), sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
var cg: CGContext!
func canvas(_ w: Int, _ h: Int, _ name: String, _ body: () -> Void) {
  cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: 1, y: -1); cg.interpolationQuality = .high
  NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true); body()
  let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "/" + name) as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, cg.makeImage()!, nil); CGImageDestinationFinalize(d) }
func saved(_ f: () -> Void) { cg.saveGState(); f(); cg.restoreGState() }
func fill(_ r: CGRect, _ radius: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
func shadowed(_ blur: CGFloat, _ dy: CGFloat, _ a: CGFloat, _ f: () -> Void) { saved { cg.setShadow(offset: CGSize(width: 0, height: -dy), blur: blur, color: hex(0x1d2a44, a).cgColor); cg.beginTransparencyLayer(auxiliaryInfo: nil); f(); cg.endTransparencyLayer() } }
func words(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ c: NSColor, _ kern: CGFloat = 0) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c, .kern: kern]) }
/// Baseline at y. align 0 left, .5 centre, 1 right
func say(_ t: NSAttributedString, _ x: CGFloat, _ y: CGFloat, _ align: CGFloat = 0) { cg.textPosition = .zero; let l = CTLineCreateWithAttributedString(t), b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
  saved { cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1); cg.textPosition = CGPoint(x: x - b.minX - b.width * align, y: y); CTLineDraw(l, cg) } }
func inkBox(_ i: CGImage) -> CGRect { let w = i.width, h = i.height; var b = [UInt8](repeating: 0, count: w * h)
  let c = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
  var x0 = w, x1 = 0, y0 = h, y1 = 0; for y in 0..<h { for x in 0..<w where b[y * w + x] > 110 { x0 = min(x0, x); x1 = max(x1, x + 1); y0 = min(y0, y); y1 = max(y1, y + 1) } }
  return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }

/// name of the symbol, and its ink in the capture: left, right, top, bottom in points
typealias Icon = (String, CGFloat, CGFloat, CGFloat, CGFloat)
let hidden: [Icon] = [("music.note", 723.5, 731.5, 8.5, 21.5), ("thermometer.medium", 751, 759.5, 7.5, 22), ("camera.fill", 777.5, 793, 8.5, 21), ("paintpalette.fill", 812, 827.5, 8.5, 21.5), ("cup.and.saucer.fill", 846.5, 863.5, 8.5, 21), ("doc.on.clipboard.fill", 883, 896, 7, 23), ("bolt.fill", 915.5, 925, 8, 22)]
let shown: [Icon] = [("timer", 1012.5, 1025.5, 8.5, 21.5), ("cloud.fill", 1044.5, 1060, 9.5, 20), ("magnifyingglass", 1078.5, 1091, 8.5, 21), ("switch.2", 1115, 1128, 8, 21.5)]
let always: [Icon] = [("globe", 716.5, 729.5, 8.5, 21.5), ("waveform", 749, 761, 8, 21.5), ("shield.lefthalf.filled", 780.5, 791.5, 8.5, 21.5)]
var cache: [String: (CGImage, CGRect)] = [:]
/// Draws a symbol at its place; s is pixels for one point.
func icon(_ i: Icon, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ a: CGFloat = 1, dx: CGFloat = 0, color: NSColor = ink) {
  if cache[i.0] == nil { let im = NSImage(systemSymbolName: i.0, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 160, weight: .medium))!; var r = CGRect(origin: .zero, size: im.size); let c = im.cgImage(forProposedRect: &r, context: nil, hints: [.ctm: AffineTransform(scale: 2)])!; cache[i.0] = (c, inkBox(c)) }
  let (im, b) = cache[i.0]!, k = min((i.2 - i.1) * s / b.width, (i.4 - i.3) * s / b.height) * 1.0, cx = x + ((i.1 + i.2) / 2 + dx) * s, cy = y + (i.3 + i.4) / 2 * s
  let r = CGRect(x: cx - (b.midX) * k, y: cy - (b.midY) * k, width: CGFloat(im.width) * k, height: CGFloat(im.height) * k)
  saved { cg.setAlpha(a); cg.beginTransparencyLayer(auxiliaryInfo: nil); cg.translateBy(x: 0, y: r.midY * 2); cg.scaleBy(x: 1, y: -1); cg.draw(im, in: r); cg.setBlendMode(.sourceIn); cg.setFillColor(color.cgColor); cg.fill(r); cg.endTransparencyLayer() } }
func arrow(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, open: Bool, color: NSColor = ink) { let p = NSBezierPath(), t: CGFloat = open ? 985.55 : 988.5, v: CGFloat = open ? 988.5 : 985.55;
  p.move(to: NSPoint(x: x + t * s, y: y + 10.35 * s)); p.line(to: NSPoint(x: x + v * s, y: y + 15 * s)); p.line(to: NSPoint(x: x + t * s, y: y + 19.65 * s)); p.lineWidth = 2.1 * s; p.lineCapStyle = .round; p.lineJoinStyle = .round; color.setStroke(); p.stroke() }
func separator(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ a: CGFloat = 1, at p: CGFloat = 952) { fill(CGRect(x: x + p * s, y: y + 9.5 * s, width: 2 * s, height: 11 * s), s, ink.withAlphaComponent(a)) }
/// The system pointer, tip at p; u is the size of its height in pixels
func pointer(_ p: CGPoint, _ u: CGFloat) { saved { cg.setShadow(offset: CGSize(width: 0, height: -u * 0.05), blur: u * 0.12, color: NSColor.black.withAlphaComponent(0.35).cgColor); cg.beginTransparencyLayer(auxiliaryInfo: nil); cg.translateBy(x: p.x, y: p.y); cg.scaleBy(x: u / 264, y: u / 264); cg.setLineJoin(.round); cg.setLineCap(.round)
  func shape(_ g: CGFloat) { let h = CGMutablePath(); h.addLines(between: [CGPoint(x: 5, y: 14), CGPoint(x: 5, y: 203), CGPoint(x: 55, y: 163), CGPoint(x: 145, y: 158)]); h.closeSubpath(); cg.addPath(h); cg.setLineWidth(10 + g); cg.drawPath(using: .fillStroke); cg.move(to: CGPoint(x: 66, y: 158)); cg.addLine(to: CGPoint(x: 104, y: 249)); cg.setLineWidth(36 + g); cg.strokePath() }
  cg.setFillColor(.white); cg.setStrokeColor(.white); shape(34); cg.setFillColor(.black); cg.setStrokeColor(.black); shape(0); cg.endTransparencyLayer() } }

let left: CGFloat = 693.5, wide: CGFloat = 2560, s = wide / (1158 - left), x0: CGFloat = 160, bar = x0 - left * s, high: CGFloat = 270, rows: [CGFloat] = [830, 1230]
func strip(_ y: CGFloat, _ h: CGFloat = high) { shadowed(80, 24, 0.09) { fill(CGRect(x: x0, y: y, width: wide, height: h), 84, .white) } }
func page(_ n: Int, _ head: String, _ line: String, _ body: () -> Void) { canvas(2880, 1800, "hidden-appstore-\(n).png") { hex(0xf5f5f7).setFill(); cg.fill(CGRect(x: 0, y: 0, width: 2880, height: 1800))
  say(words(head, 208, .semibold, ink, -5), 1440, 420, 0.5); say(words(line, 84, .regular, grey, -1), 1440, 568, 0.5); body() } }
/// A part of a capture, one pixel for one pixel, its middle at the middle of the strip.
func cut(_ name: String, _ r: CGRect, _ y: CGFloat) { let d = CGImageSourceCreateWithURL(URL(fileURLWithPath: src + "/" + name) as CFURL, nil)!, im = CGImageSourceCreateImageAtIndex(d, 0, nil)!.cropping(to: r)!
  let q = CGRect(x: (1440 - r.width / 2).rounded(), y: (y - r.height / 2).rounded(), width: r.width, height: r.height); saved { cg.interpolationQuality = .none; cg.translateBy(x: 0, y: q.midY * 2); cg.scaleBy(x: 1, y: -1); cg.draw(im, in: q) } }

page(1, "Clear your menu bar.", "Click the arrow. Click again to bring it all back.") { for (n, y) in rows.enumerated() { strip(y); let t = y + high / 2 - 15 * s
  if n == 0 { for i in hidden { icon(i, bar, t, s) }; separator(bar, t, s) }; for i in shown { icon(i, bar, t, s) }; arrow(bar, t, s, open: n == 0); if n == 0 { pointer(CGPoint(x: bar + 989 * s, y: t + 20.5 * s), 172) } } }
page(2, "Some stay out of sight.", "Option-click the arrow to see them.") { for (n, y) in rows.enumerated() { strip(y); let t = y + high / 2 - 15 * s
  if n == 1 { for i in always { icon(i, bar, t, s) }; separator(bar, t, s, 0.34, at: 818) }; for i in hidden.suffix(3) + shown { icon(i, bar, t, s) }; separator(bar, t, s); arrow(bar, t, s, open: true); if n == 1 { pointer(CGPoint(x: bar + 989 * s, y: t + 20.5 * s), 172) } } }
page(3, "Show them your way.", "Click, use a shortcut, or just rest the pointer.") { for (y, top, h) in [(rows[0], 1310, 142), (rows[1], 1594, 136)] as [(CGFloat, CGFloat, CGFloat)] { strip(y); cut("settings-general.png", CGRect(x: 200, y: top, width: 2320, height: h), y + high / 2) } }
page(4, "Pick your arrow.", "Arrow, chevron, dot, or line.") { let h: CGFloat = 512, y = (rows[0] + rows[1] + high) / 2 - h / 2; strip(y, h); cut("settings-appearance.png", CGRect(x: 196, y: 2144, width: 2328, height: 278), y + h / 2) }

// the video: ground with the empty strip, and the words of each scene
canvas(1920, 1080, "video-ground.png") { hex(0xf5f5f7).setFill(); cg.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080)); shadowed(54, 16, 0.09) { fill(CGRect(x: 106, y: 590, width: 1708, height: 180), 56, .white) } }
for (n, t) in [("Clear your menu bar.", "Click the arrow."), ("Bring it all back.", "Click again."), ("Or just rest the pointer.", "Turn it on in Settings."), ("Some stay out of sight.", "Option-click the arrow to see them.")].enumerated() {
  canvas(1920, 1080, "video-words\(n + 1).png") { hex(0xf5f5f7).setFill(); cg.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080)); say(words(t.0, 139, .semibold, ink, -3.3), 960, 318, 0.5); say(words(t.1, 56, .regular, grey, -0.7), 960, 418, 0.5) } }
