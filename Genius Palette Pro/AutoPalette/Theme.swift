import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

extension Color {
    /// One color for dark mode, another for light.
    init(dark: Color, light: Color) {
        #if canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
        #else
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #endif
    }
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// The look of the app: deep layered surfaces, large color tiles, one amber accent. Everything adapts to light and dark.
enum Theme {
    static let bg = Color(dark: Color(hex: 0x0B0C10), light: Color(hex: 0xF5F5F7))
    static let side = Color(dark: Color(hex: 0x12141A), light: Color(hex: 0xECECF0))
    static let panel = Color(dark: Color(hex: 0x14161D), light: Color.white)
    static let raised = Color(dark: Color(hex: 0x1E212B), light: Color(hex: 0xE4E4EA))
    static let well = Color(dark: Color(hex: 0x171A22), light: Color(hex: 0xE9E9EE))
    static let tile = Color(dark: Color(hex: 0x2A2D38), light: Color(hex: 0xD3D4DB))
    static let tileOff = Color(dark: Color(hex: 0x171A22), light: Color(hex: 0xE4E4EA))
    static let navy = Color(dark: Color(hex: 0x14297A), light: Color(hex: 0x2C4AAE))
    static let accent = Color(dark: Color(hex: 0xF5A524), light: Color(hex: 0xE08A00))
    static let onAccent = Color(hex: 0x1A1204)
    static let hairline = Color(dark: Color.white.opacity(0.09), light: Color.black.opacity(0.10))
    static let ink = Color(dark: Color(hex: 0xECECF1), light: Color(hex: 0x1D1D1F))
    static let inkDim = Color(dark: Color(hex: 0xAAB0C2), light: Color(hex: 0x555560))
    static let inkFaint = Color(dark: Color(hex: 0x6F7384), light: Color(hex: 0x8E8E93))
    /// A tile tone: as given in dark mode, the same hue washed out to a pale tint in light mode.
    static func tone(_ r: Double, _ g: Double, _ b: Double) -> Color {
        func mix(_ v: Double) -> Double { v * 0.14 + 0.93 * 0.86 }
        return Color(dark: Color(red: r, green: g, blue: b), light: Color(red: mix(r), green: mix(g), blue: mix(b)))
    }
    static func wash(_ a: Double) -> Color { Color(dark: Color.white.opacity(a), light: Color.black.opacity(a)) }
    static let crTiny: CGFloat = 4     // tags, checkboxes, hairline boxes
    static let crSmall: CGFloat = 8    // chips and the selected segment inside a control
    static let cr: CGFloat = 10        // controls
    static let crCard: CGFloat = 14    // cards and tiles
    static let crLarge: CGFloat = 18   // drop zones and large panels
    // Type scale (points)
    static let fMicro: CGFloat = 9     // badges
    static let fCaption: CGFloat = 10
    static let fSmall: CGFloat = 11
    static let fBody: CGFloat = 12
    static let fLabel: CGFloat = 13
    static let fTitle: CGFloat = 14
}

enum AppearanceChoice: String, CaseIterable { case system = "System", light = "Light", dark = "Dark"
    var scheme: ColorScheme? { self == .system ? nil : (self == .light ? .light : .dark) }
}

struct AppearanceModifier: ViewModifier {
    @AppStorage("appearance") private var choice = AppearanceChoice.system.rawValue
    func body(content: Content) -> some View { content.preferredColorScheme(AppearanceChoice(rawValue: choice)?.scheme) }
}
extension View { func appearance() -> some View { modifier(AppearanceModifier()) } }

struct EosCard: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            configuration.label
                .font(.system(size: Theme.fBody, weight: .semibold))
                .foregroundStyle(Theme.inkFaint)
            configuration.content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline))
    }
}

/// Plain buttons look like console soft keys.
struct EosKey: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: Theme.fBody, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(enabled ? Theme.ink : Theme.inkFaint)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(configuration.isPressed ? Theme.accent.opacity(0.35) : Theme.raised.opacity(enabled ? 1 : 0.5)))
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(Theme.hairline))
    }
}

