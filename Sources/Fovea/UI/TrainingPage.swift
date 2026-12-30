import SwiftUI
import AppKit

enum TrainingTab: String, CaseIterable { case daily = "Daily", focus = "Benchmark focus", games = "Games", skills = "Weak spots", mine = "My playlists" }

extension AppModel {
    /// The level in use: chosen by hand, or the one that fits the player's scores.
    func level(_ key: String, _ types: [AimType]) -> Int { log.levels[key] ?? standing.level(for: types) }
}

struct TrainingPage: View {
    @EnvironmentObject var m: AppModel
    @Local private var paste = false
    @Local private var code = ""
    @Local private var problem = ""
    private var pick: String { m.trainingPick[m.training] ?? first }
    private var first: String {
        switch m.training {
        case .daily: return Program.days[min(TrainingLog.weekday(), 5)].id
        case .focus: return (AimType.skills.filter { m.standing.skill($0) > 0 }.min { m.standing.skill($0) < m.standing.skill($1) } ?? .dynamic).rawValue
        case .games: return Program.games[0].lists[0].id
        case .skills: return Program.weaknesses[0].id
        case .mine: return m.log.mine.first?.id ?? ""
        }
    }
    private func choose(_ s: String) { m.trainingPick[m.training] = s }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: S(2)) {
                ForEach(TrainingTab.allCases, id: \.self) { t in SideRow(on: m.training == t) { m.training = t } label: { Text(t.rawValue).font(.ui(14, m.training == t ? .semibold : .regular)).foregroundStyle(m.training == t ? Color.text : .dim) } }
                Rectangle().fill(Color.line).frame(height: 1).padding(.vertical, S(12))
                side
            }.padding(S(16)) }.frame(width: S(272))
            Rectangle().fill(Color.line).frame(width: 1)
            main.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var side: some View {
        switch m.training {
        case .daily:
            let week = m.log.week(), today = TrainingLog.weekday()
            ForEach(Array(Program.days.enumerated()), id: \.offset) { i, d in
                item(d.id) { HStack { VStack(alignment: .leading, spacing: S(2)) { Text(d.name).font(.ui(14, .semibold)); Text(Program.weekdays[i] + (i == today ? ", today" : "")).font(.ui(12)).foregroundStyle(i == today ? Color.accent : .faint) }; Spacer(); if week.contains(i) { Image(systemName: "checkmark").font(.ui(12, .bold)).foregroundStyle(Color.good) } } }
            }
            Text("Sunday is open: push for a rank-up in Benchmark focus, repeat a day, or rest.").font(.ui(12)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true).padding(S(12))
        case .focus:
            ForEach(AimGroup.allCases) { g in
                Text(g.label).font(.ui(12.5, .semibold)).foregroundStyle(g.color).padding(.horizontal, S(12)).padding(.top, S(10)).padding(.bottom, S(3))
                ForEach(g.types) { t in item(t.rawValue) { HStack { Text(t.short).font(.ui(14)); Spacer(); let e = m.standing.skill(t); Text(e > 0 ? "\(e)" : "–").font(.num(12.5, .regular)).foregroundStyle(e > 0 ? Color.rank(Rank.at(e)) : .faint) } } }
            }
        case .games:
            ForEach(Program.games) { g in SideRow(on: g.lists.contains { $0.id == pick }) { choose(g.lists[0].id) } label: { Text(g.name).font(.ui(14)) } }
        case .skills:
            ForEach(Program.weaknesses, id: \.id) { t in item(t.id) { Text(t.name).font(.ui(14)) } }
        case .mine:
            ForEach(m.log.mine) { p in item(p.id) { HStack { Text(p.name).font(.ui(14)).lineLimit(1); Spacer(); Text("\(p.minutes) min").font(.num(12, .regular)).foregroundStyle(Color.faint) } } }
            VStack(alignment: .leading, spacing: S(8)) {
                Button { let p = Playlist(id: "my.\(UUID().uuidString.prefix(8))", name: "New playlist", blurb: "", sections: []); m.log.mine.append(p); choose(p.id) } label: { Label("New playlist", systemImage: "plus") }.buttonStyle(Press())
                Button { paste.toggle(); problem = "" } label: { Label("Add from a code", systemImage: "square.and.arrow.down") }.buttonStyle(Press())
                if paste {
                    TextField("FOVEA1-...", text: $code).textFieldStyle(.plain).font(.ui(13)).padding(.horizontal, S(10)).frame(height: S(34)).background(RoundedRectangle(cornerRadius: S(7)).fill(Color.raised))
                    Button("Add playlist") {
                        guard let (p, c) = ShareCode.read(code) else { problem = "That code could not be read. Copy the whole code, starting with FOVEA1-."; return }
                        m.settings.custom += c.filter { n in !m.settings.custom.contains { $0.id == n.id } }; m.log.mine.append(p); choose(p.id); code = ""; paste = false
                    }.buttonStyle(Press(kind: .primary))
                    if !problem.isEmpty { Text(problem).font(.ui(12)).foregroundStyle(Color.accent).fixedSize(horizontal: false, vertical: true) }
                }
            }.padding(.top, S(10)).padding(.horizontal, S(4))
        }
    }
    private func item<L: View>(_ id: String, @ViewBuilder _ l: () -> L) -> some View { SideRow(on: pick == id) { choose(id) } label: { l() } }

    @ViewBuilder private var main: some View {
        switch m.training {
        case .daily:
            let i = Program.days.firstIndex { $0.id == pick } ?? 0, d = Program.days[i], k = "daily.\(d.id)"
            PlaylistView(list: Program.daily(i, m.level(k, d.types), m.log.length), key: k, types: d.types, over: "\(Program.weekdays[i])", lengths: true).id(d.id)
        case .focus:
            let t = AimType(rawValue: pick) ?? .dynamic
            PlaylistView(list: Program.focus(t, m.level("focus.\(t.rawValue)", [t])), key: "focus.\(t.rawValue)", types: [t], over: "Benchmark focus").id(t)
        case .games:
            let g = Program.games.first { $0.lists.contains { $0.id == pick } } ?? Program.games[0], l = g.lists.first { $0.id == pick } ?? g.lists[0]
            PlaylistView(list: l.build(m.level("games", AimType.skills)), key: "games", types: AimType.skills, over: g.name, game: g).id(l.id)
        case .skills:
            let t = Program.weaknesses.first { $0.id == pick } ?? Program.weaknesses[0]
            PlaylistView(list: t.build(m.level("skills", AimType.skills)), key: "skills", types: AimType.skills, over: "Weak spots").id(t.id)
        case .mine:
            if let i = m.log.mine.firstIndex(where: { $0.id == pick }) { PlaylistView(list: m.log.mine[i], key: nil, types: [], over: "My playlists").id(pick) }
            else { VStack(spacing: S(10)) { Text("Build your own playlist").font(.title(22)); Text("Start from nothing, or open any other playlist and choose Make a copy.").font(.ui(14)).foregroundStyle(Color.dim) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}

struct PlaylistView: View {
    @EnvironmentObject var m: AppModel
    let list: Playlist, key: String?, types: [AimType], over: String
    var lengths = false, game: Program.Game? = nil
    @Local private var edit = false
    @Local private var copied = false
    @Local private var sure = false

    private var mix: [(AimGroup, Double)] {
        let n = Dictionary(grouping: list.items) { m.spec($0.id, $0.tier)?.type.group ?? .clicking }.mapValues { $0.reduce(0) { $0 + $1.runs } }, t = Double(max(list.runs, 1))
        return AimGroup.allCases.compactMap { g in n[g].map { (g, Double($0) / t) } }
    }
    var body: some View {
        let left = m.log.left(list), started = left < list.runs
        ScrollView { VStack(alignment: .leading, spacing: S(22)) {
            VStack(alignment: .leading, spacing: S(6)) {
                Text(over).font(.ui(13.5)).foregroundStyle(Color.dim)
                if edit { TextField("Name", text: Binding(get: { list.name }, set: { v in change { $0.name = String(v.prefix(60)) } })).textFieldStyle(.plain).font(.title(28)) } else { Text(list.name).font(.title(28)) }
                if edit { TextField("Describe it", text: Binding(get: { list.blurb }, set: { v in change { $0.blurb = String(v.prefix(200)) } })).textFieldStyle(.plain).font(.ui(14)).foregroundStyle(Color.dim) } else if !list.blurb.isEmpty { Text(list.blurb).font(.ui(14)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }
            }
            if let g = game {
                VStack(alignment: .leading, spacing: S(12)) {
                    Text("What \(g.name) asks for: \(g.needs.prefix(1).lowercased() + g.needs.dropFirst())").font(.ui(13.5)).foregroundStyle(Color.text.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                    if g.lists.count > 1 { Seg(items: g.lists.map { ($0.id, $0.name) }, sel: Binding(get: { m.trainingPick[.games] ?? g.lists[0].id }, set: { m.trainingPick[.games] = $0 }), fill: false).fixedSize() }
                    if let f = g.fov, abs(m.settings.aim.fov - f) > 0.5 { HStack(spacing: S(12)) { Text("\(g.name) has a \(Int(f))° field of view. Yours is \(Int(m.settings.aim.fov))°.").font(.ui(13)).foregroundStyle(Color.dim); Button("Use \(Int(f))°") { m.settings.aim.fov = f }.buttonStyle(Press()) } }
                }
            }
            if let k = key { levels(k) }
            HStack(alignment: .center, spacing: S(28)) {
                fact("\(Playlist.minutes(left)) min", started ? "Left of \(list.minutes)" : "Length"); fact("\(list.items.count)", "Scenarios"); fact("\(list.runs - left) of \(list.runs)", "Runs done")
                VStack(alignment: .leading, spacing: S(6)) {
                    GeometryReader { g in HStack(spacing: S(2)) { ForEach(mix, id: \.0) { x in Capsule().fill(x.0.color).frame(width: max(0, (g.size.width - S(4)) * x.1)) } } }.frame(height: S(7))
                    HStack(spacing: S(12)) { ForEach(mix, id: \.0) { x in Text("\(x.0.label) \(Int((x.1 * 100).rounded()))%").font(.ui(12)).foregroundStyle(Color.dim).lineLimit(1).fixedSize() } }
                }.frame(width: S(310))
                Spacer()
                if lengths { Seg(items: Program.Length.allCases.map { ($0, $0.label) }, sel: $m.log.length).frame(width: S(210)) }
            }
            HStack(spacing: S(12)) {
                if !list.items.isEmpty { Button(left == 0 ? "Play again" : (started ? "Continue" : "Start")) { m.start(list) }.buttonStyle(Press(kind: .primary, big: true)) }
                if started { Button("Start over") { m.log.reset(list) }.buttonStyle(Press(big: true)) }
                Spacer()
                if list.isMine {
                    Button(edit ? "Done" : "Edit") { edit.toggle() }.buttonStyle(Press(kind: edit ? .primary : .normal))
                    Button(copied ? "Copied" : "Copy code") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ShareCode.make(list, custom: m.settings.custom), forType: .string); copied = true }.buttonStyle(Press()).help("Send this code to a friend. They add it under My playlists.")
                    Button(sure ? "Delete for good" : "Delete") { if sure { m.log.mine.removeAll { $0.id == list.id }; m.trainingPick[.mine] = nil } else { sure = true } }.buttonStyle(Press())
                } else { Button("Make a copy") { var p = list; p.id = "my.\(UUID().uuidString.prefix(8))"; m.log.mine.append(p); m.training = .mine; m.trainingPick[.mine] = p.id }.buttonStyle(Press()).help("Copies this to My playlists, where you can change it") }
            }
            if !list.notes.isEmpty && !edit { VStack(alignment: .leading, spacing: S(12)) { Text("How to approach it").font(.ui(15, .semibold)); Bullets(v: list.notes) }.frame(maxWidth: .infinity, alignment: .leading).panel() }
            sections
            if edit { Picker(add: { id, t in change { p in if p.sections.isEmpty { p.sections.append(PlaySection(title: "Scenarios", items: [])) }; p.sections[p.sections.count - 1].items.append(PlayItem(id: id, tier: t, runs: 1)) } }).panel() }
        }.padding(S(32)).frame(maxWidth: S(1120), alignment: .leading).frame(maxWidth: .infinity) }
            .onAppear { if list.isMine && list.items.isEmpty { edit = true } }
    }
    private func fact(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: S(2)) { Text(a).font(.num(20)); Text(b).font(.ui(12)).foregroundStyle(Color.faint) }.fixedSize() }
    private func change(_ f: (inout Playlist) -> Void) { if let i = m.log.mine.firstIndex(where: { $0.id == list.id }) { f(&m.log.mine[i]) } }

    private func levels(_ k: String) -> some View {
        let l = m.level(k, types), fit = m.standing.level(for: types), known = types.contains { m.standing.skill($0) > 0 }
        return VStack(alignment: .leading, spacing: S(8)) {
            Seg(items: Level.names.enumerated().map { ($0.offset, $0.element) }, sel: Binding(get: { l }, set: { m.log.levels[k] = $0 == fit ? nil : $0 })).frame(maxWidth: S(640))
            HStack(spacing: S(10)) {
                Text(Level.who[l]).font(.ui(13)).foregroundStyle(Color.dim)
                if l != fit { Button("Your scores suggest \(Level.names[fit])") { m.log.levels[k] = nil }.buttonStyle(.plain).font(.ui(13, .medium)).foregroundStyle(Color.accent) }
                else { Text(known ? "Chosen from your scores." : "Play the benchmark and this follows your rank.").font(.ui(13)).foregroundStyle(Color.faint) }
            }
        }
    }

    @ViewBuilder private var sections: some View {
        let done = m.log.done(list), skip = m.log.skipped(list), up = m.log.next(list)
        let starts = list.sections.reduce(into: [0]) { $0.append($0.last! + $1.items.count) }
        ForEach(Array(list.sections.enumerated()), id: \.offset) { si, sec in
            let base = starts[si], runs = sec.items.reduce(0) { $0 + $1.runs }
            VStack(alignment: .leading, spacing: S(4)) {
                HStack(alignment: .firstTextBaseline, spacing: S(10)) { Text(sec.title).font(.ui(16, .semibold)); if !sec.note.isEmpty { Text(sec.note).font(.ui(12.5)).foregroundStyle(Color.faint).lineLimit(1) }; Spacer(); Text("\(Playlist.minutes(runs)) min").font(.num(12.5, .regular)).foregroundStyle(Color.faint) }.padding(.bottom, S(6))
                ForEach(Array(sec.items.enumerated()), id: \.offset) { j, it in row(it, base + j, si, j, done[base + j], skip.contains(base + j), up == base + j && !edit) }
            }.panel(18)
        }
    }
    private func row(_ it: PlayItem, _ i: Int, _ si: Int, _ j: Int, _ n: Int, _ skipped: Bool, _ next: Bool) -> some View {
        let sp = m.spec(it.id, it.tier), best = m.history.best(it.id, sp?.tier ?? it.tier), full = n >= it.runs
        return HStack(spacing: S(14)) {
            HStack(spacing: S(4)) { ForEach(0..<min(it.runs, 8), id: \.self) { r in Circle().fill(r < n ? Color.accent : Color.line).frame(width: S(7), height: S(7)) } }.frame(width: S(62), alignment: .leading).accessibilityLabel("\(n) of \(it.runs) runs done")
            VStack(alignment: .leading, spacing: S(1)) {
                Text(m.name(it.id)).strikethrough(skipped).font(.ui(14, Benchmark.isBenchmark(it.id) ? .semibold : .regular)).foregroundStyle(skipped || full ? Color.dim : .text)
                Text(Benchmark.isBenchmark(it.id) ? "Benchmark, \(Benchmark.difficulties[min(it.tier, 2)])" : tierName(it.id, it.tier)).font(.ui(11.5)).foregroundStyle(Benchmark.isBenchmark(it.id) ? Color.accent : .faint)
            }.frame(width: S(210), alignment: .leading)
            if let t = sp?.type { TypeTag(type: t).frame(width: S(100), alignment: .leading) }
            if edit {
                Spacer()
                let tiers = Catalog.byId[it.id]?.tiers ?? []
                if !tiers.isEmpty { Menu(tiers[min(it.tier, tiers.count - 1)]) { ForEach(tiers.indices, id: \.self) { t in Button(tiers[t]) { change { $0.sections[si].items[j].tier = t } } } }.menuStyle(.borderlessButton).font(.ui(13)).frame(width: S(110)) }
                HStack(spacing: S(8)) { mini("minus", "Fewer runs") { change { $0.sections[si].items[j].runs = max(1, it.runs - 1) } }; Text("\(it.runs)").font(.num(13.5)).frame(width: S(20)); mini("plus", "More runs") { change { $0.sections[si].items[j].runs = min(20, it.runs + 1) } } }
                mini("arrow.up", "Move up") { change { if j > 0 { $0.sections[si].items.swapAt(j, j - 1) } } }
                mini("arrow.down", "Move down") { change { if j + 1 < $0.sections[si].items.count { $0.sections[si].items.swapAt(j, j + 1) } } }
                mini("trash", "Remove") { change { $0.sections[si].items.remove(at: j); $0.sections.removeAll { $0.items.isEmpty } } }
            } else {
                Text(best.map { "Best \(fmt($0))" } ?? "Not played").font(.num(12.5, .regular)).foregroundStyle(Color.faint).frame(width: S(120), alignment: .leading)
                ScoreTag(id: it.id, tier: sp?.tier ?? it.tier, score: best)
                Spacer()
                if next { Text("Up next").font(.ui(12, .semibold)).foregroundStyle(Color.accent) }
                Button { m.start(list, at: i) } label: { Image(systemName: "play.fill").font(.ui(10.5)) }.buttonStyle(Press()).help("Play from here")
            }
        }.padding(.vertical, S(5)).padding(.horizontal, S(8)).background(RoundedRectangle(cornerRadius: S(7)).fill(next ? Color.raised.opacity(0.7) : .clear))
    }
    private func mini(_ s: String, _ h: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).font(.ui(11, .semibold)).frame(width: S(14), height: S(14)) }.buttonStyle(Press()).help(h) }

    /// Finds any scenario to add to a playlist.
    struct Picker: View {
        @EnvironmentObject var m: AppModel
        let add: (String, Int) -> Void
        @Local private var q = ""
        @Local private var type: AimType? = nil
        var body: some View {
            let all: [(String, String, AimType, [String])] = (Benchmark.all + Catalog.all + Benchmark.variations).map { ($0.id, $0.name, $0.type, $0.tiers) } + m.settings.custom.map { ($0.id, $0.name, $0.type, []) }
            let hits = all.filter { (type == nil || $0.2 == type) && (q.isEmpty || $0.1.localizedCaseInsensitiveContains(q) || $0.2.label.localizedCaseInsensitiveContains(q)) }
            VStack(alignment: .leading, spacing: S(12)) {
                Text("Add scenarios").font(.ui(16, .semibold)); SearchBox(text: $q, hint: "Search \(all.count) scenarios")
                Chips(items: [(AimType?.none, "All")] + AimType.allCases.map { (AimType?.some($0), $0.short) }, sel: $type, min: 78)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: S(230)), spacing: S(8))], spacing: S(8)) {
                    ForEach(hits.prefix(48), id: \.0) { h in
                        Button { add(h.0, h.3.isEmpty ? 0 : (h.3.count == 3 ? m.standing.difficulty : (h.3.count == 6 ? m.standing.level(for: [h.2]) : m.settings.tier))) } label: { HStack { VStack(alignment: .leading, spacing: S(3)) { Text(h.1).font(.ui(13.5, .medium)).foregroundStyle(Color.text).lineLimit(1); TypeTag(type: h.2, full: true) }; Spacer(); Image(systemName: "plus").font(.ui(12, .semibold)).foregroundStyle(Color.accent) }.padding(S(10)).background(RoundedRectangle(cornerRadius: S(8)).fill(Color.raised)).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }
                if hits.count > 48 { Text("\(hits.count - 48) more. Search or pick a type to narrow it down.").font(.ui(12)).foregroundStyle(Color.faint) }
                if hits.isEmpty { Text("Nothing matches.").font(.ui(13)).foregroundStyle(Color.faint) }
            }
        }
    }
}

