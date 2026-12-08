import SwiftUI

/// Shown after fixtures are added from the Eos library or a GDTF: the By Type channel and unit channels for each new fixture type.
struct FixtureChannelSetup: View {
    @EnvironmentObject var m: AppModel
    @EnvironmentObject var rig: RigCheckModel
    @Environment(\.dismiss) private var dismiss

    private var rows: [(id: String, index: Int)] {
        m.channelSetup.compactMap { id in m.loaded.firstIndex(where: { $0.id == id }).map { (id, $0) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Channels").font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            Divider().overlay(Theme.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(rows, id: \.id) { r in row(r.id, r.index) }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(Theme.hairline)
            HStack {
                Spacer()
                Button { dismiss() } label: { Text("Skip").frame(width: 90) }.buttonStyle(EosKey())
                Button { dismiss() } label: { Text("Done").frame(width: 120) }.buttonStyle(EosKeyPrimary()).keyboardShortcut(.defaultAction)
            }.padding(16)
        }
        .frame(width: 600, height: min(640, 200 + CGFloat(max(rows.count, 1)) * 250)).background(Theme.bg).appearance()
        .onAppear { for r in rows { rig.ensure(r.id, index: r.index, in: m) } }
    }

    private func row(_ id: String, _ i: Int) -> some View {
        let leader = m.loaded[i].leader
        let units = rig.types[id]?.channelList ?? []
        let clashes = m.channelClashes(i, rig: rig)
        return VStack(alignment: .leading, spacing: 10) {
            Text(m.names[i]).font(.system(size: Theme.fTitle, weight: .semibold))
            ForEach(clashes, id: \.self) { c in Label(c, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.red).font(.system(size: Theme.fBody)) }
            HStack(spacing: 12) {
                Text("Mode").frame(width: 130, alignment: .leading)
                Picker("", selection: Binding(get: { m.loaded[i].modeName }, set: { m.loaded[i].modeName = $0 })) {
                    ForEach(m.loaded[i].fixture.modes.map(\.name), id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 260, alignment: .leading)
            }
            HStack(spacing: 12) {
                Text("By Type Channel").frame(width: 130, alignment: .leading)
                TextField("", value: Binding(get: { m.loaded[i].leader }, set: { m.loaded[i].leader = $0 }), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).frame(width: 120)
            }
            HStack(spacing: 12) {
                Text("Channels").frame(width: 130, alignment: .leading)
                TextField("1-50, 61", text: Binding(get: { rig.types[id]?.channels ?? "" }, set: { rig.types[id]?.channels = $0 }))
                    .textFieldStyle(.roundedBorder).frame(width: 260)
                if !units.isEmpty { Text("\(units.count) Units").font(.system(size: Theme.fBody)).foregroundStyle(Theme.inkDim) }
            }
            HStack(spacing: 12) {
                Text("Color Data").frame(width: 130, alignment: .leading)
                Picker("", selection: Binding<String?>(get: { m.loaded[i].calChoice }, set: { m.loaded[i].calChoice = $0 })) {
                    Text("Automatic").tag(String?.none)
                    Text("GDTF Data Only").tag(String?.some("gdtf"))
                    ForEach(m.calCandidates(for: i)) { r in Text(r.name).tag(String?.some(r.id)) }
                }.labelsHidden().frame(width: 260, alignment: .leading)
            }
            HStack(spacing: 12) {
                Text("Color Match").frame(width: 130, alignment: .leading)
                let can = m.canMatchSpectrally(i)
                Picker("", selection: Binding<String>(get: { can ? (m.loaded[i].matchMode ?? "brightest") : "brightest" },
                                                      set: { m.loaded[i].matchMode = $0 == "brightest" ? nil : $0 })) {
                    ForEach(ColourMatch.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }.labelsHidden().frame(width: 260, alignment: .leading).disabled(!can)
            }
        }
    }

    private func warn(_ t: LocalizedStringKey) -> some View { Label(t, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.orange).font(.system(size: Theme.fBody)) }
    private func ok(_ t: LocalizedStringKey) -> some View { Label(t, systemImage: "checkmark.circle.fill").foregroundStyle(Color.green).font(.system(size: Theme.fBody)) }
}

extension AppModel {
    /// Every channel number a fixture type shares with another, by name, for the wizard and Properties to flag.
    func channelClashes(_ i: Int, rig: RigCheckModel) -> [String] {
        guard loaded.indices.contains(i) else { return [] }
        let L = loaded[i].leader
        let U = Set(rig.types[loaded[i].id]?.channelList ?? [])
        func list(_ s: Set<Int>) -> String {
            let a = s.sorted(); let shown = a.prefix(6).map(String.init).joined(separator: ", ")
            return a.count > 6 ? shown + " and \(a.count - 6) More" : shown
        }
        var out: [String] = []
        if U.contains(L) { out.append("By Type Channel \(L) Is Also One of the Channels") }
        for j in loaded.indices where j != i {
            let name = names[j], Lj = loaded[j].leader
            let Uj = Set(rig.types[loaded[j].id]?.channelList ?? [])
            if Lj == L { out.append("By Type Channel \(L) Is Also Used by \(name)") }
            else if Uj.contains(L) { out.append("By Type Channel \(L) Is a Channel of \(name)") }
            if U.contains(Lj) && Lj != L { out.append("\(name) Uses \(Lj) as Its By Type Channel") }
            let shared = U.intersection(Uj)
            if !shared.isEmpty { out.append("Channels \(list(shared)) Are Also Used by \(name)") }
        }
        return out
    }
}
