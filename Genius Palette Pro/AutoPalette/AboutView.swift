import SwiftUI

struct AboutView: View {
    @State private var showTerms = false
    @State private var showBeta = false
    @AppStorage("gdtfShareUnlocked") private var gdtfShare = false
    @AppStorage("licensingOn") private var licensing = false
    @ObservedObject var lic = LicenseManager.shared

    private var version: String {
        let d = Bundle.main.infoDictionary
        return "Version \(d?["CFBundleShortVersionString"] as? String ?? "0") (\(d?["CFBundleVersion"] as? String ?? "0"))"
    }

    var body: some View {
        VStack(spacing: 12) {
            #if canImport(AppKit)
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            #else
            BrandMark(height: 96)
            #endif
            Text("Genius Palette Pro").font(.title2.bold())
            Text(version).font(.callout).foregroundStyle(.secondary)
            Text(!LicenseManager.enabled ? "" : lic.isLicensed ? "Licensed to \(lic.name)" : "Unlicensed").font(.caption).foregroundStyle(lic.isLicensed ? .green : .orange)
            Text("Builds Eos color and beam palettes, rig check cue lists, macros and show files from the Eos fixture library, with gel colors matched to each fixture's own calibration.")
                .font(.callout).multilineTextAlignment(.center).frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
            Text("Genius Palette Pro is an independent product. It is not made, endorsed or supported by Electronic Theatre Controls, Inc. (ETC). Eos, ETC and related names are trademarks of their owners and are used only to describe compatibility.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                Text("Includes GDTF").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                GDTFLogo(height: 30)
            }
            Text("Gel color data from Lee, Rosco and Gam via github.com/eosti/color-filter-sds (MIT).")
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
            HStack { Button("Terms and Conditions") { showTerms = true }; Button("Beta") { showBeta = true } }
            Text("© " + String(Calendar.current.component(.year, from: Date())) + " Genius Palette Pro").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(28).frame(width: 420)
        .sheet(isPresented: $showBeta) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Beta").font(.title3.bold())
                Toggle("GDTF Share", isOn: $gdtfShare)
                #if !BETA_LOCK
                if LicenseManager.available { Toggle("Licensing", isOn: $licensing).onChange(of: licensing) { _ in lic.reload(); lic.objectWillChange.send() } }
                #endif
                HStack { Spacer(); Button("Done") { showBeta = false }.keyboardShortcut(.defaultAction) }
            }.padding(20).frame(width: 300)
        }
        .sheet(isPresented: $showTerms) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Terms and Conditions").font(.title3.bold())
                ScrollView { Text(AboutView.terms).font(.callout).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(height: 340)
                HStack { Spacer(); Button("Close") { showTerms = false }.keyboardShortcut(.defaultAction) }
            }.padding(20).frame(width: 520)
        }
    }

    static let terms = """
    1. About these terms
    By installing or using Genius Palette Pro ("the Software") you agree to these terms. If you do not agree, do not use the Software.

    2. No affiliation with ETC
    The Software is an independent product. It is not affiliated with, authorised, sponsored or endorsed by Electronic Theatre Controls, Inc. ("ETC") or any other lighting manufacturer. Eos, Eos Family, ETC, Source Four and all other product names, logos and trademarks belong to their respective owners. They are used only to identify the products the Software works with. ETC does not support the Software and cannot help with problems caused by it.

    3. Licence
    You may install and use the Software for your own lighting work. You may not sell, sublicense, or redistribute it, or remove any notices from it, without written permission.

    4. Third-party data
    The Software can read GDTF files, Eos show files and the Eos fixture library that you supply. You are responsible for having the right to use those files. The Software does not include or distribute ETC's fixture library. Gel colour data from Lee, Rosco and Gam is used through the open "color-filter-sds" dataset (MIT licence).

    5. Check everything before you rely on it
    The Software produces show files, palettes, presets and cue lists that you import into a lighting console. Results can be approximate or wrong, for example gel matches and fixture personalities. Always check generated files on a test show before using them in a live performance. You are responsible for the safety of your rig and your show.

    6. No warranty
    The Software is provided "as is", without warranty of any kind, express or implied, including fitness for a particular purpose, accuracy, and non-infringement.

    7. Limit of liability
    To the fullest extent permitted by law, the author is not liable for any loss or damage arising from use of the Software, including lost or corrupted show files, lost rehearsal or performance time, equipment damage, injury, or indirect or consequential loss. Back up your show files before importing anything.

    8. Changes
    These terms may change in later versions. Continued use means you accept the updated terms.

    9. Governing law
    These terms are governed by the laws of England and Wales.
    """
}
