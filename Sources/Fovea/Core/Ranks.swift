import Foundation

enum Ranks {
    static let names = ["Blur", "Haze", "Focus", "Sharp", "Keen", "Fovea"]
    static let colors: [RGB] = [RGB(0x7B8089), RGB(0x9FB0C3), RGB(0x6FC3A7), RGB(0xE8C15A), RGB(0xFF8A4C), RGB(0xFF5A36)]
    static func thresholds(_ id: String, _ tier: Int) -> [Int]? { Pars.table["\(id)#\(tier)"] }
    /// 0...5
    static func rank(_ id: String, _ tier: Int, _ score: Double) -> Int? {
        thresholds(id, tier).map { t in t.filter { score >= Double($0) }.count }
    }
    /// Continuous 0...5, for progress bars.
    static func progress(_ id: String, _ tier: Int, _ score: Double) -> Double? {
        guard let t = thresholds(id, tier) else { return nil }
        var lo = 0.0
        for (i, x) in t.enumerated() { if score < Double(x) { return Double(i) + (score - lo) / max(Double(x) - lo, 1) }; lo = Double(x) }
        return 5
    }
}