// MARK: end of a playlist
struct CompleteView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let runs = m.sessionRuns, best = runs.filter(\.best), p = m.session?.list
        ScrollView { VStack(alignment: .leading, spacing: S(26)) {
            VStack(alignment: .leading, spacing: S(6)) { Text("Session complete").font(.ui(16)).foregroundStyle(Color.dim); Text(p?.name ?? "").font(.title(46)) }
            HStack(spacing: S(40)) {
                stat("\(runs.count)", runs.count == 1 ? "Run" : "Runs"); stat("\(Int(runs.reduce(0) { $0 + $1.run.duration } / 60)) min", "Played"); stat("\(Set(best.map { "\($0.run.scenario)#\($0.run.tier)" }).count)", "Personal bests"); stat("\(m.history.streak) \(m.history.streak == 1 ? "day" : "days")", "Streak")
            }
            if m.standing.energy > 0 || m.standing.measured > 0 {
                HStack(spacing: S(20)) { Badge(rank: m.standing.rank, size: 60); VStack(alignment: .leading, spacing: S(8)) { Text(m.standing.rank > 0 ? "\(Rank.names[m.standing.rank]), \(m.standing.energy) energy" : "\(m.standing.measured) of 9 skills measured").font(.ui(17, .semibold)); EnergyBar(energy: m.standing.energy) } }.panel(24)
            }
            if !best.isEmpty {
                VStack(alignment: .leading, spacing: S(10)) {
                    Text("Personal bests").font(.ui(16, .semibold))
                    let last = Dictionary(best.map { ("\($0.run.scenario)#\($0.run.tier)", $0.run) }) { _, b in b }.values.sorted { $0.date < $1.date }
                    ForEach(last.prefix(14)) { r in HStack { Text(r.name).font(.ui(14, .medium)).frame(width: S(220), alignment: .leading); Text(tierName(r.scenario, r.tier)).font(.ui(12.5)).foregroundStyle(Color.faint).frame(width: S(110), alignment: .leading); Text(fmt(r.score)).font(.num(14)).frame(width: S(80), alignment: .trailing); ScoreTag(id: r.scenario, tier: r.tier, score: r.score).padding(.leading, S(16)); Spacer() } }
                }.frame(maxWidth: .infinity, alignment: .leading).panel(24)
            }
            HStack(spacing: S(12)) { Button("Done") { m.toMenu() }.buttonStyle(Press(kind: .primary, big: true)); if let p { Button("Play it again") { m.log.reset(p); m.start(p) }.buttonStyle(Press(big: true)) } }
        }.padding(S(48)).frame(maxWidth: S(1100), alignment: .leading).frame(maxWidth: .infinity) }
    }
    private func stat(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: S(3)) { Text(a).font(.num(26)); Text(b).font(.ui(12.5)).foregroundStyle(Color.faint) } }
}
