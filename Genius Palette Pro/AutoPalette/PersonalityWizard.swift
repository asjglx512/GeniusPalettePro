import SwiftUI

/// Edit (or build) the personality used for a fixture in the new-show export: which Eos parameter sits on which DMX channel,
/// its home value, and the slots. Starts from the library or GDTF personality and keeps the edit with the show.
struct PersonalityWizard: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    let index: Int
    @State private var draft: LibPersonality
    @State private var name: String

    init(index: Int, start: LibPersonality) {
        self.index = index
        _draft = State(initialValue: start)
        _name = State(initialValue: start.entry.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Personality Wizard").font(.title3.bold())
                    Text(m.names[index]).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("Footprint \(draft.footprint)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(16)
            HStack {
                Text("Name")
                TextField("Personality Name", text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                Spacer()
            }.padding(.horizontal, 16).padding(.bottom, 8)
            Divider()
            List {
                ForEach($draft.channels) { $c in ChannelRow(chan: $c, remove: { draft.channels.removeAll { $0.id == c.id } }) }
                Button { addChannel() } label: { Label("Add Channel", systemImage: "plus") }.buttonStyle(.borderless)
            }
            Divider()
            HStack {
                Button("Reset to Library / GDTF") { m.loaded[index].custom = nil; dismiss() }
                    .help("Revert")
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use This Personality") { save() }.keyboardShortcut(.defaultAction).buttonStyle(EosKeyPrimary())
            }.padding(16)
        }
        .frame(minWidth: 760, minHeight: 560)
    }

    private func addChannel() {
        let next = (draft.channels.flatMap(\.offsets).max() ?? 0) + 1
        draft.channels.append(.init(param: 1, offsets: [next], home: 0, slots: []))
    }

    private func save() {
        var p = draft
        p.channels.sort { ($0.offsets.first ?? 0) < ($1.offsets.first ?? 0) }
        let clean = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        p.entry.name = clean.isEmpty ? p.entry.name : clean
        p.entry.model = p.entry.name
        p.entry.mode = ""
        p.entry.id = PersonalityBuilder.dcid("custom|" + p.entry.name + "|" + p.channels.map { "\($0.param):\($0.offsets):\($0.home):\($0.slots.count)" }.joined(separator: ","))
        p.entry.pos = -2
        m.loaded[index].custom = p
        m.regenerateGels()
        dismiss()
    }
}

private struct ChannelRow: View {
    @Binding var chan: LibPersonality.Chan
    var remove: () -> Void
    @State private var open = false

    private var offsetText: Binding<String> {
        Binding(get: { chan.offsets.map(String.init).joined(separator: ",") },
                set: { chan.offsets = $0.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.filter { $0 > 0 }.prefix(2).map { $0 }
                       if chan.offsets.isEmpty { chan.offsets = [1] } })
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            ForEach($chan.slots.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    num("from", Binding(get: { chan.slots[i].from }, set: { chan.slots[i].from = $0 }))
                    num("to", Binding(get: { chan.slots[i].to }, set: { chan.slots[i].to = $0 }))
                    num("home", Binding(get: { chan.slots[i].home }, set: { chan.slots[i].home = $0 }))
                    dbl("min", Binding(get: { chan.slots[i].lo }, set: { chan.slots[i].lo = $0 }))
                    dbl("max", Binding(get: { chan.slots[i].hi }, set: { chan.slots[i].hi = $0 }))
                    TextField("label", text: Binding(get: { chan.slots[i].label }, set: { chan.slots[i].label = $0 })).textFieldStyle(.roundedBorder)
                    Button { chan.slots.remove(at: i) } label: { Image(systemName: "minus.circle").accessibilityLabel("Remove Slot") }.buttonStyle(.borderless)
                }
            }
            Button { chan.slots.append(.init(from: 0, to: chan.offsets.count > 1 ? 65535 : 255, home: 0, lo: 0, hi: 100, label: "%")) } label: {
                Label("Add Slot", systemImage: "plus")
            }.buttonStyle(.borderless)
        } label: {
            HStack(spacing: 10) {
                TextField("DMX", text: offsetText).textFieldStyle(.roundedBorder).frame(width: 70).help("DMX channel (two numbers for 16-bit, e.g. 2,3)")
                Picker("", selection: $chan.param) {
                    ForEach(PersonalityBuilder.catalogue, id: \.id) { Text("\($0.name)  (\($0.id))").tag($0.id) }
                    if !PersonalityBuilder.catalogue.contains(where: { $0.id == chan.param }) { Text("Parameter \(chan.param)").tag(chan.param) }
                }.labelsHidden().frame(width: 230)
                num("home", $chan.home).frame(width: 90)
                Text("\(chan.slots.count) slots").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) { remove() } label: { Image(systemName: "trash").accessibilityLabel("Remove Channel") }.buttonStyle(.borderless)
            }
        }
    }

    private func num(_ title: LocalizedStringKey, _ b: Binding<Int>) -> some View {
        TextField(title, value: b, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 64).help(title)
    }
    private func dbl(_ title: LocalizedStringKey, _ b: Binding<Double>) -> some View {
        TextField(title, value: b, format: .number).textFieldStyle(.roundedBorder).frame(width: 70).help(title)
    }
}
