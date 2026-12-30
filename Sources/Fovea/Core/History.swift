import Foundation

struct RunResult: Codable, Identifiable, Hashable {
    var id = UUID()
    var scenario: String          // base id, without tier
    var name: String
    var type: AimType
    var tier: Int
    var date = Date()
    var duration: Double
    var score: Double
    var kills = 0, shots = 0, hits = 0, escaped = 0
    var accuracy: Double          // 0...1
    var onTarget: Double = 0      // seconds
    var avgTTK: Double = 0        // seconds from spawn / last kill to kill
    var reaction: Double = 0      // ms, reaction scenarios only
    var bestReaction: Double = 0
    var timeline: [Float] = []    // score at each second
    var map: [Float] = []         // x,y,hit triples: aim error in target radii, x along the direction of travel
    var bias: Float = 0           // mean x of the map
    var cm360: Double = 0
    var fps: Double = 0
    var latency: Double = 0       // ms, input event to frame finished
    var custom = false
    var times: [Float] = []       // reaction time of each target, ms
    /// Long enough for the average frame rate to mean something.
    var elapsedEnough: Bool { duration >= 20 }
}

final class History {
    private(set) var runs: [RunResult] = []
    private var best: [String: Double] = [:], bestIndex: [String: Int] = [:]
    /// Personal bests in order: the position of the run, and the score it beat.
    private(set) var records: [(run: Int, before: Double?)] = []
    private var line: (stamp: Int, points: [EnergyPoint]) = (-1, [])
    private let url = Store.dir.appendingPathComponent("history.jsonl")
    private let q = DispatchQueue(label: "history", qos: .utility)

    init() {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return }
        let dec = JSONDecoder()
        for l in s.split(separator: "\n") {
            if let r = try? dec.decode(RunResult.self, from: Data(l.utf8)) { index(r) }
        }
    }
    private func index(_ r: RunResult) {
        runs.append(r)
        let k = History.key(r.scenario, r.tier)
        if r.score > (best[k] ?? 0) { records.append((runs.count - 1, best[k])); best[k] = r.score; bestIndex[k] = runs.count - 1 }
    }
    static func key(_ s: String, _ t: Int) -> String { "\(s)#\(t)" }
    func best(_ s: String, _ t: Int) -> Double? { best[History.key(s, t)] }
    func bestRun(_ s: String, _ t: Int) -> RunResult? { bestIndex[History.key(s, t)].map { runs[$0] } }
    func runs(_ s: String, _ t: Int) -> [RunResult] { runs.filter { $0.scenario == s && $0.tier == t } }

    struct EnergyPoint { var date: Date, energy: Int, rank: Int }
    /// Overall energy after every benchmark personal best.
    var energyLine: [EnergyPoint] {
        if line.stamp == records.count { return line.points }
        var b: [String: Double] = [:], out: [EnergyPoint] = []
        for r in records.map({ runs[$0.run] }) where Benchmark.isBenchmark(r.scenario) {
            b[History.key(r.scenario, r.tier)] = r.score
            let s = Standing { b[History.key($0, $1)] }
            if s.energy > 0, s.energy != out.last?.energy { out.append(EnergyPoint(date: r.date, energy: s.energy, rank: s.rank)) }
        }
        line = (records.count, out); return out
    }
    /// Days in a row with at least one run, ending today or yesterday.
    var streak: Int {
        let days = Set(runs.map { TrainingLog.day($0.date) }); var n = 0, d = Date()
        if !days.contains(TrainingLog.day(d)) { d.addTimeInterval(-86400) }
        while days.contains(TrainingLog.day(d)) { n += 1; d.addTimeInterval(-86400) }
        return n
    }

    /// Append-only, one JSON object per line: a crash can lose at most the last run.
    func add(_ r: RunResult) {
        index(r)
        guard var d = try? JSONEncoder().encode(r) else { return }
        d.append(10)
        q.async { [url] in
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(d); try? h.close()
            } else { try? d.write(to: url) }
        }
    }
    func flush() { q.sync {} }
}