/// The three work areas as console-style tabs.
struct TabStrip: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                typeTab(String(localized: "Color"), .color)
                typeTab(String(localized: "Beam"), .beam)
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well))
            Spacer()
        }
        .overlay {
            tab("Preview (\(m.selected.count))", .preview)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: Theme.cr).fill(Theme.well))
        }
    }
    private func typeTab(_ title: String, _ type: PaletteType) -> some View {
        let n = m.selected.filter { $0.type == type }.count
        return tab(LocalizedStringKey("\(title) (\(n))"), .fixture, on: (m.tab == .fixture || m.tab == .gels) && m.paletteType == type) { m.tab = .fixture; m.paletteType = type }
    }
    private func tab(_ title: LocalizedStringKey, _ t: AppModel.Tab, on: Bool? = nil, action: (() -> Void)? = nil) -> some View {
        let on = on ?? (m.tab == t)
        return Button { if let action { action() } else { m.tab = t } } label: {
            Text(title).font(.system(size: Theme.fLabel, weight: .semibold))
                .foregroundStyle(on ? Theme.onAccent : Theme.inkDim)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: Theme.crSmall).fill(on ? Theme.accent : Color.clear))
        }.buttonStyle(.plain)
    }
}

/// The main action: an orange soft key.
struct EosKeyPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: Theme.fBody, weight: .semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .foregroundStyle(enabled ? Theme.onAccent : Theme.inkFaint)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(enabled ? Theme.accent.opacity(configuration.isPressed ? 0.7 : 1) : Theme.raised))
    }
}

/// The main call to action: larger than the standard key.
struct EosKeyGrand: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: Theme.fTitle, weight: .bold))
            .padding(.horizontal, 30).frame(height: 42)
            .foregroundStyle(enabled ? Theme.onAccent : Theme.inkFaint)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(enabled ? Theme.accent.opacity(configuration.isPressed ? 0.7 : 1) : Theme.raised))
    }
}

/// A card whose body folds away, remembered between launches.
struct Fold<Content: View>: View {
    let title: String
    var badge: String? = nil
    @AppStorage private var open: Bool
    let content: Content

    init(_ title: String, id: String, open: Bool = false, badge: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.badge = badge
        _open = AppStorage(wrappedValue: open, "fold." + id)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: Theme.fBody, weight: .semibold)).foregroundStyle(Theme.inkDim)
                    if let badge { Text(badge).font(.system(size: Theme.fCaption, weight: .bold)).padding(.horizontal, 5).background(Capsule().fill(Color.orange)).foregroundStyle(.black) }
                    Spacer()
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: Theme.fMicro, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open { content.padding(.horizontal, 12).padding(.bottom, 12) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.crCard).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Theme.crCard).stroke(Theme.hairline))
    }
}

/// A console-style segment key for filters.
struct FilterKey: View {
    let title: String; let on: Bool; var double: (() -> Void)? = nil; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: Theme.fSmall, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Theme.accent : Theme.inkDim)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(on ? Theme.accent.opacity(0.16) : Theme.well))
                .overlay(Capsule().stroke(on ? Theme.accent.opacity(0.4) : Color.clear))
        }.buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { double?() })
    }
}

/// An Eos style parameter key: a fixed-size button with the name and, under it, how many are in use.
struct ParamKey: View {
    let title: String; var sub: String? = nil; let on: Bool; var small = false; var dim = false
    var double: (() -> Void)? = nil; let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title).font(.system(size: small ? 12 : 12, weight: on ? .semibold : .regular)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center)
                if let sub { Text(sub).font(.system(size: Theme.fCaption).monospacedDigit()).opacity(0.7) }
            }
            .foregroundStyle(on ? Theme.accent : (dim ? Theme.inkFaint : Theme.ink))
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: small ? 28 : 52)
            .background(RoundedRectangle(cornerRadius: Theme.cr).fill(on ? Theme.accent.opacity(0.16) : Theme.well))
            .overlay(RoundedRectangle(cornerRadius: Theme.cr).stroke(on ? Theme.accent.opacity(0.6) : Color.clear))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { double?() })
    }
}

extension View {
    /// macOS 26 fades the top of a scroll view under the bar above it; the panels here start straight below a divider, so the fade only clips their first line.
    @ViewBuilder func noTopFade() -> some View {
        #if canImport(AppKit)
        if #available(macOS 26.0, *) { self.scrollEdgeEffectHidden(true, for: .top) } else { self }
        #else
        self
        #endif
    }
}
