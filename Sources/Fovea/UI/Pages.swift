import SwiftUI
import UniformTypeIdentifiers

// MARK: results
struct ResultsView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        if let r = m.result {
            let rank = Ranks.rank(r.scenario, r.tier, r.score), pb = r.score > (m.previousBest ?? 0)
            VStack(alignment: .leading, spacing: S(26)) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: S(6)) {
                        Text("\(r.name), \(Tier.names[r.tier])").font(.ui(16)).foregroundStyle(Color.dim)
                        HStack(alignment: .firstTextBaseline, spacing: S(18)) {
                            Text(fmt(r.score)).font(.system(size: S(76), weight: .bold).width(.expanded))
                            if let rank { Text(Ranks.names[rank]).font(.title(26)).foregroundStyle(Color.rank(rank)) }
                        }
                        Text(headline(r, pb)).font(.ui(15)).foregroundStyle(pb ? Color.accent : Color.dim)
                    }
                    Spacer()
                    if let q = m.routine { VStack(alignment: .trailing, spacing: S(8)) { Text(q.name).font(.ui(14, .semibold)); HStack(spacing: S(4)) { ForEach(q.items.indices, id: \.self) { i in Capsule().fill(i <= m.routineIndex ? Color.accent : Color.line).frame(width: S(22), height: S(4)) } } } }
                }
                HStack(alignment: .top, spacing: S(36)) { ForEach(stats(r), id: \.0) { s in VStack(alignment: .leading, spacing: S(3)) { Text(s.1).font(.num(22)); Text(s.0).font(.ui(12.5)).foregroundStyle(Color.faint) } } }
                HStack(alignment: .top, spacing: S(20)) {
                    VStack(alignment: .leading, spacing: S(10)) { Text(r.times.isEmpty ? "Pace through the run" : "Reaction time, target by target").font(.ui(14, .semibold)); LineChart(v: r.times.isEmpty ? pace(r) : r.times.map(Double.init), area: r.times.isEmpty, zero: r.times.isEmpty).frame(maxHeight: .infinity); Text(r.times.isEmpty ? "Points earned each second, smoothed" : "Lower is faster").font(.ui(12)).foregroundStyle(Color.faint) }.panel().frame(maxWidth: .infinity)
                    if r.scenario != "greenlight" { VStack(alignment: .leading, spacing: S(10)) { Text(isTrack(r) ? "Where your crosshair sat" : "Where your shots landed").font(.ui(14, .semibold)); AimMap(r: r).frame(maxWidth: .infinity, maxHeight: .infinity); Text(caption(r)).font(.ui(12)).foregroundStyle(Color.faint) }.panel().frame(width: S(420)) }
                    VStack(alignment: .leading, spacing: S(14)) {
                        Text("What to work on").font(.ui(14, .semibold)); ForEach(advice(r), id: \.self) { Text($0).font(.ui(13.5)).foregroundStyle(Color.text.opacity(0.88)).fixedSize(horizontal: false, vertical: true) }
                        Spacer(); if let th = Ranks.thresholds(r.scenario, r.tier) { Ladder(th: th, best: max(m.previousBest ?? 0, r.score)) }
                    }.panel().frame(width: S(310))
                }.frame(maxHeight: S(430))
                HStack(spacing: S(12)) {
                    if m.routine != nil { Button(m.routineIndex + 1 < (m.routine?.items.count ?? 0) ? "Next scenario" : "Finish routine") { m.next() }.buttonStyle(Press(kind: .primary, big: true)); Button("Play again") { m.again() }.buttonStyle(Press(big: true)) }
                    else { Button("Play again") { m.again() }.buttonStyle(Press(kind: .primary, big: true)) }
                    if !r.custom, r.tier < 4, (rank ?? 0) >= 4 { Button("Try \(Tier.names[r.tier + 1])") { m.settings.tier = r.tier + 1; if let s = m.spec(r.scenario) { m.play(s) } }.buttonStyle(Press(big: true)) }
                    Button("Back to menu") { m.toMenu() }.buttonStyle(Press(kind: .quiet, big: true)); Spacer()
                    Text(String(format: "%.0f fps, %.1f ms input to frame", r.fps, r.latency)).font(.num(12.5, .regular)).foregroundStyle(Color.faint)
                }
                Text("Return continues, R replays, Esc goes back").font(.ui(12.5)).foregroundStyle(Color.faint)
            }.padding(S(48)).frame(maxWidth: S(1500), maxHeight: .infinity).frame(maxWidth: .infinity)
        }
    }
    private func caption(_ r: RunResult) -> String {
        if r.scenario == "crossing" { return "Left of centre is early, right is late." }
        return isTrack(r) ? "Shown as if the target moves right. Right of centre is ahead, left is behind." : "Shown as if every flick goes right. Right of centre is overshoot, left is undershoot."
    }
    private func isTrack(_ r: RunResult) -> Bool { r.shots == 0 }
    private func headline(_ r: RunResult, _ pb: Bool) -> String {
        guard let p = m.previousBest else { return "First run on this difficulty" }
        return pb ? "New best, up \(fmt(r.score - p)) from \(fmt(p))" : "\(fmt(p - r.score)) short of your best, \(fmt(p))"
    }
    private func stats(_ r: RunResult) -> [(String, String)] {
        var s: [(String, String)] = [(isTrack(r) && r.kills == 0 ? "On target" : "Accuracy", String(format: "%.1f%%", r.accuracy * 100))]
        if r.kills > 0 { s.append(("Kills", "\(r.kills)")) }
        if r.shots > 0 { s.append(("Shots", "\(r.shots)")) }
        if r.reaction > 0 { s.append(("Average reaction", "\(Int(r.reaction)) ms")); s.append(("Fastest", "\(Int(r.bestReaction)) ms")) } else if r.avgTTK > 0 { s.append(("Per kill", "\(Int(r.avgTTK * 1000)) ms")) }
        if r.escaped > 0 { s.append(("Escaped", "\(r.escaped)")) }
        return s
    }
    private func pace(_ r: RunResult) -> [Double] {
        let t = r.timeline.map(Double.init); guard t.count > 6, r.reaction == 0 else { return t }
        let d = zip(t.dropFirst(), t).map { max($0 - $1, 0) }
        return d.indices.map { i in let w = d[max(0, i - 2)...min(d.count - 1, i + 2)]; return w.reduce(0, +) / Double(w.count) }
    }
    private func advice(_ r: RunResult) -> [String] {
        var o: [String] = []
        let b = abs(r.bias), dir = r.bias > 0
        if isTrack(r) {
            if b > 0.25 { o.append(dir ? String(format: "You sat ahead of the target by %.1f of its radius. Slow down and let it come to you.", b) : String(format: "You trailed the target by %.1f of its radius. Look at its leading edge.", b)) } else if r.accuracy > 0.3 { o.append("You were centred, neither ahead nor behind. The time you lost was from jitter or direction changes.") }
        } else if r.scenario == "crossing" {
            if b > 0.2 { o.append(dir ? "You click late on average. Start the click before the target reaches the centre." : "You click early on average. Wait a touch longer.") }
        } else if r.reaction == 0 || r.scenario == "peekaboo" {
            if b > 0.18 { o.append(dir ? String(format: "You overshoot by %.1f of the target's radius on average. Brake earlier.", b) : String(format: "You stop short by %.1f of the target's radius on average. Commit to the full flick.", b)) } else if r.shots > 10 { o.append("Your shots are centred, with no overshoot or undershoot habit.") }
            if r.accuracy < 0.75 { o.append("Accuracy is below 75%, and it multiplies your score. Slow down until you hit about 9 in 10.") } else if r.accuracy > 0.95 && r.shots > 15 { o.append("Accuracy is above 95%. You can afford to go faster.") }
        }
        let p = pace(r); if p.count > 30, r.reaction == 0 {
            let a = p.prefix(p.count / 3).reduce(0, +), c = p.suffix(p.count / 3).reduce(0, +)
            if a > 0 && c < a * 0.85 { o.append("Your pace fell by \(Int((1 - c / a) * 100))% in the last third. Loosen your grip and keep breathing.") }
        }
        if let s = Catalog.byId[r.scenario] { o.append(s.tip) }
        return Array(o.prefix(3))
    }
}
struct AimMap: View {
    let r: RunResult
    var body: some View {
        Canvas { c, s in
            let R = min(s.width / 6.4, s.height / 5), m = CGPoint(x: s.width / 2, y: s.height / 2)
            var ax = Path(); ax.move(to: CGPoint(x: 0, y: m.y)); ax.addLine(to: CGPoint(x: s.width, y: m.y)); ax.move(to: CGPoint(x: m.x, y: 0)); ax.addLine(to: CGPoint(x: m.x, y: s.height)); c.stroke(ax, with: .color(.line))
            let ring = Path(ellipseIn: CGRect(x: m.x - R, y: m.y - R, width: R * 2, height: R * 2)); c.fill(ring, with: .color(.raised)); c.stroke(ring, with: .color(.faint), lineWidth: 1)
            let n = r.map.count / 3, d = S(n > 500 ? 1.5 : 2.4)
            for i in 0..<n {
                let x = CGFloat(r.map[i * 3]), y = CGFloat(r.map[i * 3 + 1]), p = CGPoint(x: m.x + x * R, y: m.y - y * R)
                if p.x < 0 || p.x > s.width || p.y < 0 || p.y > s.height { continue }
                c.fill(Path(ellipseIn: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2)), with: .color((r.map[i * 3 + 2] > 0.5 ? Color(RGB(0x6FC3A7)) : Color.accent).opacity(n > 500 ? 0.45 : 0.8)))
            }
            let bx = m.x + CGFloat(r.bias) * R; var b = Path(); b.move(to: CGPoint(x: bx, y: m.y - R * 1.3)); b.addLine(to: CGPoint(x: bx, y: m.y + R * 1.3)); c.stroke(b, with: .color(.text), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
    }
}

// MARK: routines
struct RoutinesPage: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let favs = m.settings.favorites.filter { Catalog.byId[$0] != nil }
        let all = Routine.all + (favs.isEmpty ? [] : [Routine(id: "fav", name: "Your favourites", blurb: "Everything you starred, in the order you added it.", items: favs)])
        ScrollView { VStack(alignment: .leading, spacing: S(20)) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: S(4)) { Text("Routines").font(.title(24)); Text("Scenarios played back to back, about a minute each.").font(.ui(14)).foregroundStyle(Color.dim) }
                Spacer(); Seg(items: Tier.names.enumerated().map { ($0.offset, $0.element) }, sel: $m.settings.tier).frame(width: S(380))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: S(430)), spacing: S(16), alignment: .top)], alignment: .leading, spacing: S(16)) {
                ForEach(all) { r in
                    VStack(alignment: .leading, spacing: S(14)) {
                        HStack(alignment: .top) { VStack(alignment: .leading, spacing: S(4)) { Text(r.name).font(.ui(18, .semibold)); Text(r.blurb).font(.ui(13)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }; Spacer(); Button("Start, \(r.items.count) min") { m.start(r) }.buttonStyle(Press(kind: .primary)) }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: S(8)), count: 5), spacing: S(8)) {
                            ForEach(Array(r.items.enumerated()), id: \.offset) { _, i in VStack(spacing: S(2)) { TraceView(spec: Catalog.byId[i]!.spec(m.settings.tier), color: Color(RGB(0xB9BCC2))).frame(height: S(38)); Text(Catalog.byId[i]!.name).font(.ui(10.5)).foregroundStyle(Color.faint).lineLimit(1) } }
                        }
                    }.panel()
                }
            }
        }.padding(S(32)) }
    }
}

