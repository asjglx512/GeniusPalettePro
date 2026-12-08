import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name { static let showSetup = Notification.Name("showSetup") }

/// A short, skippable setup: the Eos fixture library, then optionally an Eos show.
struct FirstRunSetup: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var pickingLibrary = false
    @State private var pickingShow = false

    private var libraryLoaded: Bool { !m.fixtureIndex.isEmpty }
    private var showLoaded: Bool { m.eosShow != nil }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Set Up Genius Palette Pro").font(.title3.weight(.semibold))
                WizardSteps(titles: ["Fixture Library", "Eos Show", "How It Works", "Finish"], at: step)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            Divider().overlay(Theme.hairline)
            Group {
                switch step {
                case 0: card("ETC Fixture Library",
                             "Download the fixture library zip from ETC, then choose it here. It gives every fixture its Eos personality.",
                             done: libraryLoaded, doneText: "Library Loaded", busy: m.calBusy,
                             button: libraryLoaded ? "Choose a Different Zip" : "Choose Library Zip") { pickingLibrary = true }
                case 1: card("Eos Show (Optional)",
                             "In Eos choose File, Export, ASCII, then choose that file here to bring in your patch, names and custom personalities.",
                             done: showLoaded, doneText: "Show Loaded: \(m.eosShowFile)", busy: false,
                             button: showLoaded ? "Choose a Different File" : "Choose Eos ASCII") { pickingShow = true }
                case 2:
                    VStack(alignment: .leading, spacing: 18) {
                        tourRow("1.circle.fill", "Add Fixtures", "Choose them from the Eos library or a GDTF.")
                        tourRow("2.circle.fill", "Make Palettes", "Color and beam palettes are built for each fixture type.")
                        tourRow("3.circle.fill", "Rig Check", "Build cue lists that test every unit.")
                        tourRow("4.circle.fill", "Export", "Send an ASCII file to Eos with Merge Data on.")
                    }.padding(32).frame(maxWidth: .infinity, alignment: .leading)
                default:
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.accent)
                        Text("You're Ready").font(.title3.weight(.semibold))
                        Text("Add fixtures to start making palettes. This guide is always in the Help menu.").foregroundStyle(Theme.inkDim).multilineTextAlignment(.center)
                    }.padding(40)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(Theme.hairline)
            HStack {
                Button { finish() } label: { Text(step == 3 ? "Close" : "Skip Setup").frame(width: 120) }.keyboardShortcut(.cancelAction)
                Spacer()
                if step > 0 { Button { step -= 1 } label: { Text("Back").frame(width: 120) } }
                if step < 3 { Button { step += 1 } label: { Text(step == 0 && !libraryLoaded ? "Skip" : "Next").frame(width: 120) }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction) }
                else { Button { finish(addFixtures: true) } label: { Text("Add Fixtures").frame(width: 120) }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction).disabled(!libraryLoaded) }
            }.padding(16)
        }
        .frame(width: 560, height: 420).background(Theme.bg).appearance()
        .fileImporter(isPresented: $pickingLibrary, allowedContentTypes: [.zip]) { r in if case .success(let u) = r { m.importCalibration(url: u) } }
        .fileImporter(isPresented: $pickingShow, allowedContentTypes: [UTType(filenameExtension: "asc") ?? .plainText, .plainText] + ["esf3d", "esf2", "esf"].compactMap { UTType(filenameExtension: $0) }) { r in
            if case .success(let u) = r { m.loadShow(url: u) }
        }
    }

    private func tourRow(_ icon: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: Theme.fTitle, weight: .semibold))
                Text(detail).foregroundStyle(Theme.inkDim)
            }
        }
    }

    private func card(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, done: Bool, doneText: String, busy: Bool, button: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: Theme.fTitle, weight: .semibold))
            Text(detail).foregroundStyle(Theme.inkDim).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(action: action) { Text(busy ? "Reading…" : button).frame(minWidth: 160) }.disabled(busy)
                if busy { ProgressView().controlSize(.small) }
                else if done { Label(doneText, systemImage: "checkmark.circle.fill").foregroundStyle(Color.green) }
            }
            if !m.status.isEmpty { Text(m.status).font(.caption).foregroundStyle(m.statusIsError ? Color.red : Theme.inkDim).fixedSize(horizontal: false, vertical: true) }
            Spacer()
        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finish(addFixtures: Bool = false) {
        UserDefaults.standard.set(true, forKey: "onboarded")
        dismiss()
        if addFixtures { m.showEosPicker = true }
    }
}
