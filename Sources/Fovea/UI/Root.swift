import SwiftUI

struct RootView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ZStack {
            switch m.stage {
            case .playing: Color.clear
            case .paused: PauseView()
            case .results: ResultsView().background(Color.ink)
            case .menu:
                VStack(spacing: 0) {
                    TopBar()
                    switch m.page {
                    case .train: TrainPage(); case .routines: RoutinesPage(); case .lab: LabPage()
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

// MARK: train
struct TrainPage: View {
    @EnvironmentObject var m: AppModel
    private var list: [Scenario] { m.focus.map(Catalog.of) ?? Catalog.all }
    @Local private var favs = false
    var body: some View {
        HStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: S(2)) {
                row("All scenarios", Catalog.all.count, m.focus == nil && !favs) { m.focus = nil; favs = false }
                if !m.settings.favorites.isEmpty { row("Favourites", m.settings.favorites.count, favs) { favs = true; m.focus = nil } }
                Spacer().frame(height: S(14))
                ForEach(AimType.allCases) { t in row(t.label, Catalog.of(t).count, m.focus == t) { m.focus = t; favs = false; m.selected = Catalog.of(t)[0].id } }
            }.padding(S(16)) }.frame(width: S(236))
            Rectangle().fill(Color.line).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: S(18)) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: S(4)) {
                            Text(favs ? "Favourites" : (m.focus?.label ?? "All scenarios")).font(.title(24))
                            Text(m.focus?.trains ?? "\(Catalog.all.count) scenarios across \(AimType.allCases.count) aim types, each with five difficulties.").font(.ui(14)).foregroundStyle(Color.dim)
                        }
                        Spacer()
                        Seg(items: Tier.names.enumerated().map { ($0.offset, $0.element) }, sel: $m.settings.tier).frame(width: S(380))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: S(210)), spacing: S(12))], spacing: S(12)) {
                        ForEach(favs ? Catalog.all.filter { m.settings.favorites.contains($0.id) } : list) { s in Card(s: s) }
                    }
                }.padding(S(24))
            }
            Rectangle().fill(Color.line).frame(width: 1)
            Detail(s: Catalog.byId[m.selected] ?? Catalog.all[0]).frame(width: S(380))
        }
    }
    private func row(_ t: String, _ n: Int, _ on: Bool, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { HStack { Text(t).font(.ui(14, on ? .semibold : .regular)).foregroundStyle(on ? Color.text : Color.dim); Spacer(); Text("\(n)").font(.num(12, .regular)).foregroundStyle(Color.faint) }.padding(.horizontal, S(12)).padding(.vertical, S(9)).background(RoundedRectangle(cornerRadius: S(7)).fill(on ? Color.raised : .clear)).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}
struct Card: View {
    @EnvironmentObject var m: AppModel
    let s: Scenario
    @Local private var over = false
    var body: some View {
        let t = m.settings.tier, b = m.history.best(s.id, t), on = m.selected == s.id
        VStack(alignment: .leading, spacing: S(4)) {
            TraceView(spec: s.spec(t), color: on || over ? .accent : Color(RGB(0xB9BCC2))).frame(height: S(88)).frame(maxWidth: .infinity)
            HStack { Text(s.name).font(.ui(14.5, .semibold)).lineLimit(1); Spacer(); if m.settings.favorites.contains(s.id) { Image(systemName: "star.fill").font(.ui(10)).foregroundStyle(Color.accent) } }
            HStack { Text(b.map(fmt) ?? "Not played").font(.num(12, .regular)).foregroundStyle(Color.faint); Spacer(); RankTag(rank: b.flatMap { Ranks.rank(s.id, t, $0) }) }
        }
        .padding(S(12)).background(RoundedRectangle(cornerRadius: S(10)).fill(on ? Color.raised : Color.panel)).overlay(RoundedRectangle(cornerRadius: S(10)).stroke(on ? Color.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle()).onHover { over = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded { m.selected = s.id; m.playSelected() }).onTapGesture { m.selected = s.id }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
struct Detail: View {
    @EnvironmentObject var m: AppModel
    let s: Scenario
    var body: some View {
        let t = m.settings.tier, spec = s.spec(t), runs = m.history.runs(s.id, t), best = m.history.best(s.id, t)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: S(18)) {
                    TraceView(spec: spec).frame(height: S(190)).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: S(10)).fill(Color.panel))
                    VStack(alignment: .leading, spacing: S(6)) {
                        HStack { Text(s.name).font(.title(23)); Spacer(); Button { m.toggleFavorite(s.id) } label: { Image(systemName: m.settings.favorites.contains(s.id) ? "star.fill" : "star").font(.ui(15)).foregroundStyle(m.settings.favorites.contains(s.id) ? Color.accent : Color.faint) }.buttonStyle(.plain).help("Favourite") }
                        Text(s.blurb).font(.ui(14)).foregroundStyle(Color.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        Text(s.tip).font(.ui(13)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    Facts(spec: spec)
                    if let th = Ranks.thresholds(s.id, t) { Ladder(th: th, best: best) }
                    if runs.count > 1 {
                        VStack(alignment: .leading, spacing: S(6)) { Text("Last \(min(runs.count, 20)) runs").font(.ui(12.5)).foregroundStyle(Color.dim); LineChart(v: runs.suffix(20).map(\.score), area: false, zero: false).frame(height: S(70)) }
                    }
                }.padding(S(24))
            }
            Button { m.playSelected() } label: { Text("Play \(Tier.names[t])").frame(maxWidth: .infinity) }.buttonStyle(Press(kind: .primary, big: true)).padding(S(24)).padding(.top, -S(8))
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
struct Ladder: View {
    let th: [Int]; let best: Double?
    var body: some View {
        VStack(spacing: S(7)) {
            ForEach((0..<5).reversed(), id: \.self) { i in
                let got = (best ?? 0) >= Double(th[i])
                HStack(spacing: S(10)) {
                    Circle().fill(got ? Color.rank(i + 1) : Color.clear).overlay(Circle().stroke(Color.rank(i + 1).opacity(got ? 1 : 0.45), lineWidth: 1.5)).frame(width: S(9), height: S(9))
                    Text(Ranks.names[i + 1]).font(.ui(13, got ? .semibold : .regular)).foregroundStyle(got ? Color.text : Color.dim); Spacer()
                    Text(fmt(Double(th[i]))).font(.num(13, .regular)).foregroundStyle(got ? Color.text : Color.faint)
                }
            }
            HStack { Text("Your best").font(.ui(13, .semibold)); Spacer(); Text(best.map(fmt) ?? "Not played").font(.num(13)) }.padding(.top, S(4))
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
                Button { m.toMenu() } label: { Text("Quit to menu").frame(width: S(220)) }.buttonStyle(Press(big: true))
                Text("Esc resumes, R restarts").font(.ui(12.5)).foregroundStyle(Color.faint).padding(.top, S(6))
            }.panel(36)
        }
    }
}
