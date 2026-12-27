// A stand-in menu bar app for our store media: one icon from SF Symbols with a small menu.
// usage: DemoIcon <sf-symbol> <name> <position: points from the right end of the menu bar>
import AppKit
let a = CommandLine.arguments, app = NSApplication.shared
app.setActivationPolicy(.accessory)
if a.count > 3, let p = Double(a[3]) { UserDefaults.standard.set(p, forKey: "NSStatusItem Preferred Position \(a[1])") }
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
item.autosaveName = a[1]
let image = NSImage(systemSymbolName: a[1], accessibilityDescription: a[2])
if image == nil { print("no symbol \(a[1])"); exit(1) }
image!.isTemplate = true; item.button!.image = image
let menu = NSMenu(); menu.addItem(withTitle: a[2], action: nil, keyEquivalent: ""); item.menu = menu
app.run()