// MARK: lab
struct LabPage: View {
    @EnvironmentObject var m: AppModel
    @Local private var type: AimType = .dynamic
    @Local private var s = Generator.make(.dynamic, tier: 1, seed: 77)
    var body: some View {
        HStack(alignment: .top, spacing: S(24)) {
            ScrollView { VStack(alignment: .leading, spacing: S(20)) {
                VStack(alignment: .leading, spacing: S(4)) { Text("Scenario lab").font(.title(24)); Text("Generate a new scenario for any aim type, then tune it.").font(.ui(14)).foregroundStyle(Color.dim) }
                Chips(items: AimType.allCases.map { ($0, $0.label) }, sel: Binding(get: { type }, set: { type = $0; roll() }), min: 150)
                HStack { Seg(items: Tier.names.enumerated().map { ($0.offset, $0.element) }, sel: Binding(get: { s.tier }, set: { s.tier = $0; roll() })); Button { roll() } label: { Label("Generate", systemImage: "dice") }.buttonStyle(Press(kind: .primary)) }
                TraceView(spec: s).frame(height: S(260)).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: S(10)).fill(Color.panel))
                HStack { TextField("Name", text: $s.name).textFieldStyle(.plain).font(.title(20)).frame(maxWidth: S(360)); Spacer(); Facts(spec: s) }
                HStack(spacing: S(12)) {
                    Button("Play") { m.routine = nil; m.play(s) }.buttonStyle(Press(kind: .primary, big: true))
                    Button(m.settings.custom.contains { $0.id == s.id } ? "Save changes" : "Save scenario") { if let i = m.settings.custom.firstIndex(where: { $0.id == s.id }) { m.settings.custom[i] = s } else { m.settings.custom.append(s) } }.buttonStyle(Press(big: true))
                }
                if !m.settings.custom.isEmpty {
                    Text("Saved").font(.ui(15, .semibold)).padding(.top, S(8))
                    ForEach(m.settings.custom) { c in HStack(spacing: S(14)) {
                        TraceView(spec: c, color: Color(RGB(0xB9BCC2))).frame(width: S(90), height: S(44))
                        VStack(alignment: .leading, spacing: S(2)) { Text(c.name).font(.ui(14, .semibold)); Text("\(c.type.label), \(Tier.names[c.tier])" + (m.history.best(c.id, c.tier).map { ", best \(fmt($0))" } ?? "")).font(.ui(12)).foregroundStyle(Color.faint) }
                        Spacer(); Button("Edit") { type = c.type; s = c }.buttonStyle(Press()); Button("Delete") { m.settings.custom.removeAll { $0.id == c.id } }.buttonStyle(Press()); Button("Play") { m.routine = nil; m.play(c) }.buttonStyle(Press(kind: .primary))
                    }.panel(12) }
                }
            }.padding(.vertical, S(32)) }.frame(maxWidth: .infinity)
            ScrollView { VStack(alignment: .leading, spacing: S(20)) {
                Group2(title: "Targets") {
                    if s.spawn != .home && s.spawn != .aim { Slide(label: "How many", v: $s.count.d, range: 1...12, step: 1) { "\(Int($0))" } }
                    Slide(label: "Size", v: $s.size.d, range: 0.4...14) { String(format: "%.1f°", $0) }
                    if s.fire == .beam && s.hp > 0 { Slide(label: "Time to kill", v: $s.hp.d, range: 0.08...3) { String(format: "%.2f s", $0) } }
                    Slide(label: "Disappears after", v: $s.life.d, range: 0...5, step: 0.1) { $0 == 0 ? "Never" : String(format: "%.1f s", $0) }
                    Seg(items: BodyKind.allCases.map { ($0, $0.rawValue.capitalized) }, sel: $s.body)
                }
                Group2(title: "Movement") {
                    Chips(items: Motion.allCases.filter { $0 != .cross }.map { ($0, ["toss": "Launched", "hop": "Bouncy", "sine": "Swing", "fall": "Falling", "bounce": "Drift", "blink": "Teleport", "strafe": "Dodge"][$0.rawValue] ?? $0.rawValue.capitalized) }, sel: Binding(get: { s.motion }, set: { n in s.motion = n; if n != .still && s.speed < 3 { s.speed = 15 }; if n == .toss || n == .hop { s.accel = max(min(s.accel, 120), 40); s.body = .ball }; if n == .orbit { s.yaw = 180 } else if s.yaw > 90 { s.yaw = 40 } }), min: 84)
                    if s.motion != .still {
                        Slide(label: "Speed", v: $s.speed.d, range: 1...140) { "\(Int($0))°/s" }; Slide(label: "Speed variation", v: $s.speedVar.d, range: 0...0.6) { "\(Int($0 * 100))%" }
                        if [.strafe, .dash, .blink].contains(s.motion) { Slide(label: "Shortest time between turns", v: Binding(get: { Double(s.turnLo) }, set: { s.turnLo = Float($0); s.turnHi = max(s.turnHi, s.turnLo + 0.05) }), range: 0.1...2) { String(format: "%.2f s", $0) }; Slide(label: "Longest time between turns", v: Binding(get: { Double(s.turnHi) }, set: { s.turnHi = Float($0); s.turnLo = min(s.turnLo, s.turnHi - 0.05) }), range: 0.15...4) { String(format: "%.2f s", $0) } }
                        if s.body == .ball { Slide(label: "Vertical movement", v: $s.vertical.d, range: 0...1) { "\(Int($0 * 100))%" } } else { Slide(label: "Jumps per second", v: $s.jump.d, range: 0...2) { String(format: "%.1f", $0) } }
                    }
                }
                Group2(title: "Space and time") {
                    if s.motion != .orbit { Slide(label: "Width", v: $s.yaw.d, range: 5...85) { "\(Int($0 * 2))°" } }
                    if s.body == .ball { Slide(label: "Height", v: Binding(get: { Double(s.pitchHi - s.pitchLo) }, set: { let h = Float($0); s.pitchLo = -h * 0.42; s.pitchHi = h * 0.58 }), range: 4...80) { "\(Int($0))°" }; Slide(label: "Distance", v: $s.dist.d, range: 6...40) { "\(Int($0)) m" } }
                    Slide(label: "Length", v: $s.duration, range: 15...300, step: 15) { "\(Int($0)) s" }
                }
            }.panel().padding(.vertical, S(32)) }.frame(width: S(380))
        }.padding(.horizontal, S(32))
    }
    private func roll() { s = Generator.make(type, tier: s.tier, seed: UInt64.random(in: 0..<(1 << 40))) }
}

