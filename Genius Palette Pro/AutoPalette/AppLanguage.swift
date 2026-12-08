import SwiftUI

/// The app's language: English (US) unless the user picks another, set from the Start window or Settings and applied on relaunch.
enum AppLanguage {
    static let all: [(code: String, name: String)] = [("en-US", "English (US)"), ("en-GB", "English (UK)"), ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"), ("it", "Italiano")]

    /// First launch: English (US), whatever the system language is.
    static func applyDefault() {
        let d = UserDefaults.standard
        if d.bool(forKey: "languageChosen") { return }
        d.set(["en-US"], forKey: "AppleLanguages")
        d.set(true, forKey: "languageChosen")
    }

    static var current: String {
        let l = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first ?? "en-US"
        return all.first(where: { l.hasPrefix($0.code) })?.code ?? "en-US"
    }

    static func name(_ code: String) -> String { all.first(where: { $0.code == code })?.name ?? code }

    static func set(_ code: String) {
        UserDefaults.standard.set([code], forKey: "AppleLanguages")
        UserDefaults.standard.set(true, forKey: "languageChosen")
    }

    #if canImport(AppKit)
    static func relaunch() {
        let cfg = NSWorkspace.OpenConfiguration(); cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
    }
    #endif
}

/// A small language chooser for the Start window.
struct LanguageMenu: View {
    @State private var code = AppLanguage.current
    @State private var changed = false
    var body: some View {
        HStack(spacing: 10) {
            #if canImport(AppKit)
            Menu {
                ForEach(AppLanguage.all, id: \.code) { l in
                    Button { code = l.code; AppLanguage.set(l.code); changed = true } label: {
                        if l.code == code { Label(l.name, systemImage: "checkmark") } else { Text(l.name) }
                    }
                }
            } label: { Label(AppLanguage.name(code), systemImage: "globe") }
                .menuStyle(.borderlessButton).fixedSize()
            Button { AppLanguage.relaunch() } label: { Text(verbatim: "Relaunch") }.controlSize(.small)
                .opacity(changed ? 1 : 0).disabled(!changed).accessibilityHidden(!changed)   // always takes its space so the menu never moves
            #else
            Image(systemName: "globe").foregroundStyle(Theme.ink)
            Picker("", selection: Binding(get: { code }, set: { code = $0; AppLanguage.set($0); changed = true })) {
                ForEach(AppLanguage.all, id: \.code) { Text($0.name).tag($0.code) }
            }.pickerStyle(.menu).labelsHidden().tint(Theme.ink)
            if changed { Text("Reopen to Apply").font(.callout).foregroundStyle(.secondary) }
            #endif
        }
    }
}
