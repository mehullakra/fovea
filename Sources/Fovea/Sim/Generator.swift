import Foundation

/// Builds new scenarios inside the limits that make each aim type work.
enum Generator {
    static func make(_ type: AimType, tier: Int, seed: UInt64) -> ScenarioSpec {
        var g = RNG(seed)
        // Start from a real scenario of that type, then vary what defines it.
        let pool = Catalog.of(type).filter { !["greenlight", "crossing", "stopandpop", "aboutface"].contains($0.id) }
        var s = pool[Int(g.next() % UInt64(pool.count))].spec(tier)
        func j(_ v: Float, _ a: Float) -> Float { v * g.r(1 - a, 1 + a) }
        s.size = j(s.size, 0.22)
        s.speed = j(s.speed, 0.25)
        s.speedVar = min(max(s.speedVar + g.r(-0.1, 0.25), 0), 0.6)
        s.turnLo = j(s.turnLo, 0.25); s.turnHi = max(j(s.turnHi, 0.25), s.turnLo + 0.1)
        s.yaw = s.motion == .orbit ? 180 : min(j(s.yaw, 0.3), 80)
        if s.body == .ball && s.spawn != .grid { s.pitchLo = max(j(s.pitchLo, 0.3), -30); s.pitchHi = min(max(j(s.pitchHi, 0.3), s.pitchLo + 12), 56) }
        if s.count > 1 && !s.wave { s.count = max(2, min(12, s.count + Int(g.r(-1.5, 2.5)))) }
        if s.spawn == .grid { s.cols = 3 + Int(g.next() % 5); s.rows = 2 + Int(g.next() % 4); s.count = min(s.count, 5) }
        if s.hp > 0 && s.fire == .beam { s.hp = j(s.hp, 0.35) }
        if s.life > 0 { s.life = j(s.life, 0.15) }
        // Swap the movement for another that suits the type.
        let motions: [Motion]
        switch type {
        case .dynamic: motions = [.strafe, .wander, .hop]
        case .linear: motions = [.bounce]
        case .control: motions = [.wander, .strafe]
        case .stability: motions = [.bounce, .wander]
        case .smooth: motions = [.wander, .sine]
        case .reactive: motions = [.strafe, .dash, .blink]
        case .speedSwitch: motions = [.bounce, .still]
        case .evasive: motions = [.strafe, .wander, .dash]
        default: motions = []
        }
        if s.body == .ball, !motions.isEmpty, !s.wave, ![.toss, .fall, .orbit].contains(s.motion), g.u() < 0.6 {
            s.motion = motions[Int(g.next() % UInt64(motions.count))]
            if type == .control { s.accel = 60 + 18 * Float(tier); s.speedVar = max(s.speedVar, 0.35) } else if s.motion == .hop { s.accel = 60 + 12 * Float(tier) } else if s.motion == .dash { s.accel = 900 }
            if s.motion == .strafe || s.motion == .blink || s.motion == .wander { s.vertical = g.r(0.4, 1) }
            if s.motion != .still && s.speed < 4 { s.speed = 6 + 5 * Float(tier) }
        }
        if s.body == .pill && g.u() < 0.35 { s.jump = g.r(0.3, 1.2) }
        s.spawn = s.spawn == .near && type == .reaction ? .near : s.spawn
        let a = ["Velvet", "Copper", "Static", "Hollow", "Neon", "Paper", "Cold", "Amber", "Silent", "Loose", "Iron", "Salt", "Quick", "Faded", "Northern", "Second"]
        let b = ["Orchard", "Relay", "Harbor", "Lantern", "Circuit", "Meadow", "Signal", "Quarry", "Ladder", "Current", "Atlas", "Engine", "Sparrow", "Terrace", "Compass", "Static"]
        s.name = a[Int(g.next() % 16)] + " " + b[Int(g.next() % 16)]
        s.id = "lab-" + String(seed, radix: 36); s.type = type; s.tier = tier
        return s
    }
}