// MARK: progress
struct ProgressPage: View {
    @EnvironmentObject var m: AppModel
    @Local private var pick: RunResult?
    private func level(_ t: AimType) -> (Double, Int)? {
        let v = Catalog.of(t).flatMap { s in (0..<5).compactMap { k in m.history.best(s.id, k).flatMap { Ranks.progress(s.id, k, $0) } } }
        return v.isEmpty ? nil : (v.reduce(0, +) / Double(v.count), v.count)
    }
    var body: some View {
        let runs = m.history.runs
        if runs.isEmpty {
            VStack(spacing: S(12)) { Text("No runs yet").font(.title(22)); Text("Play the full assessment to see which aim types need work.").font(.ui(14)).foregroundStyle(Color.dim); Button("Start full assessment") { m.start(Routine.all.first { $0.id == "bench" }!) }.buttonStyle(Press(kind: .primary, big: true)).padding(.top, S(8)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView { HStack(alignment: .top, spacing: S(24)) {
                VStack(alignment: .leading, spacing: S(24)) {
                    Text("Progress").font(.title(24))
                    HStack(spacing: S(40)) { stat("Runs", "\(runs.count)"); stat("Time trained", time(runs.reduce(0) { $0 + $1.duration })); stat("Days", "\(Set(runs.map { Calendar.current.startOfDay(for: $0.date) }).count)"); stat("Scenarios tried", "\(Set(runs.filter { !$0.custom }.map(\.scenario)).count) of \(Catalog.all.count)") }
                    VStack(alignment: .leading, spacing: S(14)) {
                        Text("Average rank by aim type").font(.ui(15, .semibold))
                        ForEach(AimType.allCases) { t in
                            let l = level(t)
                            HStack(spacing: S(14)) {
                                Text(t.label).font(.ui(13.5)).frame(width: S(150), alignment: .leading)
                                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Color.raised); if let l { Capsule().fill(Color.rank(Int(l.0))).frame(width: max(g.size.width * l.0 / 5, S(8))) } } }.frame(height: S(8))
                                Text(l.map { Ranks.names[Int($0.0)] } ?? "Not played").font(.ui(12.5, .medium)).foregroundStyle(l.map { Color.rank(Int($0.0)) } ?? .faint).frame(width: S(80), alignment: .trailing)
                            }
                        }
                        Text("Ranks are estimates based on simulated players, not on other people's scores.").font(.ui(12)).foregroundStyle(Color.faint)
                    }.panel()
                    if let p = pick ?? runs.last {
                        let h = m.history.runs(p.scenario, p.tier)
                        VStack(alignment: .leading, spacing: S(10)) {
                            HStack { Text("\(p.name), \(Tier.names[p.tier])").font(.ui(15, .semibold)); Spacer(); Text("\(h.count) \(h.count == 1 ? "run" : "runs"), best \(fmt(h.map(\.score).max() ?? 0))").font(.num(12.5, .regular)).foregroundStyle(Color.dim) }
                            if h.count > 1 { LineChart(v: h.map(\.score), guides: (Ranks.thresholds(p.scenario, p.tier) ?? []).enumerated().map { (Double($0.element), Color.rank($0.offset + 1)) }, area: false, zero: false).frame(height: S(200)) } else { Text("Play this again to start a graph.").font(.ui(13)).foregroundStyle(Color.faint).frame(height: S(60)) }
                        }.panel()
                    }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: S(4)) {
                    Text("Recent runs").font(.ui(15, .semibold)).padding(.bottom, S(8))
                    ForEach(runs.suffix(40).reversed()) { r in
                        Button { pick = r } label: { HStack { VStack(alignment: .leading, spacing: S(2)) { Text(r.name).font(.ui(13.5, .medium)); Text("\(Tier.names[r.tier]), \(r.date.formatted(.relative(presentation: .named)))").font(.ui(11.5)).foregroundStyle(Color.faint) }; Spacer(); VStack(alignment: .trailing, spacing: S(2)) { Text(fmt(r.score)).font(.num(13.5)); RankTag(rank: Ranks.rank(r.scenario, r.tier, r.score)) } }.padding(.vertical, S(7)).padding(.horizontal, S(10)).background(RoundedRectangle(cornerRadius: S(7)).fill(pick?.id == r.id ? Color.raised : .clear)).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }.panel(16).frame(width: S(360))
            }.padding(S(32)) }
        }
    }
    private func stat(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: S(3)) { Text(b).font(.num(24)); Text(a).font(.ui(12.5)).foregroundStyle(Color.faint) } }
    private func time(_ s: Double) -> String { s < 3600 ? "\(Int(s / 60)) min" : String(format: "%.1f h", s / 3600) }
}

