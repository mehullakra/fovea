import SwiftUI

struct RootView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ZStack {
            switch m.stage {
            case .playing: Color.clear
            case .paused: PauseView()
            case .results: ResultsView().background(Color.ink)
            case .complete: CompleteView().background(Color.ink)
            case .menu:
                VStack(spacing: 0) {
                    TopBar()
                    switch m.page {
                    case .home: HomePage(); case .benchmark: BenchmarkPage(); case .training: TrainingPage(); case .scenarios: ScenariosPage(); case .lab: LabPage()
                    case .progress: ProgressPage(); case .look: LookPage(); case .settings: SettingsPage()
                    }
                }.background(m.page == .look ? Color.clear : Color.ink)
                if !m.settings.seenSetup { SetupView() }
            }
        }.id(m.uiScale).scrollIndicators(.never).foregroundStyle(Color.text).tint(.accent).ignoresSafeArea()
    }
}

struct TopBar: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: S(28)) {
            HStack(spacing: S(10)) { Mark().frame(width: S(24), height: S(24)); Text("Fovea").font(.title(17)) }
            HStack(spacing: S(4)) {
                ForEach(Page.allCases, id: \.self) { p in
                    Button { m.page = p } label: {
                        Text(p.rawValue).font(.ui(14, m.page == p ? .semibold : .regular)).foregroundStyle(m.page == p ? Color.text : Color.dim)
                            .padding(.horizontal, S(12)).padding(.vertical, S(8)).background(RoundedRectangle(cornerRadius: S(7)).fill(m.page == p ? Color.raised : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Spacer()
            if m.standing.rank > 0 { Button { m.page = .home } label: { HStack(spacing: S(7)) { Badge(rank: m.standing.rank, size: 18); Text("\(m.standing.energy)").font(.num(12.5, .medium)).foregroundStyle(Color.rank(m.standing.rank)) } }.buttonStyle(.plain).help("\(Rank.names[m.standing.rank]), \(m.standing.energy) energy") }
            Text(String(format: "%.1f cm/360°", m.settings.aim.cm360) + "   FOV \(Int(m.settings.aim.fov))   " + m.screenName).font(.num(12, .regular)).foregroundStyle(Color.faint)
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power").font(.ui(13)).foregroundStyle(Color.faint) }.buttonStyle(.plain).help("Quit Fovea")
        }
        .padding(.horizontal, S(28)).padding(.leading, m.isFull ? 0 : S(56)).frame(height: S(60)).background(Color.ink)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1) }
    }
}

struct SetupView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ZStack {
            Color.black.opacity(0.7)
            VStack(alignment: .leading, spacing: S(22)) {
                Text("Match your sensitivity").font(.title(24))
                Text("Pick the game you play and enter the same numbers. Fovea turns the view exactly as far as that game does.").font(.ui(14)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                SensitivityControls()
                HStack { Text("You can change this in Settings.").font(.ui(12.5)).foregroundStyle(Color.faint); Spacer(); Button("Start training") { m.settings.seenSetup = true }.buttonStyle(Press(kind: .primary, big: true)) }
            }.frame(width: S(560)).panel(32)
        }
    }
}

