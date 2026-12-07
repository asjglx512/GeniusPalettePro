import Foundation

struct Slot { var index: Int; var name: String; var media: String? = nil; var x: Double? = nil; var y: Double? = nil; var rgb: [Double]? = nil }
struct SlotSet { var name: String; var slotIndex: Int?; var dmxFrom: Int; var dmxTo: Int }
struct WheelFunction { var attribute: String; var wheel: String; var dmxMax: Int; var sets: [SlotSet]; var offset = 0 }
struct RangeFunction {
    var attribute: String; var name: String; var dmxMax: Int; var physFrom: Double; var physTo: Double; var filter: String? = nil
    var offset = 0                 // first DMX channel (1-based within the mode) this function lives on
    var dmxFrom = 0, dmxTo = 0     // DMX span of this function within the channel (0...dmxMax)
}
/// One DMX channel of a GDTF mode, used to line the profile up against an Eos personality.
struct GChannel { var offset: Int; var bytes: Int; var attribute: String }
struct EmitterFunction { var attribute: String; var emitter: String?; var name: String? = nil }
struct XYY: Equatable { var x: Double; var y: Double; var Y: Double }   // Y in percent (0-100)

/// A range from the Eos library that has no palette of its own elsewhere: spins, random speeds, effect macros, extra wheel bands.
struct ExtraRange {
    var param: Int
    var offset: Int, bytes: Int
    var band: String?                // the mode this range belongs to, named by the library
    var label: String
    var from: Int, to: Int
    var lo: Double, hi: Double
    var firstState: Bool             // true when it is in the state the app already reads for this channel
    var onlyRange: Bool              // that state has just this one range
    var slotName: String? = nil      // real name for a wheel slot
    var rgb: [Double]? = nil
    var media: String? = nil
}

struct Mode {
    var name: String
    var extras: [ExtraRange] = []
    var wheelFunctions: [WheelFunction] = []
    var rangeFunctions: [RangeFunction] = []
    var emitterFunctions: [EmitterFunction] = []   // ColorAdd_R / _G / _B / _W ... (additive colour mixing)
    var channels: [GChannel] = []
}

struct Fixture {
    var name: String
    var manufacturer: String
    var wheels: [String: [Slot]]
    var modes: [Mode]
    var emitters: [String: XYY] = [:]     // measured colour of each emitter at 100% (GDTF <Emitter>)
    var filters: [String: XYY] = [:]      // measured colour of each filter at 100% (GDTF <Filter>)
    var displayName: String { [manufacturer, name].filter { !$0.isEmpty }.joined(separator: " ") }
}

enum PaletteType: String { case color = "Color_Palette", beam = "Beam_Palette" }

/// `value` is what the app shows (percent, or the GDTF's own units). Range parameters (zoom, iris, ...) also carry `dmx`,
/// the position as a fraction (0...1) of the channel's DMX travel, plus `offset` (the DMX channel) so the export can convert
/// it into whatever the console's own personality calls that position.
struct ParamValue {
    var param: String; var value: Double; var unit: String; var fixture = 0
    var dmx: Double? = nil
    var offset: Int? = nil
    var attribute: String? = nil
    /// Fallback console value when no Eos personality is known: GDTF degrees for zoom, else percent of travel.
    var fallback: Double? = nil
}

enum Thumb { case gobo(String), rgb(Double, Double, Double) }

struct Palette: Identifiable {
    let id = UUID()
    var type: PaletteType
    var label: String
    var values: [ParamValue]
    var group: String
    var thumb: Thumb? = nil
    var note: String? = nil       // extra tooltip text (e.g. gel match quality)
    var approx = false            // true when the colour can't be matched closely
    var gelID: String? = nil      // set for gel palettes, used for gel-number numbering
    var number = ""             // text so decimals like "201.1" work
    var sweepKey: String? = nil   // the Palette Steps row that sets this sweep's step
    var native = false            // a single native emitter at full (marked with a star)
    var optional = false          // offered but not ticked until the user asks for it
    /// Stable across regeneration so ticks survive a mode/step change.
    var baseKey: String? = nil     // original identity when the user has renamed the palette
    var key: String { baseKey ?? (group + "|" + label) }
    /// Stable identity including the palette type, used for manual number overrides and grid selection.
    var slot: String { type.rawValue + "|" + key }
}

/// Mimics C's `%g`, which keeps labels like "Zoom 5.7°" and "CTO 10%" tidy.
func g(_ v: Double) -> String { String(format: "%g", v) }
