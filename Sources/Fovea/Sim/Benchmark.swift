import Foundation

/// The six training levels. Two per benchmark difficulty: one below its ranks, one inside them.
enum Level {
    static let names = ["Entry", "Novice", "Adept", "Intermediate", "Advanced", "Elite"]
    static let who = ["New to aim training, or not ranked yet, up to Bronze.", "Bronze up to Gold.", "Gold up to Emerald.", "Emerald up to Master.", "Master up to Zenith.", "Zenith and above."]
    /// Which library difficulty suits each level.
    static let library = [0, 1, 2, 2, 3, 4]
}

/// Easier or sharper versions of a benchmark scenario, each training one part of it.
enum Variation: String, CaseIterable {
    case sweep, clusters, speed, multi, few, swap, still, evasive, regen, smooth, precision, reactive, small
    var label: String {
        switch self {
        case .sweep: return "Sweep"; case .clusters: return "Clusters"; case .speed: return "Speed"; case .multi: return "Crowd"; case .few: return "Few"
        case .swap: return "Switch"; case .still: return "Still"; case .evasive: return "Evasive"; case .regen: return "Regen"; case .smooth: return "Smooth"
        case .precision: return "Precision"; case .reactive: return "Reactive"; case .small: return "Small"
        }
    }
    var blurb: String {
        switch self {
        case .sweep: return "Large targets that pop on touch. Hold the button down and never stop moving."
        case .clusters: return "Targets come in tight groups. Clear the group, then make one long flick."
        case .speed: return "Larger targets. Go faster than feels comfortable."
        case .multi: return "More targets at once, so there is always one close by."
        case .few: return "Only two targets, so every one has to count."
        case .swap: return "Hold fire and break each target, instead of clicking."
        case .still: return "The same layout with nothing moving. Work on clean paths."
        case .evasive: return "Targets dodge a little. Land properly before you leave."
        case .regen: return "Targets heal when you leave them. Finish what you start."
        case .smooth: return "Slower targets with more health. Stay on them all the way."
        case .precision: return "Slower and smaller. Keep the crosshair in the middle."
        case .reactive: return "Larger, with more turns. Catch every change."
        case .small: return "Smaller targets than the benchmark, so the real one feels easy."
        }
    }
    /// The build-up to a benchmark scenario, easiest idea first.
    static func ramp(_ t: AimType) -> [Variation] {
        switch t {
        case .flick: return [.sweep, .clusters, .speed, .small]
        case .dynamic: return [.swap, .speed, .multi, .small]
        case .linear: return [.swap, .few, .clusters, .small]
        case .speedSwitch: return [.speed, .still, .evasive, .regen, .small]
        case .evasive, .stability: return [.speed, .smooth, .small]
        default: return [.precision, .reactive, .small]
        }
    }
    func apply(_ s: inout ScenarioSpec) {
        switch self {
        case .sweep: s.fire = .beam; s.score = .sweep; s.hp = 0.015; s.size *= 1.6
        case .clusters:
            // Straight paths would carry a group apart, so they start slower.
            s.spawn = .cluster; s.count = max(s.count, 3); s.sepMax = max(s.size * 2.2, 5.5); s.speed *= 0.8
        case .speed:
            s.size *= 1.25; s.speed *= 1.1
            if s.fire == .beam { s.hp *= 0.55 }
        case .multi: s.count += 3; s.sepMin = min(s.sepMin, 4)
        case .few: s.count = 2; s.size *= 1.08
        case .swap: s.fire = .beam; s.score = .switching; s.hp = 0.18; s.size *= 1.12
        case .still: s.motion = .still; s.speed = 0
        case .evasive:
            s.motion = .strafe; s.speed = max(s.speed, 8) * 1.5; s.vertical = 0.7; s.accel = 300; s.turnLo = 0.4; s.turnHi = 1.1; s.size *= 1.12
        case .regen: s.regen = s.hp * 0.8; s.hp *= 1.25
        case .smooth: s.speed *= 0.7; s.hp *= 1.5; if s.motion == .strafe { s.turnLo *= 1.4; s.turnHi *= 1.4 }
        case .precision: s.speed *= 0.72; s.size *= 0.84; if s.motion == .strafe { s.turnLo *= 1.3; s.turnHi *= 1.3 }
        case .reactive:
            s.size *= 1.25; s.speed *= 1.12; s.turnLo *= 0.65; s.turnHi *= 0.65
            if s.motion == .wander { s.speedVar = min(s.speedVar + 0.3, 0.85) }
            if s.accel > 0 { s.accel *= 1.5 }
        case .small: s.size *= 0.8
        }
    }
}

