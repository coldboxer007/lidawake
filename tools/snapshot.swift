// Renders the real menu bar panel to docs/screenshot-*.png with live data from the installed lidawake.
// Run: swiftc -D SNAPSHOT -parse-as-library app/Lidawake.swift tools/snapshot.swift -o build/snapshot && build/snapshot
import SwiftUI

@main struct Snapshot {
    @MainActor static func main() async {
        _ = NSApplication.shared
        let m = Model()
        await m.refresh()
        try? FileManager.default.createDirectory(atPath: "docs", withIntermediateDirectories: true)
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let view = NSHostingView(rootView: Panel(m: m).background(.regularMaterial))
            view.appearance = NSAppearance(named: look)
            let win = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
            win.contentView = view; win.setContentSize(view.fittingSize); win.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(600))
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/screenshot-\(name).png"))
            print("wrote docs/screenshot-\(name).png \(view.bounds.size)")
        }
    }
}
