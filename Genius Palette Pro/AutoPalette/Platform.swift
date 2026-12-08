import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
import IOKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(AppKit)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

/// Everything that differs between the Mac and the iPad lives here, so the rest of the app is the same code on both.
enum Platform {
    /// A stable id for this device that the licence is tied to.
    static var deviceID: String {
        #if canImport(AppKit)
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(svc) }
        return (IORegistryEntryCreateCFProperty(svc, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? "unknown"
        #else
        return UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
        #endif
    }

    /// Held modifier keys, used for click-to-extend selections. A touch screen has none.
    static var shiftDown: Bool {
        #if canImport(AppKit)
        NSEvent.modifierFlags.contains(.shift)
        #else
        false
        #endif
    }
    static var commandDown: Bool {
        #if canImport(AppKit)
        NSEvent.modifierFlags.contains(.command)
        #else
        false
        #endif
    }
    static var optionDown: Bool {
        #if canImport(AppKit)
        NSEvent.modifierFlags.contains(.option)
        #else
        false
        #endif
    }

    /// The app's own folder for shows. On the iPad it is visible in the Files app.
    static var showsFolder: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base
    }
}

/// Alerts and file pickers. The Mac runs them modally and the iPad presents them, so every call takes a completion.
enum Dialog {
    static func confirm(title: String, message: String, button: String, destructive: Bool = false, then: @escaping () -> Void) {
        #if canImport(AppKit)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: button).hasDestructiveAction = destructive
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn { then() }
        #else
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: button, style: destructive ? .destructive : .default) { _ in then() })
        UIKitPresenter.present(a)
        #endif
    }

    static func prompt(title: String, message: String = "", placeholder: String, button: String, then: @escaping (String) -> Void) {
        #if canImport(AppKit)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        a.accessoryView = field
        a.addButton(withTitle: button); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        then(field.stringValue)
        #else
        let a = UIAlertController(title: title, message: message.isEmpty ? nil : message, preferredStyle: .alert)
        a.addTextField { $0.placeholder = placeholder; $0.autocapitalizationType = .words }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: button, style: .default) { _ in then(a.textFields?.first?.text ?? "") })
        UIKitPresenter.present(a)
        #endif
    }

    /// Asks where to save. On the Mac the completion gets the chosen file. On the iPad it gets a temporary file to write into,
    /// and the Files picker (internal storage, iCloud, or a USB drive) then copies it where the user chooses.
    static func save(name: String, types: [UTType], title: String? = nil, prompt: String? = nil, then: @escaping (URL) -> Void) {
        #if canImport(AppKit)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = types
        if let title { panel.title = title }
        if let prompt { panel.prompt = prompt }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        then(url)
        #else
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(name)
        then(tmp)
        guard FileManager.default.fileExists(atPath: tmp.path) else { return }
        let picker = UIDocumentPickerViewController(forExporting: [tmp], asCopy: true)
        UIKitPresenter.present(picker)
        #endif
    }

    /// Asks which file to open. On the iPad the picker lists every location in the Files app, including a plugged-in USB drive.
    static func open(types: [UTType], then: @escaping (URL) -> Void) {
        #if canImport(AppKit)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        then(url)
        #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        let proxy = PickerProxy(then: then)
        picker.delegate = proxy
        objc_setAssociatedObject(picker, &PickerProxy.key, proxy, .OBJC_ASSOCIATION_RETAIN)
        UIKitPresenter.present(picker)
        #endif
    }
}

#if !canImport(AppKit)
final class PickerProxy: NSObject, UIDocumentPickerDelegate {
    static var key = 0
    let then: (URL) -> Void
    init(then: @escaping (URL) -> Void) { self.then = then }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let u = urls.first { then(u) }
    }
}

enum UIKitPresenter {
    static func present(_ vc: UIViewController) {
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(vc, animated: true)
    }
}
#endif

extension Platform {
    /// Posted when the app is about to quit or go to the background, so the show is saved.
    static var terminateNotification: Notification.Name {
        #if canImport(AppKit)
        NSApplication.willTerminateNotification
        #else
        UIApplication.willResignActiveNotification
        #endif
    }
}

extension Platform {
    static var deviceName: String {
        #if canImport(AppKit)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.name
        #endif
    }
    static var osName: String {
        #if canImport(AppKit)
        "macOS"
        #else
        "iPadOS"
        #endif
    }
}