/// The 21 benchmark scenarios: nine skills, two or three scenarios each, three difficulties.
enum Benchmark {
    static let difficulties = ["Novice", "Intermediate", "Advanced"]
    private static func p<T>(_ t: Int, _ v: T...) -> T { v[min(t, v.count - 1)] }
    private static func B(_ id: String, _ name: String, _ type: AimType, _ blurb: String, _ tip: String, _ f: @escaping (inout ScenarioSpec, Int) -> Void) -> Scenario {
        Scenario(id: "b." + id, name: name, type: type, blurb: blurb, tip: tip, tiers: difficulties) { t in
            var s = ScenarioSpec()
            switch type.group {
            case .clicking: break
            case .tracking: s.fire = .beam; s.score = .track; s.hp = 0
            case .switching: s.fire = .beam; s.score = .switching
            }
            f(&s, t); return s
        }
    }

    static let all: [Scenario] = [
        // -------------------------------------------------------- clicking
        B("flutter", "Flutter", .dynamic, "Small targets that twitch in random directions.",
          "Follow one for a heartbeat, then click. Reading it takes less time than missing it.") { s, t in
            s.count = 5; s.size = p(t, 2.9, 2.35, 1.95); s.motion = .strafe; s.vertical = 1; s.speed = p(t, 11, 15, 20); s.speedVar = 0.35; s.turnLo = p(t, 0.4, 0.34, 0.28); s.turnHi = p(t, 1.1, 0.95, 0.8); s.accel = 200; s.yaw = 25 },
        B("popper", "Popper", .dynamic, "Balls leap up from the floor and drop back down.",
          "They hang for a moment at the top. That is your window.") { s, t in
            s.count = 3; s.size = p(t, 2.9, 2.15, 1.6); s.motion = .hop; s.speed = p(t, 9, 15, 22); s.speedVar = 0.5; s.accel = p(t, 46, 64, 86); s.yaw = 27; s.pitchLo = -15; s.pitchHi = 18 },
        B("dart", "Dart", .dynamic, "Still one moment, sprinting the next.",
          "Hit them while they rest. If one bolts, let it stop again.") { s, t in
            s.count = 4; s.size = p(t, 2.9, 2.35, 1.95); s.motion = .dash; s.speed = p(t, 24, 33, 44); s.turnLo = p(t, 0.3, 0.25, 0.2); s.turnHi = p(t, 0.95, 0.8, 0.68); s.accel = 700; s.yaw = 30 },
        B("quartet", "Quartet", .flick, "A handful of small targets on one wall.",
          "Short, straight flicks. Your wrist can do all of this.") { s, t in
            s.count = p(t, 4, 3, 2); s.size = p(t, 2.5, 2.1, 1.75); s.yaw = 17; s.pitchLo = -10; s.pitchHi = 12; s.sepMin = 4 },
        B("broadside", "Broadside", .flick, "Five targets across a very wide wall.",
          "Take the nearest target every time and cross the wall once, not five times.") { s, t in
            s.count = 5; s.size = p(t, 3.5, 2.85, 2.3); s.yaw = 42; s.pitchLo = -12; s.pitchHi = 16; s.sepMin = 8 },
        B("freight", "Freight", .linear, "Targets gliding in straight lines, wall to wall.",
          "Lead the target, wait for it, click.") { s, t in
            s.count = 4; s.size = p(t, 2.8, 2.15, 1.65); s.motion = .bounce; s.vertical = 1; s.speed = p(t, 14, 21, 29); s.speedVar = 0.2; s.yaw = 27 },
        B("lanterns", "Lanterns", .linear, "Small heads drifting sideways at their own height.",
          "Only the sideways error matters once you are at the right height.") { s, t in
            s.count = 3; s.size = p(t, 1.75, 1.35, 1.05); s.motion = .bounce; s.speed = p(t, 9, 14, 19); s.speedVar = 0.3; s.yaw = 28; s.pitchLo = -8; s.pitchHi = 12 },
        // -------------------------------------------------------- tracking
        B("threadline", "Threadline", .smooth, "A thin figure on long, smooth strafes.",
          "Its turns are gentle, so yours should be too. Stay in the middle.") { s, t in
            s.body = .pill; s.size = p(t, 2.5, 2.15, 1.85); s.motion = .strafe; s.speed = p(t, 19, 26, 34); s.turnLo = 1.0; s.turnHi = 2.6; s.accel = p(t, 65, 90, 120); s.yaw = 36 },
        B("ribbon", "Ribbon", .smooth, "One small target winding across the whole room.",
          "Draw the path with it. Your eyes lead and your hand follows.") { s, t in
            s.size = p(t, 3.2, 2.75, 2.35); s.motion = .wander; s.speed = p(t, 19, 26, 35); s.speedVar = 0.25; s.vertical = 0.9; s.yaw = 36; s.pitchLo = -14; s.pitchHi = 22 },
        B("aloft", "Aloft", .reactive, "A flyer that cuts to a new heading without warning.",
          "Give up the smooth line the instant it turns. Catch it, then rebuild.") { s, t in
            s.size = p(t, 4.5, 4.1, 3.75); s.motion = .strafe; s.vertical = 0.9; s.speed = p(t, 23, 28, 34); s.speedVar = 0.25; s.turnLo = p(t, 0.42, 0.35, 0.29); s.turnHi = p(t, 1.25, 1.05, 0.88); s.accel = 520; s.yaw = 32; s.pitchLo = -10; s.pitchHi = 26 },
        B("cloudburst", "Cloudburst", .reactive, "High above you, moving in short bursts.",
          "Keep your forearm planted while you look up. Shoulders down.") { s, t in
            s.size = p(t, 4.7, 4.3, 4.0); s.motion = .strafe; s.vertical = 0.6; s.speed = p(t, 25, 31, 38); s.speedVar = 0.5; s.turnLo = p(t, 0.34, 0.28, 0.24); s.turnHi = p(t, 1.0, 0.85, 0.72); s.accel = 700; s.yaw = 34; s.pitchLo = 10; s.pitchHi = 46 },
        B("groundswell", "Groundswell", .reactive, "A bot on the ground, strafing hard and jumping now and then.",
          "Stay at chest height and let the jumps come to you.") { s, t in
            s.body = .bot; s.size = p(t, 4.6, 4.2, 3.85); s.motion = .strafe; s.speed = p(t, 26, 32, 39); s.speedVar = 0.2; s.jump = p(t, 0.15, 0.25, 0.35); s.turnLo = p(t, 0.4, 0.33, 0.27); s.turnHi = p(t, 1.3, 1.1, 0.9); s.accel = 600; s.yaw = 36 },
        B("throttle", "Throttle", .control, "One target that never holds a speed.",
          "Match its slow parts exactly. The fast parts are easier than they look.") { s, t in
            s.size = p(t, 3.6, 3.05, 2.65); s.motion = .wander; s.speed = p(t, 18, 25, 33); s.speedVar = 0.7; s.vertical = 0.8; s.yaw = 32; s.pitchLo = -12; s.pitchHi = 20 },
        B("marble", "Marble", .control, "A rolling ball that curves into each new direction.",
          "It has weight. Push and brake as if your crosshair does too.") { s, t in
            s.size = p(t, 3.7, 3.1, 2.6); s.motion = .strafe; s.vertical = 1; s.speed = p(t, 17, 23, 31); s.speedVar = 0.3; s.turnLo = 0.5; s.turnHi = 1.5; s.accel = p(t, 55, 78, 105); s.yaw = 32; s.pitchLo = -13; s.pitchHi = 20 },
        // -------------------------------------------------------- switching
        B("pips", "Pips", .speedSwitch, "Small dots that break almost at once.",
          "Never slow down. Each stop should feel like a tap.") { s, t in
            s.count = 5; s.hp = 0.13; s.size = p(t, 3.4, 2.8, 2.35); s.yaw = 25; s.pitchLo = -11; s.pitchHi = 14; s.sepMin = 5 },
        B("switchboard", "Switchboard", .speedSwitch, "Six drifting targets on a very wide wall.",
          "Plan the route first: one side, then the other.") { s, t in
            s.count = 6; s.hp = 0.2; s.size = p(t, 3.9, 3.25, 2.75); s.motion = .bounce; s.vertical = 1; s.speed = p(t, 4, 6, 9); s.yaw = 46; s.sepMin = 9 },
        B("relay", "Relay", .speedSwitch, "Three moving targets, spaced far apart.",
          "Leave early, brake late, land in the middle.") { s, t in
            s.count = 3; s.hp = 0.3; s.size = p(t, 4.0, 3.35, 2.85); s.motion = .bounce; s.vertical = 1; s.speed = p(t, 8, 12, 17); s.speedVar = 0.2; s.yaw = 34; s.sepMin = 17 },
        B("scatter", "Scatter", .evasive, "Four targets that dodge in every direction.",
          "Land on it first. A flick that ends on empty air gains nothing.") { s, t in
            s.count = 4; s.hp = 0.45; s.size = p(t, 4.4, 3.9, 3.5); s.motion = .strafe; s.vertical = 0.7; s.speed = p(t, 17, 23, 30); s.speedVar = 0.3; s.turnLo = p(t, 0.45, 0.38, 0.32); s.turnHi = p(t, 1.2, 1.0, 0.85); s.accel = 420; s.yaw = 33; s.sepMin = 9 },
        B("starlings", "Starlings", .evasive, "Five fast flyers on sweeping curves.",
          "Cut inside the curve instead of chasing from behind.") { s, t in
            s.count = 5; s.hp = 0.5; s.size = p(t, 4.3, 3.9, 3.55); s.motion = .wander; s.vertical = 1; s.speed = p(t, 19, 24, 30); s.speedVar = 0.35; s.yaw = 36; s.pitchLo = -6; s.pitchHi = 30 },
        B("anchor", "Anchor", .stability, "Three moving targets that take over a second each.",
          "The switch is short and the hold is long. Practise the hold.") { s, t in
            s.count = 3; s.hp = 1.1; s.size = p(t, 3.8, 3.2, 2.7); s.motion = .strafe; s.vertical = 0.6; s.speed = p(t, 12, 17, 23); s.speedVar = 0.2; s.turnLo = 0.8; s.turnHi = 2.0; s.accel = p(t, 70, 95, 125); s.yaw = 33; s.sepMin = 13 },
        B("fiveball", "Five Ball", .stability, "Five bouncing balls with real weight and real health.",
          "Learn the bounce. It is the same for all five.") { s, t in
            s.count = 5; s.hp = 0.8; s.size = p(t, 4.5, 3.95, 3.5); s.motion = .hop; s.speed = p(t, 9, 12, 16); s.speedVar = 0.3; s.accel = p(t, 38, 46, 55); s.yaw = 32; s.pitchLo = -14; s.pitchHi = 18; s.sepMin = 8 },
    ]
    static func of(_ t: AimType) -> [Scenario] { all.filter { $0.type == t } }

    /// Training versions of every benchmark scenario, at all six levels.
    static let variations: [Scenario] = all.flatMap { b in
        Variation.ramp(b.type).map { v in
            Scenario(id: b.id + "~" + v.rawValue, name: b.name + " " + v.label, type: b.type, blurb: v.blurb, tip: b.tip, tiers: Level.names) { l in
                var s = b.build(l / 2)
                if l % 2 == 0 { s.size *= 1.16; s.speed *= 0.86 }        // the first level of each pair leads up to that benchmark
                v.apply(&s); return s
            }
        }
    }
    static func isBenchmark(_ id: String) -> Bool { id.hasPrefix("b.") && !id.contains("~") }
    /// The benchmark scenario behind a variation, or the scenario itself.
    static func base(_ id: String) -> String { id.split(separator: "~").first.map(String.init) ?? id }
}
