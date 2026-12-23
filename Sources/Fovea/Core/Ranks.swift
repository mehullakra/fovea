import Foundation

/// The twelve benchmark ranks, four for each difficulty. Index 0 means not ranked yet.
enum Rank {
    static let names = ["Unranked", "Iron", "Bronze", "Silver", "Gold", "Platinum", "Emerald", "Diamond", "Master", "Grandmaster", "Zenith", "Lumen", "Fovea"]
    static let colors: [RGB] = [RGB(0x6B6F76), RGB(0x9298A2), RGB(0xCB8552), RGB(0xC6D0DC), RGB(0xE9C25A), RGB(0x56D3C2), RGB(0x55CF7C), RGB(0x7FC2FF), RGB(0xC48BFF),
                                RGB(0xFF6F91), RGB(0xFFD54A), RGB(0xF6F2E6), RGB(0xFF5A36)]
    static let top = 12
    /// Energy at which each rank starts.
    static func energy(_ r: Int) -> Double { Double(r * 100) }
    static func at(_ energy: Int) -> Int { min(max(energy / 100, 0), top) }
    /// Scores needed for the four ranks of one benchmark scenario.
    static func thresholds(_ id: String, _ d: Int) -> [Int]? { Pars.bench["\(id)#\(d)"] }
}

/// Zero to five stars for every other scenario, compared with simulated players.
enum Stars {
    static func thresholds(_ id: String, _ tier: Int) -> [Int]? { Pars.table["\(id)#\(tier)"] }
    static func of(_ id: String, _ tier: Int, _ score: Double) -> Int? { thresholds(id, tier).map { t in t.filter { score >= Double($0) }.count } }
}

/// Turns benchmark scores into energy, 100 per rank, and energy into ranks.
/// Your best scenario counts for each skill, and the nine skills are combined with a
/// harmonic mean, so one weak skill holds the total down.
struct Standing: Equatable {
    struct Skill: Equatable { var energy = 0, raw = 0, best = "" }
    struct Tier: Equatable {
        var skills: [AimType: Skill] = [:]
        var energy = 0
        var rank = 0                     // 0, or one of this difficulty's four ranks
        var complete = 0                 // the rank every scenario has reached
        var played = 0                   // scenarios with a score
        var measured: Int { skills.values.filter { $0.raw > 0 }.count }
    }
    var tiers = [Tier(), Tier(), Tier()]
    /// The highest rank held on any difficulty.
    var rank: Int { tiers.map(\.rank).max() ?? 0 }
    var energy: Int { tiers.map(\.energy).max() ?? 0 }
    var complete: Int { min(tiers.map(\.complete).max() ?? 0, rank) }
    /// Best energy in one skill across difficulties. Zero if it was never measured.
    func skill(_ t: AimType) -> Int { tiers.compactMap { $0.skills[t]?.energy }.max() ?? 0 }
    var measured: Int { AimType.skills.filter { skill($0) > 0 }.count }

    /// Straight lines between thresholds. Below the first rank a "ghost" rank stands in for the
    /// previous difficulty, so a low score there still earns something, but not for free.
    static func scenarioEnergy(_ score: Double, _ th: [Int], _ d: Int) -> Double {
        guard score > 0, th.count > 1 else { return 0 }
        let t = th.map(Double.init), base = Double(d * 400)
        var xs = [0.0], es = [0.0]
        if d > 0 { let g = t[0] - (t[1] - t[0]); if g > 0 { xs.append(g); es.append(base) } }
        for (i, x) in t.enumerated() { xs.append(x); es.append(base + Double(i + 1) * 100) }
        guard let k = xs.lastIndex(where: { $0 <= score }) else { return 0 }
        if k == xs.count - 1 { return es[k] + (score - xs[k]) / (xs[k] - xs[k - 1]) * (es[k] - es[k - 1]) }
        return es[k] + (score - xs[k]) / (xs[k + 1] - xs[k]) * (es[k + 1] - es[k])
    }
    static func harmonic(_ v: [Int]) -> Int { v.isEmpty || v.contains { $0 <= 0 } ? 0 : Int(Double(v.count) / v.reduce(0) { $0 + 1 / Double($1) }) }

    /// `best` returns the best score for a scenario at a difficulty.
    init(_ best: (String, Int) -> Double?) {
        for d in 0..<3 {
            var t = Tier(), low = 4, cap = d < 2 ? d * 400 + 499 : 1200
            for s in AimType.skills {
                var k = Skill()
                for b in Benchmark.of(s) {
                    guard let th = Rank.thresholds(b.id, d), let v = best(b.id, d) else { low = 0; continue }
                    t.played += 1; low = min(low, th.filter { v >= Double($0) }.count)
                    let e = Int(Self.scenarioEnergy(v, th, d) + 1e-6); if e > k.raw { k.raw = e; k.best = b.id }
                }
                k.energy = min(k.raw, cap); t.skills[s] = k
            }
            t.energy = Self.harmonic(AimType.skills.map { t.skills[$0]!.energy })
            if t.energy >= 1200 { t.energy = Self.harmonic(AimType.skills.map { t.skills[$0]!.raw }) }   // the last rank has no ceiling
            t.rank = t.energy >= d * 400 + 100 ? min(Rank.at(t.energy), d * 400 / 100 + 4) : 0
            t.complete = low > 0 ? min(d * 4 + low, max(t.rank, 0)) : 0
            tiers[d] = t; cap = 0
        }
    }
    init() {}

    /// The training level that fits an energy.
    static func level(_ e: Int) -> Int { e < 200 ? 0 : (e < 400 ? 1 : (e < 600 ? 2 : (e < 800 ? 3 : (e < 1000 ? 4 : 5)))) }
    /// The level for a set of skills: their average where measured, otherwise the overall standing.
    func level(for t: [AimType]) -> Int {
        let v = t.map(skill).filter { $0 > 0 }
        return Self.level(v.isEmpty ? energy : v.reduce(0, +) / v.count)
    }
    /// Which difficulty to show and play by default.
    var difficulty: Int { energy >= 800 ? 2 : (energy >= 400 ? 1 : 0) }
}
