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
}

final class History {
    private(set) var runs: [RunResult] = []
    private var best: [String: Double] = [:]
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
        best[k] = max(best[k] ?? 0, r.score)
    }
    static func key(_ s: String, _ t: Int) -> String { "\(s)#\(t)" }
    func best(_ s: String, _ t: Int) -> Double? { best[History.key(s, t)] }
    func runs(_ s: String, _ t: Int) -> [RunResult] { runs.filter { $0.scenario == s && $0.tier == t } }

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