struct SensitivityControls: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: S(16)) {
            Chips(items: GameSens.allCases.map { ($0, $0.label) }, sel: Binding(get: { m.settings.aim.game }, set: { m.settings.aim.convert(to: $0) }), min: 108)
            HStack(alignment: .bottom, spacing: S(16)) {
                Field(label: m.settings.aim.game == .cm360 ? "cm per full turn" : "\(m.settings.aim.game.label) sensitivity", v: $m.settings.aim.value, digits: m.settings.aim.game == .cm360 ? 2 : 4)
                Field(label: "Mouse DPI", v: $m.settings.aim.dpi, digits: 0)
                VStack(alignment: .leading, spacing: S(6)) { Text("Full turn").font(.ui(12.5)).foregroundStyle(Color.dim); Text(String(format: "%.1f cm  /  %.1f in", m.settings.aim.cm360, m.settings.aim.cm360 / 2.54)).font(.num(15)).frame(height: S(34)) }
            }
            Text("Changing DPI keeps your in-game number and changes the turn distance, just as it would in the game.").font(.ui(12)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
        }
    }
}
struct Field: View {
    let label: String
    @Binding var v: Double
    var digits = 2
    @Local private var t = ""
    @Local private var before = 0.0        // value to return to if the text is left empty or invalid
    @Local private var typed = -1.0        // last value set from this field, to tell typing from outside changes
    @FocusState private var f: Bool
    private var shown: String { digits == 0 ? String(Int(v.rounded())) : String(format: "%.\(digits)f", v).replacingOccurrences(of: #"(\.\d*?)0+$"#, with: "$1", options: .regularExpression).replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression) }
    /// Saves on every keystroke. Waiting for Return or a lost focus drops the number when a button closes the page.
    private func edited() {
        guard f, t != shown else { return }
        let n = Double(t.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 && $0 < 100000 ? $0 : nil } ?? before
        typed = n; if n != v { v = n }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: S(6)) {
            Text(label).font(.ui(12.5)).foregroundStyle(Color.dim)
            TextField("", text: $t).textFieldStyle(.plain).font(.num(15)).padding(.horizontal, S(10)).frame(height: S(34)).background(RoundedRectangle(cornerRadius: S(7)).fill(Color.raised)).overlay(RoundedRectangle(cornerRadius: S(7)).stroke(f ? Color.accent : Color.line))
                .focused($f).onSubmit { t = shown }.onAppear { t = shown; before = v }
                .onChange(of: t) { _, _ in edited() }
                .onChange(of: f) { _, on in typed = -1; before = v; if !on { t = shown } }
                .onChange(of: v) { _, n in if n != typed { typed = -1; before = n; t = shown } }
        }.frame(maxWidth: .infinity)
    }
}

// MARK: scenarios
struct ScenariosPage: View {
    @EnvironmentObject var m: AppModel
    enum Filter: Hashable { case all, favourites, fresh, benchmark, type(AimType) }
    @Local private var f: Filter = .all
    @Local private var q = ""
    private var list: [Scenario] {
        let base: [Scenario]
        switch f {
        case .all: base = Catalog.all
        case .favourites: base = (Benchmark.all + Catalog.all).filter { m.settings.favorites.contains($0.id) }
        case .fresh: base = Catalog.all.filter { m.history.best($0.id, m.settings.tier) == nil }
        case .benchmark: base = Benchmark.all
        case .type(let t): base = Catalog.of(t)
        }
        return q.isEmpty ? base : (Benchmark.all + Catalog.all).filter { $0.name.localizedCaseInsensitiveContains(q) || $0.type.label.localizedCaseInsensitiveContains(q) || $0.blurb.localizedCaseInsensitiveContains(q) }
    }
    private var title: (String, String) {
        if !q.isEmpty { return ("Search", "\(list.count) \(list.count == 1 ? "scenario matches" : "scenarios match") \u{201C}\(q)\u{201D}.") }
        switch f {
        case .all: return ("All scenarios", "\(Catalog.all.count) scenarios across \(AimType.allCases.count) aim types, each with five difficulties.")
        case .favourites: return ("Favourites", "Everything you starred.")
        case .fresh: return ("Not played yet", "Scenarios without a score on \(Tier.names[m.settings.tier]).")
        case .benchmark: return ("Benchmark scenarios", "The 21 scenarios that decide your rank.")
        case .type(let t): return (t.label, t.trains)
        }
    }
    var body: some View {
        HStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: S(2)) {
                SearchBox(text: $q).padding(.bottom, S(12))
                row("All scenarios", Catalog.all.count, .all); row("Benchmark", Benchmark.all.count, .benchmark)
                if !m.settings.favorites.isEmpty { row("Favourites", m.settings.favorites.count, .favourites) }
                row("Not played yet", Catalog.all.filter { m.history.best($0.id, m.settings.tier) == nil }.count, .fresh)
                Spacer().frame(height: S(14))
                ForEach(AimType.allCases) { t in row(t.label, Catalog.of(t).count, .type(t)) }
            }.padding(S(16)) }.frame(width: S(248))
            Rectangle().fill(Color.line).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: S(18)) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: S(4)) { Text(title.0).font(.title(24)); Text(title.1).font(.ui(14)).foregroundStyle(Color.dim) }
                        Spacer()
                        if f == .benchmark && q.isEmpty { Seg(items: Benchmark.difficulties.enumerated().map { ($0.offset, $0.element) }, sel: $m.benchTier).frame(width: S(300)) }
                        else { Seg(items: Tier.names.enumerated().map { ($0.offset, $0.element) }, sel: $m.settings.tier).frame(width: S(380)) }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: S(210)), spacing: S(12))], spacing: S(12)) { ForEach(list) { s in Card(s: s) } }
                }.padding(S(24))
            }
            Rectangle().fill(Color.line).frame(width: 1)
            Detail(s: Catalog.byId[m.selected] ?? Catalog.all[0], tier: Benchmark.isBenchmark(m.selected) ? m.benchTier : m.settings.tier).frame(width: S(370))
        }.onAppear { if let t = m.focus { f = .type(t); m.focus = nil } }
    }
    private func row(_ t: String, _ n: Int, _ v: Filter) -> some View {
        let on = f == v && q.isEmpty
        return SideRow(on: on) { f = v; q = ""; if case .type(let t) = v { m.selected = Catalog.of(t)[0].id } else if v == .benchmark { m.selected = Benchmark.all[0].id } } label: { HStack { Text(t).font(.ui(14, on ? .semibold : .regular)).foregroundStyle(on ? Color.text : .dim); Spacer(); Text("\(n)").font(.num(12, .regular)).foregroundStyle(Color.faint) } }
    }
}
struct Card: View {
    @EnvironmentObject var m: AppModel
    let s: Scenario
    @Local private var over = false
    var body: some View {
        let t = Benchmark.isBenchmark(s.id) ? m.benchTier : m.settings.tier, b = m.history.best(s.id, t), on = m.selected == s.id
        VStack(alignment: .leading, spacing: S(4)) {
            TraceView(spec: s.spec(t), color: on || over ? .accent : Color(RGB(0xB9BCC2))).frame(height: S(88)).frame(maxWidth: .infinity)
            HStack { Text(s.name).font(.ui(14.5, .semibold)).lineLimit(1); Spacer(); if m.settings.favorites.contains(s.id) { Image(systemName: "star.fill").font(.ui(10)).foregroundStyle(Color.accent) } }
            HStack { Text(b.map(fmt) ?? "Not played").font(.num(12, .regular)).foregroundStyle(Color.faint); Spacer(); ScoreTag(id: s.id, tier: t, score: b) }
        }
        .padding(S(12)).background(RoundedRectangle(cornerRadius: S(10)).fill(on ? Color.raised : Color.panel)).overlay(RoundedRectangle(cornerRadius: S(10)).stroke(on ? Color.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle()).onHover { over = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded { m.selected = s.id; m.playSelected() }).onTapGesture { m.selected = s.id }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
struct Detail: View {
    @EnvironmentObject var m: AppModel
    let s: Scenario, tier: Int
    var body: some View {
        let t = tier, spec = s.spec(t), runs = m.history.runs(s.id, t), best = m.history.best(s.id, t), bench = Benchmark.isBenchmark(s.id)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: S(18)) {
                    TraceView(spec: spec).frame(height: S(170)).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: S(10)).fill(Color.panel))
                    VStack(alignment: .leading, spacing: S(6)) {
                        HStack { Text(s.name).font(.title(23)); Spacer(); Button { m.toggleFavorite(s.id) } label: { Image(systemName: m.settings.favorites.contains(s.id) ? "star.fill" : "star").font(.ui(15)).foregroundStyle(m.settings.favorites.contains(s.id) ? Color.accent : Color.faint) }.buttonStyle(.plain).help("Favourite") }
                        TypeTag(type: s.type, full: true)
                        Text(s.blurb).font(.ui(14)).foregroundStyle(Color.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        Text(s.tip).font(.ui(13)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    Facts(spec: spec)
                    Ladder(id: s.id, tier: t, best: best)
                    if runs.count > 1 {
                        VStack(alignment: .leading, spacing: S(6)) { Text("Last \(min(runs.count, 20)) runs").font(.ui(12.5)).foregroundStyle(Color.dim); LineChart(v: runs.suffix(20).map(\.score), area: false, zero: false).frame(height: S(70)) }
                    }
                    if bench {
                        let l = min(max(m.standing.level(for: [s.type]), t * 2), t * 2 + 1)
                        VStack(alignment: .leading, spacing: S(8)) {
                            HStack { Text("Training versions").font(.ui(14, .semibold)); Spacer(); Button("Focus playlist") { m.training = .focus; m.trainingPick[.focus] = s.type.rawValue; m.page = .training }.buttonStyle(.plain).font(.ui(12.5, .medium)).foregroundStyle(Color.accent) }
                            ForEach(Variation.ramp(s.type), id: \.self) { v in
                                let id = s.id + "~" + v.rawValue
                                Button { m.playOne(id, l) } label: { HStack { VStack(alignment: .leading, spacing: S(1)) { Text(v.label).font(.ui(13, .medium)).foregroundStyle(Color.text); Text(m.history.best(id, l).map { "Best \(fmt($0))" } ?? v.blurb).font(.ui(11.5)).foregroundStyle(Color.faint).lineLimit(1) }; Spacer(); Image(systemName: "play.fill").font(.ui(9.5)).foregroundStyle(Color.dim) }.padding(.horizontal, S(10)).padding(.vertical, S(7)).background(RoundedRectangle(cornerRadius: S(7)).fill(Color.panel)).contentShape(Rectangle()) }.buttonStyle(.plain).help(v.blurb)
                            }
                        }
                    }
                }.padding(S(24))
            }
            Button { m.playOne(s.id, t) } label: { Text("Play \(s.tiers[min(t, s.tiers.count - 1)])").frame(maxWidth: .infinity) }.buttonStyle(Press(kind: .primary, big: true)).padding(S(24)).padding(.top, -S(8))
        }
    }
}
struct Facts: View {
    let spec: ScenarioSpec
    var body: some View {
        let f: [(String, String)] = [("Targets", "\(spec.count)"), ("Size", String(format: "%.1f°", spec.size))]
            + (spec.speed > 0 ? [("Speed", "\(Int(spec.speed))°/s")] : [])
            + (spec.life > 0 ? [("Visible for", String(format: "%.1f s", spec.life))] : [])
            + (spec.hp > 0 && spec.fire == .beam ? [("To kill", String(format: "%.2f s", spec.hp))] : []) + [("Length", "\(Int(spec.duration)) s")]
        HStack(alignment: .top, spacing: S(20)) { ForEach(f, id: \.0) { x in VStack(alignment: .leading, spacing: S(2)) { Text(x.1).font(.num(15)); Text(x.0).font(.ui(11.5)).foregroundStyle(Color.faint) } } }
    }
}
/// The scores to reach: four ranks for a benchmark scenario, five stars for any other.
struct Ladder: View {
    let id: String, tier: Int, best: Double?
    var body: some View {
        let ranks = Rank.thresholds(id, tier), th = ranks ?? Stars.thresholds(id, tier) ?? []
        if !th.isEmpty {
            VStack(spacing: S(7)) {
                ForEach(th.indices.reversed(), id: \.self) { i in
                    let got = (best ?? 0) >= Double(th[i]), r = tier * 4 + i + 1
                    HStack(spacing: S(10)) {
                        if ranks != nil { Badge(rank: r, size: 17).opacity(got ? 1 : 0.4); Text(Rank.names[r]).font(.ui(13, got ? .semibold : .regular)).foregroundStyle(got ? Color.rank(r) : Color.dim) } else { StarRow(n: i + 1, size: 11).opacity(got ? 1 : 0.45) }
                        Spacer(); Text(fmt(Double(th[i]))).font(.num(13, .regular)).foregroundStyle(got ? Color.text : Color.faint)
                    }
                }
                HStack { Text("Your best").font(.ui(13, .semibold)); Spacer(); Text(best.map(fmt) ?? "Not played").font(.num(13)) }.padding(.top, S(4))
            }
        }
    }
}

struct PauseView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
            VStack(spacing: S(12)) {
                Text("Paused").font(.title(28)); Text(m.current?.name ?? "").font(.ui(14)).foregroundStyle(Color.dim).padding(.bottom, S(10))
                Button { m.resume() } label: { Text("Resume").frame(width: S(220)) }.buttonStyle(Press(kind: .primary, big: true))
                Button { m.again() } label: { Text("Restart").frame(width: S(220)) }.buttonStyle(Press(big: true))
                if m.session != nil { Button { m.skipItem() } label: { Text("Skip scenario").frame(width: S(220)) }.buttonStyle(Press(big: true)) }
                Button { m.toMenu() } label: { Text(m.session != nil ? "Leave playlist" : "Quit to menu").frame(width: S(220)) }.buttonStyle(Press(big: true))
                if m.session != nil { Text("Your progress is kept for today").font(.ui(12.5)).foregroundStyle(Color.faint) }
                Text("Esc resumes, R restarts").font(.ui(12.5)).foregroundStyle(Color.faint).padding(.top, S(6))
            }.panel(36)
        }
    }
}