// MARK: look
struct LookPage: View {
    @EnvironmentObject var m: AppModel
    enum Tab: String, CaseIterable { case themes = "Themes", target = "Target", arena = "Arena", cross = "Crosshair" }
    @Local private var tab: Tab = .themes
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Seg(items: Tab.allCases.map { ($0, $0.rawValue) }, sel: $tab).padding(S(20))
                ScrollView { VStack(alignment: .leading, spacing: S(24)) { switch tab { case .themes: themes; case .target: target; case .arena: arena; case .cross: cross } }.padding(.horizontal, S(24)).padding(.bottom, S(30)) }
            }.frame(width: S(440)).background(Color.ink)
            Rectangle().fill(Color.line).frame(width: 1)
            VStack { Spacer(); HStack { Spacer(); Seg(items: [(BodyKind.ball, "Targets"), (.bot, "Bots"), (.pill, "Pills")], sel: $m.previewBody).frame(width: S(260)) }.padding(S(24)) }
        }
    }
    private var themes: some View {
        VStack(alignment: .leading, spacing: S(10)) {
            Text("A theme sets targets, arena and crosshair colour together. Change any part of it afterwards.").font(.ui(13)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: S(10)), GridItem(.flexible())], spacing: S(10)) {
                ForEach(Preset.all) { p in
                    let v: (TargetLook, ArenaLook) = { var t = TargetLook(), a = ArenaLook(), c = Crosshair(); p.apply(&t, &a, &c); return (t, a) }()
                    Button { var s = m.settings; p.apply(&s.target, &s.arena, &s.cross); m.settings = s } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            ZStack { LinearGradient(colors: [Color(v.1.wall), Color(v.1.style.isSky ? v.1.line : v.1.wall)], startPoint: .top, endPoint: .bottom); VStack { Spacer(); Color(v.1.floor).frame(height: S(20)) }; Circle().fill(Color(v.0.color)).frame(width: S(22), height: S(22)) }.frame(height: S(70))
                            Text(p.id).font(.ui(13, .medium)).padding(S(10))
                        }.background(Color.raised).clipShape(RoundedRectangle(cornerRadius: S(9))).overlay(RoundedRectangle(cornerRadius: S(9)).stroke(v.0 == m.settings.target && v.1 == m.settings.arena ? Color.accent : .clear, lineWidth: 2))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    @ViewBuilder private var target: some View {
        Group2(title: "Shape") { Chips(items: TargetShape.allCases.map { ($0, $0.label) }, sel: $m.settings.target.shape); Text("All shapes cover the same area, and you hit exactly what you see, so scores stay comparable. Bots and pills keep their own bodies.").font(.ui(12)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true) }
        Group2(title: "Material") { Chips(items: TargetMaterial.allCases.map { ($0, $0.label) }, sel: $m.settings.target.material); Slide(label: "Glow", v: $m.settings.target.glow.d, range: 0...1) { "\(Int($0 * 100))%" }; Slide(label: "Opacity", v: $m.settings.target.opacity.d, range: 0.2...1) { "\(Int($0 * 100))%" } }
        Group2(title: "Pattern") { Chips(items: TargetPattern.allCases.map { ($0, $0.label) }, sel: $m.settings.target.pattern) }
        Group2(title: "Colours") {
            Chips(items: TargetColoring.allCases.map { ($0, $0.label) }, sel: $m.settings.target.coloring)
            Swatch(label: "Main", c: $m.settings.target.color); Swatch(label: "Second colour and patterns", c: $m.settings.target.second); Swatch(label: "Flash when hit", c: $m.settings.target.hit); Swatch(label: "Bot head", c: $m.settings.target.head); Swatch(label: "Decoy", c: $m.settings.target.decoy)
        }
        Group2(title: "Outline") { Slide(label: "Width", v: $m.settings.target.outline.d, range: 0...6, step: 0.5) { $0 == 0 ? "Off" : String(format: "%.1f px", $0) }; Swatch(label: "Colour", c: $m.settings.target.outlineColor) }
        Group2(title: "Feedback") {
            Text("When it appears").font(.ui(13)).foregroundStyle(Color.dim); Seg(items: SpawnAnim.allCases.map { ($0, $0.label) }, sel: $m.settings.target.spawn)
            Text("When it dies").font(.ui(13)).foregroundStyle(Color.dim); Seg(items: KillEffect.allCases.map { ($0, $0.label) }, sel: $m.settings.target.kill)
            Text("Health").font(.ui(13)).foregroundStyle(Color.dim); Seg(items: HealthStyle.allCases.map { ($0, $0.label) }, sel: $m.settings.target.health)
            Flip(label: "Shadow on the floor", on: $m.settings.target.shadow)
        }
    }
    @ViewBuilder private var arena: some View {
        Group2(title: "Room") { Chips(items: ArenaStyle.allCases.filter { !$0.isSky }.map { ($0, $0.label) }, sel: style) }
        Group2(title: "Open sky") { Chips(items: ArenaStyle.allCases.filter { $0.isSky }.map { ($0, $0.label) }, sel: style) }
        if m.settings.arena.style.needsImage {
            Group2(title: "Image") {
                HStack { Button("Choose image") { chooseImage() }.buttonStyle(Press()); Text(m.settings.arena.imagePath.isEmpty ? "None chosen" : (m.settings.arena.imagePath as NSString).lastPathComponent).font(.ui(12.5)).foregroundStyle(Color.dim).lineLimit(1).truncationMode(.middle) }
                Text(m.settings.arena.style == .panorama ? "Works best with a 2:1 panorama." : "Fills each wall without stretching.").font(.ui(12)).foregroundStyle(Color.faint)
            }
        }
        Group2(title: "Colours") { Swatch(label: m.settings.arena.style.isSky ? "High sky" : "Walls", c: $m.settings.arena.wall); Swatch(label: m.settings.arena.style.isSky ? "Horizon" : "Pattern", c: $m.settings.arena.line); Swatch(label: "Floor", c: $m.settings.arena.floor); Swatch(label: "Accent", c: $m.settings.arena.accent) }
        Group2(title: "Detail") {
            Slide(label: "Brightness", v: $m.settings.arena.brightness.d, range: 0.3...2) { "\(Int($0 * 100))%" }
            Slide(label: "Pattern size", v: $m.settings.arena.scale.d, range: 0.5...8) { String(format: "%.1f m", $0) }; Slide(label: "Line width", v: $m.settings.arena.lineWidth.d, range: 0.01...0.3) { "\(Int($0 * 100)) cm" }
            Slide(label: "Fog", v: $m.settings.arena.fog.d, range: 0...1) { "\(Int($0 * 100))%" }; if !m.settings.arena.style.isSky { Slide(label: "Corner shading", v: $m.settings.arena.shading.d, range: 0...1) { "\(Int($0 * 100))%" } }
        }
    }
    /// Choosing a sky from a room (or the reverse) also brings colours that suit it.
    private var style: Binding<ArenaStyle> {
        Binding(get: { m.settings.arena.style }, set: { n in
            var a = m.settings.arena; let was = a.style; a.style = n
            if n.isSky || was.isSky, !n.needsImage {
                if n == .dusk { a.wall = RGB(0x2B3560); a.line = RGB(0x8A4B6B); a.floor = RGB(0x2A2433); a.accent = RGB(0xFFA15C) }
                else { var b = ArenaLook(); for p in Preset.all { var t = TargetLook(), x = ArenaLook(), c = Crosshair(); p.apply(&t, &x, &c); if x.style == n { b = x; break } }; a.wall = b.wall; a.line = b.line; a.floor = b.floor; a.accent = b.accent }
            }
            m.settings.arena = a
            if n.needsImage && a.imagePath.isEmpty { chooseImage() }
        })
    }
    private func chooseImage() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.message = "Choose a background image"
        guard p.runModal() == .OK, let u = p.url else { return }
        // Keep a copy, so the arena survives the original being moved.
        let to = Store.dir.appendingPathComponent("background-\(Int(Date().timeIntervalSince1970)).\(u.pathExtension)")
        do { try FileManager.default.copyItem(at: u, to: to); m.settings.arena.imagePath = to.path } catch { m.settings.arena.imagePath = u.path }
    }
    @ViewBuilder private var cross: some View {
        Group2(title: "Style") { Chips(items: CrossStyle.allCases.map { ($0, $0.label) }, sel: $m.settings.cross.style); Swatch(label: "Colour", c: $m.settings.cross.color) }
        Group2(title: "Shape") {
            Slide(label: "Size", v: $m.settings.cross.size.d, range: 0...30, step: 1) { "\(Int($0)) px" }; Slide(label: "Gap", v: $m.settings.cross.gap.d, range: 0...20, step: 1) { "\(Int($0)) px" }
            Slide(label: "Thickness", v: $m.settings.cross.thickness.d, range: 1...8, step: 1) { "\(Int($0)) px" }; Slide(label: "Outline", v: $m.settings.cross.outline.d, range: 0...3, step: 0.5) { $0 == 0 ? "Off" : String(format: "%.1f px", $0) }
            Slide(label: "Opacity", v: $m.settings.cross.opacity.d, range: 0.1...1) { "\(Int($0 * 100))%" }; Flip(label: "Centre dot", on: $m.settings.cross.dot); Flip(label: "Hit marker", on: $m.settings.cross.hitmarker)
        }
    }
}