extension URL.BookmarkCreationOptions {
    /// A bookmark that keeps access to a file the user picked. On the iPad every bookmark does this already.
    static var scoped: URL.BookmarkCreationOptions {
        #if canImport(AppKit)
        .withSecurityScope
        #else
        []
        #endif
    }
}
extension URL.BookmarkResolutionOptions {
    static var scoped: URL.BookmarkResolutionOptions {
        #if canImport(AppKit)
        .withSecurityScope
        #else
        []
        #endif
    }
}

/// A tick box on both platforms (SwiftUI's own only exists on the Mac).
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Theme.accent : .secondary)
                configuration.label
            }
        }.buttonStyle(.plain)
    }
}

extension View {
    @ViewBuilder func checkbox() -> some View {
        #if canImport(AppKit)
        self.toggleStyle(.checkbox)
        #else
        self.toggleStyle(CheckboxToggleStyle())
        #endif
    }
    /// Keyboard commands that only exist with a Mac keyboard focus. On the iPad the same actions are in the menus.
    @ViewBuilder func onDeleteKey(_ action: @escaping () -> Void) -> some View {
        #if canImport(AppKit)
        self.onDeleteCommand(perform: action)
        #else
        self
        #endif
    }
    @ViewBuilder func onCopyKey(_ action: @escaping () -> [NSItemProvider]) -> some View {
        #if canImport(AppKit)
        self.onCopyCommand(perform: action)
        #else
        self
        #endif
    }
    @ViewBuilder func onPasteKey(_ action: @escaping () -> Void) -> some View {
        #if canImport(AppKit)
        self.onPasteCommand(of: [.text]) { _ in action() }
        #else
        self
        #endif
    }
}

/// A vertical split with a draggable divider on the Mac, and a plain stack on the iPad.
struct VSplit<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if canImport(AppKit)
        VSplitView { content }
        #else
        VStack(spacing: 0) { content }
        #endif
    }
}

extension View {
    @ViewBuilder func onExitKey(_ action: @escaping () -> Void) -> some View {
        #if canImport(AppKit)
        self.onExitCommand(perform: action)
        #else
        self
        #endif
    }
}

struct HeldKeys: OptionSet {
    let rawValue: Int
    static let shift = HeldKeys(rawValue: 1), command = HeldKeys(rawValue: 2), option = HeldKeys(rawValue: 4)
}
extension Platform {
    static var held: HeldKeys {
        var k: HeldKeys = []
        if shiftDown { k.insert(.shift) }
        if commandDown { k.insert(.command) }
        if optionDown { k.insert(.option) }
        return k
    }
}

extension View {
    /// The Mac settings window has a fixed size; on the iPad the sheet sizes itself.
    @ViewBuilder func settingsFrame() -> some View {
        #if canImport(AppKit)
        self.frame(width: 900, height: 580)
        #else
        self
        #endif
    }
    /// Gives the iPad a Settings sheet (opened from the sidebar). On the Mac, Settings is its own window.
    @ViewBuilder func settingsSheet() -> some View {
        #if canImport(AppKit)
        self
        #else
        self.modifier(SettingsSheetModifier())
        #endif
    }
}

#if !canImport(AppKit)
struct SettingsSheetModifier: ViewModifier {
    @EnvironmentObject var m: AppModel
    @State private var open = false
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .showSettings)) { _ in open = true }
            .fullScreenCover(isPresented: $open) {
                NavigationStack {
                    SettingsView().environmentObject(m)
                        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { open = false } } }
                }
            }
    }
}
#endif

extension Platform {
    static var startPanelWidth: CGFloat {
        #if canImport(AppKit)
        400
        #else
        460
        #endif
    }
}

extension Platform {
    static var settingsSidebarWidth: CGFloat {
        #if canImport(AppKit)
        210
        #else
        230
        #endif
    }
}

extension View {
    /// The iPad's Settings button: a cog at the top left of the sidebar. On the Mac, Settings is in the app menu.
    @ViewBuilder func settingsCog() -> some View {
        #if canImport(AppKit)
        self
        #else
        self.toolbar { CogToolbar() }
        #endif
    }
}

#if !canImport(AppKit)
struct CogToolbar: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) { CogButton() }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { CogButton() }
        }
    }
}
struct CogButton: View {
    var body: some View {
        Button { openAppSettings() } label: {
            Image(systemName: "gearshape").font(.system(size: 19, weight: .medium)).frame(width: 36, height: 36)
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink)
    }
}
#endif
