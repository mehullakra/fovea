import SwiftUI

struct HomePage: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ScrollView { VStack(spacing: S(20)) {
            HStack(alignment: .top, spacing: S(20)) { rankCard; TodayCard().frame(width: S(540)) }.fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: S(20)) { Balance().panel(24); nextUp.frame(width: S(540)) }.fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: S(20)) { Activity().panel(24); latest.frame(width: S(540)) }.fixedSize(horizontal: false, vertical: true)
        }.padding(S(32)) }
    }

    private var rankCard: some View {
        let s = m.standing
        return VStack(alignment: .leading, spacing: S(22)) {
            HStack(alignment: .center, spacing: S(26)) {
                Badge(rank: s.rank, size: 112)
                VStack(alignment: .leading, spacing: S(5)) {
                    Text("Overall rank").font(.ui(13.5)).foregroundStyle(Color.dim)
                    Text(Rank.names[s.rank]).font(.title(40)).foregroundStyle(s.rank == 0 ? Color.text : .rank(s.rank))
                    if s.rank > 0 { Text("\(s.energy) energy" + (s.rank < Rank.top ? ", \((s.rank + 1) * 100 - s.energy) to \(Rank.names[s.rank + 1])" : "")).font(.num(15, .medium)); Text(s.complete > 0 ? "Complete \(Rank.names[s.complete]): every scenario has reached it" : "Not complete at any rank yet").font(.ui(12.5)).foregroundStyle(Color.faint) }
                    else { Text(s.measured == 0 ? "Play one scenario for each of the nine skills to find your rank. It takes about 10 minutes." : "\(s.measured) of 9 skills measured. You get a rank once all nine have a score.").font(.ui(14)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }
            EnergyBar(energy: s.energy)
            Spacer(minLength: 0)
            HStack(spacing: S(12)) {
                if s.rank == 0 { Button(s.measured == 0 ? "Find my rank" : "Continue placement") { m.start(placement) }.buttonStyle(Press(kind: .primary, big: true)) }
                Button("Open benchmark") { m.benchTier = s.difficulty; m.page = .benchmark }.buttonStyle(Press(kind: s.rank == 0 ? .normal : .primary, big: true))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel(28)
    }
    /// Only the skills that still need a score.
    private var placement: Playlist {
        var p = Program.placement(0)
        p.sections = p.sections.compactMap { s in var s = s; s.items = s.items.filter { i in m.standing.skill(Catalog.byId[i.id]!.type) == 0 }; return s.items.isEmpty ? nil : s }
        if p.items.isEmpty { p = Program.placement(0) }
        return p
    }

    private var nextUp: some View {
        let d = m.benchTier, near = Benchmark.all.compactMap { b -> (Scenario, Double, Int, Int, Double)? in
            guard let v = m.history.best(b.id, d), let th = Rank.thresholds(b.id, d), let i = th.firstIndex(where: { v < Double($0) }) else { return nil }
            let lo = i > 0 ? Double(th[i - 1]) : 0; return (b, v, th[i], d * 4 + i + 1, (v - lo) / max(Double(th[i]) - lo, 1))
        }.sorted { $0.4 > $1.4 }.prefix(4)
        let weak = AimType.skills.filter { m.standing.skill($0) > 0 }.min { m.standing.skill($0) < m.standing.skill($1) }
        return VStack(alignment: .leading, spacing: S(14)) {
            Text("Closest rank-ups").font(.ui(17, .semibold))
            if near.isEmpty { Text("Once you have benchmark scores, the ranks you are about to reach show up here.").font(.ui(13.5)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }
            ForEach(Array(near), id: \.0.id) { n in
                HStack(spacing: S(14)) {
                    VStack(alignment: .leading, spacing: S(5)) {
                        HStack { Text(n.0.name).font(.ui(14, .semibold)); TypeTag(type: n.0.type); Spacer(); Text("\(fmt(Double(n.2) - n.1)) to \(Rank.names[n.3])").font(.num(12.5, .medium)).foregroundStyle(Color.rank(n.3)) }
                        Meter(v: n.4, color: .rank(n.3), height: 5)
                    }
                    Button { m.playOne(n.0.id, d) } label: { Image(systemName: "play.fill").font(.ui(11)) }.buttonStyle(Press()).help("Play \(n.0.name)")
                }
            }
            Spacer(minLength: 0)
            if let w = weak { Rectangle().fill(Color.line).frame(height: 1); HStack { VStack(alignment: .leading, spacing: S(3)) { Text("Weakest skill").font(.ui(12.5)).foregroundStyle(Color.faint); Text("\(w.label), \(m.standing.skill(w)) energy").font(.ui(14, .semibold)) }; Spacer(); Button("Train it") { m.training = .focus; m.trainingPick[.focus] = w.rawValue; m.page = .training }.buttonStyle(Press()) } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel(24)
    }

    private var latest: some View {
        let v = m.history.records.suffix(6).reversed().map { (m.history.runs[$0.run], $0.before) }
        return VStack(alignment: .leading, spacing: S(12)) {
            Text("Latest personal bests").font(.ui(17, .semibold))
            if v.isEmpty { Text("Nothing yet. Your first run is always a best.").font(.ui(13.5)).foregroundStyle(Color.dim) }
            ForEach(v, id: \.0.id) { r, b in
                HStack { VStack(alignment: .leading, spacing: S(2)) { Text(r.name).font(.ui(13.5, .medium)); Text("\(tierName(r.scenario, r.tier)), \(r.date.formatted(.relative(presentation: .named)))").font(.ui(11.5)).foregroundStyle(Color.faint) }
                    Spacer(); VStack(alignment: .trailing, spacing: S(2)) { HStack(spacing: S(6)) { if let b { Text("+\(fmt(r.score - b))").font(.num(12, .medium)).foregroundStyle(Color.good) }; Text(fmt(r.score)).font(.num(13.5)) }; ScoreTag(id: r.scenario, tier: r.tier, score: r.score) } }
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel(24)
    }
}
/// The name of a difficulty, which depends on the kind of scenario.
func tierName(_ id: String, _ t: Int) -> String { let n = Catalog.byId[id]?.tiers ?? Tier.names; return n[max(0, min(n.count - 1, t))] }

/// The nine skills as bars, on the same energy scale as the ranks.
struct Balance: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: S(18)) {
            HStack { Text("Aim balance").font(.ui(17, .semibold)); Spacer(); Text("Energy per skill, from your best benchmark scenario in each").font(.ui(12.5)).foregroundStyle(Color.faint) }
            HStack(alignment: .top, spacing: S(32)) { ForEach(AimGroup.allCases) { g in
                VStack(alignment: .leading, spacing: S(16)) {
                    Text(g.label).font(.ui(14, .semibold)).foregroundStyle(g.color)
                    ForEach(g.types) { t in
                        let e = m.standing.skill(t)
                        VStack(alignment: .leading, spacing: S(6)) {
                            HStack { Text(t.short).font(.ui(13.5)); Spacer(); if e > 0 { Text(Rank.names[Rank.at(e)]).font(.ui(12, .medium)).foregroundStyle(Color.rank(Rank.at(e))); Text("\(e)").font(.num(13.5)) } else { Text("Not measured").font(.ui(12)).foregroundStyle(Color.faint) } }
                            Meter(v: Double(e) / 1200, color: t.color, height: 7)
                        }
                    }
                }.frame(maxWidth: .infinity)
            } }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Twelve weeks of training days.
struct Activity: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let runs = m.history.runs, by = Dictionary(grouping: runs) { TrainingLog.day($0.date) }.mapValues(\.count)
        let start = TrainingLog.weekStart(), week = runs.filter { $0.date >= start }
        VStack(alignment: .leading, spacing: S(18)) {
            HStack(alignment: .firstTextBaseline) { Text("Activity").font(.ui(17, .semibold)); Spacer(); Text("Last 16 weeks").font(.ui(12.5)).foregroundStyle(Color.faint) }
            HStack(alignment: .top, spacing: S(36)) {
                HStack(spacing: S(4)) { ForEach((0..<16).reversed(), id: \.self) { w in VStack(spacing: S(4)) { ForEach(0..<7, id: \.self) { d in
                    let day = start.addingTimeInterval(Double(d - w * 7) * 86400 + 43200), n = by[TrainingLog.day(day)] ?? 0
                    RoundedRectangle(cornerRadius: S(3)).fill(n == 0 ? Color.raised : Color.accent.opacity(n < 8 ? 0.35 : (n < 25 ? 0.65 : 1))).frame(width: S(17), height: S(17)).opacity(day > Date().addingTimeInterval(43200) ? 0.35 : 1).help(n == 0 ? "No runs" : "\(n) runs on \(day.formatted(date: .abbreviated, time: .omitted))")
                } } } }
                VStack(alignment: .leading, spacing: S(14)) {
                    stat("\(m.history.streak) \(m.history.streak == 1 ? "day" : "days")", "Current streak"); stat("\(week.count)", "Runs this week"); stat("\(Int(week.reduce(0) { $0 + $1.duration } / 60)) min", "Time this week")
                }
                Spacer(minLength: 0)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func stat(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: S(2)) { Text(a).font(.num(20)); Text(b).font(.ui(12)).foregroundStyle(Color.faint) } }
}

struct TodayCard: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let d = TrainingLog.weekday(), week = m.log.week()
        VStack(alignment: .leading, spacing: S(16)) {
            HStack { Text(Program.weekdays[d]).font(.ui(13.5)).foregroundStyle(Color.dim); Spacer()
                HStack(spacing: S(6)) { ForEach(0..<7, id: \.self) { i in
                    ZStack { Circle().fill(week.contains(i) ? Color.accent : Color.raised); if i == d { Circle().stroke(Color.text, lineWidth: S(1.5)) }; Text(String(Program.weekdays[i].prefix(1))).font(.ui(10.5, .semibold)).foregroundStyle(week.contains(i) ? Color.ink : Color.dim) }.frame(width: S(24), height: S(24)).help(i < 6 ? "\(Program.weekdays[i]): \(Program.days[i].name)" + (week.contains(i) ? ", done" : "") : "Sunday: open day")
                } }
            }
            if d < 6 {
                let day = Program.days[d], lv = m.level("daily.\(day.id)", day.types), p = Program.daily(d, lv, m.log.length), left = m.log.left(p), started = left < p.runs
                VStack(alignment: .leading, spacing: S(5)) { Text(day.name).font(.title(30)); Text(p.blurb).font(.ui(14)).foregroundStyle(Color.dim) }
                Meter(v: Double(p.runs - left) / Double(max(p.runs, 1)))
                Text(left == 0 ? "Done for today. \(p.runs) runs." : "\(p.runs - left) of \(p.runs) runs, about \(Playlist.minutes(left)) min \(started ? "left" : "")").font(.num(13, .regular)).foregroundStyle(Color.dim)
                HStack { Text("\(Level.names[lv]) level").font(.ui(13)).foregroundStyle(Color.dim); Spacer(); Seg(items: Program.Length.allCases.map { ($0, $0.label) }, sel: $m.log.length).frame(width: S(230)) }
                Spacer(minLength: 0)
                HStack(spacing: S(12)) { if left > 0 { Button(started ? "Continue" : "Start training") { m.start(p) }.buttonStyle(Press(kind: .primary, big: true)) }; Button("See the session") { m.training = .daily; m.trainingPick[.daily] = day.id; m.page = .training }.buttonStyle(Press(big: true)) }
            } else {
                let weak = AimType.skills.min { m.standing.skill($0) < m.standing.skill($1) }!
                VStack(alignment: .leading, spacing: S(5)) { Text("Open day").font(.title(30)); Text("Push for a rank-up, repeat a day that felt hard, or rest. Skills settle while you sleep.").font(.ui(14)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 0)
                HStack(spacing: S(12)) { Button("Focus on \(weak.label.lowercased())") { m.training = .focus; m.trainingPick[.focus] = weak.rawValue; m.page = .training }.buttonStyle(Press(kind: .primary, big: true)); Button("Pick a day") { m.training = .daily; m.page = .training }.buttonStyle(Press(big: true)) }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel(28)
    }
}

// MARK: benchmark
struct BenchmarkPage: View {
    @EnvironmentObject var m: AppModel
    @Local private var pick = "b.flutter"
    var body: some View {
        let d = m.benchTier, t = m.standing.tiers[d]
        HStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: S(18)) {
                HStack(alignment: .center, spacing: S(18)) {
                    Badge(rank: t.rank, size: 58)
                    VStack(alignment: .leading, spacing: S(3)) {
                        Text(t.rank > 0 ? Rank.names[t.rank] : (t.measured == 9 ? "Below \(Rank.names[d * 4 + 1])" : "\(Benchmark.difficulties[d]) benchmark")).font(.title(26)).foregroundStyle(t.rank > 0 ? Color.rank(t.rank) : .text)
                        Text(t.measured < 9 ? "\(t.measured) of 9 skills measured. A score in each skill gives you a rank." : "\(t.energy) energy. " + (t.complete > 0 ? "Complete \(Rank.names[t.complete])." : "\(t.played) of 21 scenarios played.")).font(.ui(13.5)).foregroundStyle(Color.dim)
                    }
                    Spacer()
                    Seg(items: Benchmark.difficulties.enumerated().map { ($0.offset, $0.element) }, sel: $m.benchTier).frame(width: S(300))
                    if t.played > 0 && t.played < 21 { Button("Play the \(21 - t.played) left") { m.start(Program.benchmark(d) { m.history.best($0, d) == nil }) }.buttonStyle(Press(kind: .primary)) }
                    Button("Play all 21") { let p = Program.benchmark(d); m.log.reset(p); m.start(p) }.buttonStyle(Press(kind: t.played == 0 ? .primary : .normal))
                }
                table(d, t)
                Text("Your best scenario counts for each skill, and all nine skills are combined into energy, so one weak skill holds the total down. Every 100 energy is a rank. Rank scores are estimates from simulated players, not from other people.").font(.ui(12)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
            }.padding(S(28)) }
            Rectangle().fill(Color.line).frame(width: 1)
            Detail(s: Catalog.byId[pick] ?? Benchmark.all[0], tier: d).frame(width: S(370))
        }
    }
    private let wS: CGFloat = 112, wName: CGFloat = 128, wBest: CGFloat = 78, wE: CGFloat = 74
    private func table(_ d: Int, _ t: Standing.Tier) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: S(6)) {
                Color.clear.frame(width: S(4 + 10 + wS)); head("Scenario", wName, .leading); head("Your best", wBest, .trailing)
                ForEach(1...4, id: \.self) { i in HStack(spacing: S(7)) { Badge(rank: d * 4 + i, size: 17); Text(Rank.names[d * 4 + i]).font(.ui(12.5, .semibold)).foregroundStyle(Color.rank(d * 4 + i)).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity) }
                head("Energy", wE, .center)
            }.padding(.bottom, S(8))
            ForEach(AimType.skills) { k in
                let sk = t.skills[k] ?? .init(), first = k.group.types.first == k
                HStack(spacing: S(6)) {
                    HStack(spacing: S(10)) { RoundedRectangle(cornerRadius: S(2)).fill(k.color).frame(width: S(4)); VStack(alignment: .leading, spacing: S(1)) { Text(k.short).font(.ui(13.5, .semibold)); Text(k.group.label).font(.ui(11)).foregroundStyle(Color.faint) }.frame(width: S(wS), alignment: .leading) }
                    VStack(spacing: S(3)) { ForEach(Benchmark.of(k)) { b in row(b, d, sk.best == b.id) } }
                    VStack(spacing: S(2)) { Text(sk.energy > 0 ? "\(sk.energy)" : "0").font(.num(15)).foregroundStyle(sk.energy > 0 ? Color.text : .faint); if sk.energy >= d * 400 + 100 { Text(Rank.names[Rank.at(sk.energy)]).font(.ui(10.5, .medium)).foregroundStyle(Color.rank(Rank.at(sk.energy))).lineLimit(1).minimumScaleFactor(0.7) } }.frame(width: S(wE)).frame(maxHeight: .infinity).background(RoundedRectangle(cornerRadius: S(6)).fill(Color.raised.opacity(0.6)))
                }.fixedSize(horizontal: false, vertical: true).padding(.top, S(first ? 9 : 4)).padding(.bottom, S(4)).overlay(alignment: .top) { if first { Rectangle().fill(Color.line).frame(height: 1) } }
            }
        }.panel(18)
    }
    private func head(_ s: String, _ w: CGFloat, _ a: Alignment) -> some View { Text(s).font(.ui(12)).foregroundStyle(Color.faint).frame(width: S(w), alignment: a) }
    private func row(_ b: Scenario, _ d: Int, _ counts: Bool) -> some View {
        let th = Rank.thresholds(b.id, d) ?? [1, 2, 3, 4], v = m.history.best(b.id, d)
        return Button { pick = b.id } label: {
            HStack(spacing: S(6)) {
                Text(b.name).font(.ui(13.5, pick == b.id ? .semibold : .regular)).foregroundStyle(pick == b.id ? Color.accent : .text).frame(width: S(wName), alignment: .leading)
                Text(v.map(fmt) ?? "None").font(.num(13, v == nil ? .regular : .semibold)).foregroundStyle(v == nil ? Color.faint : .text).frame(width: S(wBest), alignment: .trailing)
                ForEach(0..<4, id: \.self) { i in
                    let lo = i > 0 ? Double(th[i - 1]) : 0, f = min(max(((v ?? 0) - lo) / max(Double(th[i]) - lo, 1), 0), 1), c = Color.rank(d * 4 + i + 1)
                    ZStack { GeometryReader { g in Rectangle().fill(Color.raised); Rectangle().fill(c.opacity(f >= 1 ? 0.34 : 0.2)).frame(width: g.size.width * f) }; Text(fmt(Double(th[i]))).font(.num(12.5, f >= 1 ? .semibold : .regular)).foregroundStyle(f >= 1 ? c : .dim) }.frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: S(5)))
                }
            }.frame(height: S(29)).contentShape(Rectangle())
        }.buttonStyle(.plain).simultaneousGesture(TapGesture(count: 2).onEnded { m.playOne(b.id, d) }).help(counts ? "This score counts toward your energy. Double-click to play." : "Double-click to play")
            .accessibilityLabel("\(b.name), best \(v.map(fmt) ?? "none")")
    }
}