// MARK: settings
struct SettingsPage: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ScrollView { HStack(alignment: .top, spacing: S(20)) {
            VStack(spacing: S(20)) {
                Group2(title: "Sensitivity") {
                    SensitivityControls()
                    Slide(label: "Field of view, horizontal at 16:9", v: $m.settings.aim.fov, range: 60...130, step: 1) { "\(Int($0))°" }
                    Flip(label: "Invert vertical look", on: $m.settings.aim.invertY)
                    Flip(label: "Fire automatically in tracking scenarios", on: $m.settings.aim.autoFire, note: "Tracks without holding the button. Handy on a trackpad.")
                    HStack { VStack(alignment: .leading, spacing: S(2)) { Text("Extra fire key").font(.ui(13)); Text("Shoot from the keyboard as well as the mouse.").font(.ui(11.5)).foregroundStyle(Color.faint) }; Spacer(); if m.settings.aim.fireKey >= 0 { Button("Clear") { m.settings.aim.fireKey = -1 }.buttonStyle(Press(kind: .quiet)) }; Button(m.bindingFire ? "Press a key" : (m.settings.aim.fireKey < 0 ? "Set key" : "Key \(keyName(m.settings.aim.fireKey))")) { m.bindingFire = true }.buttonStyle(Press()) }
                }.panel()
                Group2(title: "Mouse input") {
                    Seg(items: InputSource.allCases.map { ($0, $0.label) }, sel: $m.settings.input)
                    Text(["raw": "Unaccelerated counts straight from the mouse, bypassing the macOS pointer.", "hid": "Reads the mouse driver directly, with hardware timestamps. Needs Input Monitoring permission.", "system": "Uses the macOS pointer, including acceleration. Your cm/360° will not be accurate."][m.settings.input.rawValue]!).font(.ui(12.5)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    if m.settings.input == .hid { Text(m.hidStatus).font(.ui(12.5)).foregroundStyle(Color.accent).fixedSize(horizontal: false, vertical: true) }
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                        VStack(alignment: .leading, spacing: S(6)) {
                            meter("Raw report rate", m.input.rawMeter.hz); meter("macOS pointer rate", m.input.sysMeter.hz); if m.settings.input == .hid { meter("Direct HID rate", m.input.hidHz) }
                            Text(m.input.pointerNames.joined(separator: ", ")).font(.ui(12)).foregroundStyle(Color.faint)
                        }
                    }
                    Text("Move the mouse in quick circles to measure it.").font(.ui(12)).foregroundStyle(Color.faint)
                }.panel()
            }
            VStack(spacing: S(20)) {
                Group2(title: "Display and frame rate") {
                    Seg(items: FrameMode.allCases.map { ($0, $0.label) }, sel: $m.settings.video.mode)
                    Text(["auto": "Runs at 2.5 times your refresh rate. In tests on an M4 MacBook Air, this gave the lowest consistent delay, because running faster makes frames queue for the display.", "uncapped": "Draws as fast as the display accepts frames. Highest average, less even, more heat.", "capped": "Draws at a fixed rate you choose.", "vsync": "No tearing. Input is read as late as possible, but it still adds about one refresh of delay."][m.settings.video.mode.rawValue]!).font(.ui(12.5)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    if m.settings.video.mode == .capped { Slide(label: "Frame cap", v: $m.settings.video.cap.d, range: 60...1000, step: 10) { "\(Int($0)) fps" } }
                    Text("Edge smoothing").font(.ui(13)).foregroundStyle(Color.dim); Seg(items: [(1, "Off"), (2, "2x"), (4, "4x")], sel: $m.settings.video.msaa)
                    Slide(label: "Render resolution", v: $m.settings.video.renderScale.d, range: 0.5...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }
                    Text("Play on").font(.ui(13)).foregroundStyle(Color.dim); Chips(items: [("auto", "Fastest display")] + NSScreen.screens.map { ($0.localizedName, $0.localizedName) }, sel: $m.settings.video.display, min: 150)
                    Text("Window").font(.ui(13)).foregroundStyle(Color.dim); Seg(items: [(true, "Full screen"), (false, "Window")], sel: $m.settings.video.fullscreen)
                    Text("Fovea stays in this mode until you change it here or press Control Command F. In a window, macOS adds about 10 ms of delay.").font(.ui(11.5)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
                    Flip(label: "Slow down when hot", on: $m.settings.video.thermalGuard, note: "Limits frames only when macOS reports serious heat.")
                }.panel()
                Group2(title: "During a run") { Flip(label: "Timer", on: $m.settings.hud.timer); Flip(label: "Score", on: $m.settings.hud.score); Flip(label: "Accuracy", on: $m.settings.hud.accuracy); Flip(label: "Frame rate and input delay", on: $m.settings.hud.perf); Slide(label: "Text size", v: $m.settings.hud.scale.d, range: 0.7...2) { "\(Int($0 * 100))%" }; Slide(label: "Countdown", v: $m.settings.hud.countdown.d, range: 0...5, step: 1) { $0 == 0 ? "None" : "\(Int($0)) s" } }.panel()
            }
            VStack(spacing: S(20)) {
                Group2(title: "Sound") {
                    Slide(label: "Volume", v: $m.settings.sound.volume.d, range: 0...1) { "\(Int($0 * 100))%" }
                    Text("Hit").font(.ui(13)).foregroundStyle(Color.dim); Chips(items: HitSound.allCases.map { ($0, $0.label) }, sel: Binding(get: { m.settings.sound.hit }, set: { m.settings.sound.hit = $0; m.audio.play(.hit) }), min: 74)
                    Text("Kill").font(.ui(13)).foregroundStyle(Color.dim); Chips(items: HitSound.allCases.map { ($0, $0.label) }, sel: Binding(get: { m.settings.sound.kill }, set: { m.settings.sound.kill = $0; m.audio.play(.kill) }), min: 74)
                    Flip(label: "Pitch rises with your streak", on: $m.settings.sound.streakPitch); Flip(label: "Ticks while tracking on target", on: $m.settings.sound.tracking); Flip(label: "Miss and escape sounds", on: $m.settings.sound.miss); Flip(label: "Pan sounds to the target's side", on: $m.settings.sound.spatial)
                }.panel()
                Group2(title: "Keys") { ForEach([("Esc", "Pause"), ("R", "Restart"), ("Return", "Play or continue"), ("W A S D", "Move in strafe scenarios"), ("Control Command F", "Toggle full screen")], id: \.0) { k in HStack { Text(k.0).font(.ui(13, .semibold)); Spacer(); Text(k.1).font(.ui(13)).foregroundStyle(Color.dim) } } }.panel()
            }
        }.padding(S(32)) }
    }
    private func meter(_ a: String, _ hz: Double) -> some View { HStack { Text(a).font(.ui(13)).foregroundStyle(Color.dim); Spacer(); Text(hz > 0 ? "\(Int(hz.rounded())) Hz" : "Waiting for movement").font(.num(13, .medium)) } }
    private func keyName(_ c: Int) -> String { [49: "Space", 0: "A", 1: "S", 2: "D", 3: "F", 5: "G", 14: "E", 12: "Q", 13: "W", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 48: "Tab", 36: "Return"][c] ?? "\(c)" }
}
