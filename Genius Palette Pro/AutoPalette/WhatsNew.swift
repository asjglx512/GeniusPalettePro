import SwiftUI

enum WhatsNew {
    /// Newest first. Add a block here for each release.
    static let entries: [(version: String, items: [String])] = [
        ("0.5.1", [
            "Rig Check opens on the whole show: pick the fixture inside it.",
            "Release At End option for Rig Check cue lists.",
            "The Auto Rig Check wizard asks for the channel numbers to test.",
            "Archive: clearer list, double-click All to tick every tab, much faster import.",
            "Undo for deleting cues, presets, macros and archive items (Edit menu).",
            "Native emitter palettes are marked with a star.",
            "A Go menu and a Help menu with support links.",
        ]),
    ]
}

struct WhatsNewView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("What's New").font(.title2.weight(.semibold))
                ForEach(WhatsNew.entries, id: \.version) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Version \(e.version)").font(.headline)
                        ForEach(e.items, id: \.self) { Text("• " + $0).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(width: 460, height: 420)
    }
}
