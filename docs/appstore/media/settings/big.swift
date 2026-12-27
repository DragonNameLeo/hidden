import Cocoa
// Loaded into the app for the Settings pictures only: the app draws its own window at BIG times the size, so a screenshot is sharp.
@_cdecl("bigStart") public func bigStart() { DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
  let k = Double(ProcessInfo.processInfo.environment["BIG"] ?? "2")!, tab = ProcessInfo.processInfo.environment["TAB"] ?? "General"
  guard let w = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }), let root = w.contentView else { print("no window"); return }
  func seg(_ v: NSView) -> NSSegmentedControl? { if let s = v as? NSSegmentedControl { return s }; for x in v.subviews { if let s = seg(x) { return s } }; return nil }
  if let s = seg(root), let n = (0..<s.segmentCount).first(where: { s.label(forSegment: $0) == tab }) { s.selectedSegment = n; NSApp.sendAction(s.action!, to: s.target, from: s) }
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
    NSApp.appearance = NSAppearance(named: .aqua); let size = root.frame.size, sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: size.width * k, height: size.height * k)); sv.drawsBackground = false; sv.borderType = .noBorder; sv.allowsMagnification = true; sv.maxMagnification = 4; sv.hasVerticalScroller = false
    w.contentView = sv; root.translatesAutoresizingMaskIntoConstraints = true; root.autoresizingMask = []; root.frame = NSRect(origin: .zero, size: size); sv.documentView = root
    w.minSize = .zero; w.maxSize = NSSize(width: 9999, height: 9999); w.setFrame(w.frameRect(forContentRect: NSRect(x: 40, y: 40, width: size.width * k, height: size.height * k)), display: true); sv.frame = w.contentView!.frame
    sv.setMagnification(k, centeredAt: .zero); func pane(_ v: NSView) -> NSScrollView? { for x in v.subviews { if let s = x as? NSScrollView { return s }; if let s = pane(x) { return s } }; return nil }
    if let p = pane(root), let d = p.documentView, let y = ProcessInfo.processInfo.environment["DOWN"].flatMap(Double.init) { d.scroll(NSPoint(x: 0, y: y)) }
    w.makeFirstResponder(nil); w.orderFrontRegardless(); NSLog("big: %@ %@", NSStringFromSize(size), NSStringFromRect(w.frame)) } } }
