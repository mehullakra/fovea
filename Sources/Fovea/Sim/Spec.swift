import Foundation

enum AimType: String, Codable, CaseIterable, Identifiable {
    case flick, precision, dynamic, smooth, reactive, speedSwitch, evasive, reaction, strafe
    var id: String { rawValue }
    var label: String {
        switch self {
        case .flick: return "Static clicking"; case .precision: return "Micro precision"
        case .dynamic: return "Dynamic clicking"; case .smooth: return "Smooth tracking"
        case .reactive: return "Reactive tracking"; case .speedSwitch: return "Speed switching"
        case .evasive: return "Evasive switching"; case .reaction: return "Reaction and timing"
        case .strafe: return "Strafe aim"
        }
    }
    var trains: String {
        switch self {
        case .flick: return "Fast, accurate flicks to targets that hold still."
        case .precision: return "Tiny corrections and stopping power on small targets."
        case .dynamic: return "Reading movement and clicking at the right moment."
        case .smooth: return "Matching steady, predictable movement without jitter."
        case .reactive: return "Recovering quickly when a target changes direction."
        case .speedSwitch: return "Moving between targets with no wasted time."
        case .evasive: return "Switching to targets that dodge while you shoot."
        case .reaction: return "Seeing it, deciding, and clicking on time."
        case .strafe: return "Aiming while your own body moves. Uses W A S D."
        }
    }
}

enum Tier {
    static let names = ["Easy", "Medium", "Hard", "Expert", "Master"]
}

enum Fire: String, Codable, CaseIterable { case click, beam }
enum ScoreKind: String, Codable { case click, track, switching, reaction }
enum BodyKind: String, Codable, CaseIterable { case ball, pill, bot }
enum Spawn: String, Codable, CaseIterable { case random, grid, near, alternate, home, line, aim }
enum Motion: String, Codable, CaseIterable {
    case still, bounce, strafe, wander, sine, orbit, toss, hop, dash, blink, fall, cross
}
enum MoveRule: String, Codable { case none, moving, stopped }

/// Everything a scenario is. Angles are degrees as seen by the player, so sizes and
/// speeds mean the same thing at any distance, resolution or field of view.
struct ScenarioSpec: Codable, Hashable, Identifiable {
    var id = ""
    var name = ""
    var type: AimType = .flick
    var tier = 0
    var duration: Double = 60
    var fire: Fire = .click
    var score: ScoreKind = .click
    var body: BodyKind = .ball
    var count = 1
    var size: Float = 3            // angular diameter (body width for pills and bots)
    var hp: Float = 1              // clicks, or seconds of beam; 0 = cannot die
    var life: Float = 0            // seconds before it escapes; 0 = forever
    var shrink = false
    var dist: Float = 14
    var distSpread: Float = 0      // fraction of dist
    var yaw: Float = 28            // half width of the play area
    var pitchLo: Float = -12
    var pitchHi: Float = 16
    var spawn: Spawn = .random
    var delay: Float = 0
    var delayVar: Float = 0
    var sepMin: Float = 5
    var sepMax: Float = 180
    var cols = 5, rows = 5
    var wave = false               // respawn only once everything is dead
    var motion: Motion = .still
    var speed: Float = 0           // deg/s
    var speedVar: Float = 0        // 0...1
    var turnLo: Float = 0.6
    var turnHi: Float = 1.2
    var accel: Float = 0           // deg/s², 0 = instant direction change
    var vertical: Float = 0        // 0 = only sideways, 1 = any direction
    var jump: Float = 0            // jumps per second
    var headOnly = false
    var decoys = 0
    var move: MoveRule = .none
    var lockView = false
}

struct Scenario: Identifiable {
    let id: String, name: String, type: AimType, blurb: String, tip: String
    let build: (Int) -> ScenarioSpec
    func spec(_ tier: Int) -> ScenarioSpec {
        var s = build(max(0, min(4, tier)))
        s.id = id; s.name = name; s.type = type; s.tier = tier
        return s
    }
}

enum Catalog {
    private static func S(_ id: String, _ name: String, _ type: AimType, _ blurb: String, _ tip: String,
                          _ f: @escaping (inout ScenarioSpec, Int) -> Void) -> Scenario {
        Scenario(id: id, name: name, type: type, blurb: blurb, tip: tip) { t in
            var s = ScenarioSpec()
            switch type {
            case .flick, .precision, .dynamic: break
            case .smooth, .reactive: s.fire = .beam; s.score = .track; s.hp = 0
            case .speedSwitch, .evasive: s.fire = .beam; s.score = .switching
            case .reaction: s.score = .reaction
            case .strafe: s.move = .moving
            }
            f(&s, t); return s
        }
    }
    private static func p<T>(_ t: Int, _ v: T...) -> T { v[min(t, v.count - 1)] }

    static let all: [Scenario] = [
        // ------------------------------------------------------------ static clicking
        S("sixfold", "Sixfold", .flick, "Six targets on a wall. Clear one and another appears.",
          "Look at the next target before you click the current one.") { s, t in
            s.count = 6; s.size = p(t, 3.4, 2.6, 2.0, 1.5, 1.1); s.yaw = 27; s.pitchLo = -13; s.pitchHi = 15 },
        S("trine", "Trine", .flick, "Three small targets spread across a wide wall.",
          "Make one confident flick, then a small correction. Do not drag the whole way.") { s, t in
            s.count = 3; s.size = p(t, 2.7, 2.0, 1.5, 1.1, 0.8); s.yaw = 40; s.pitchLo = -15; s.pitchHi = 21; s.sepMin = 10 },
        S("gridlock", "Gridlock", .flick, "Big targets on a tight grid, three at a time. Pure pace.",
          "Keep a steady rhythm. Speed comes from never stopping.") { s, t in
            s.count = 3; s.spawn = .grid; s.cols = 5; s.rows = 5; s.size = p(t, 5.2, 4.4, 3.6, 2.9, 2.3)
            s.yaw = 15; s.pitchLo = -14; s.pitchHi = 16 },
        S("longarm", "Longarm", .flick, "One target at a time, far left then far right.",
          "Drive the big move from your arm and finish it with your wrist.") { s, t in
            s.spawn = .alternate; s.size = p(t, 4.2, 3.2, 2.5, 1.9, 1.4); s.yaw = p(t, 42, 50, 58, 66, 75)
            s.pitchLo = -10; s.pitchHi = 14 },
        S("skyline", "Skyline", .flick, "Targets stacked high and low to train vertical flicks.",
          "Vertical flicks use your fingers. Keep your grip loose.") { s, t in
            s.count = 3; s.size = p(t, 3.4, 2.6, 2.0, 1.5, 1.1); s.yaw = 9; s.pitchLo = -28; s.pitchHi = 44; s.sepMin = 14 },
        S("homeward", "Homeward", .flick, "Out to a target, back to the centre, out again.",
          "Treat the return to centre as a real flick, not a rest.") { s, t in
            s.spawn = .home; s.size = p(t, 3.2, 2.4, 1.8, 1.35, 1.0); s.yaw = 34; s.pitchLo = -18; s.pitchHi = 22; s.sepMin = 10 },

        // ------------------------------------------------------------ micro precision
        S("pinprick", "Pinprick", .precision, "One tiny target, always a few degrees from the last.",
          "Relax your hand. Tension is what makes small moves overshoot.") { s, t in
            s.spawn = .near; s.size = p(t, 1.5, 1.1, 0.8, 0.6, 0.45); s.sepMin = 1.6; s.sepMax = p(t, 5, 5.5, 6, 6, 6)
            s.yaw = 18; s.pitchLo = -10; s.pitchHi = 12 },
        S("meltdown", "Meltdown", .precision, "Targets shrink until they vanish. Get there early.",
          "Take the target that is closest to disappearing.") { s, t in
            s.count = p(t, 2, 2, 3, 3, 3); s.shrink = true; s.size = p(t, 3.8, 3.2, 2.8, 2.4, 2.1)
            s.life = p(t, 2.6, 2.1, 2.0, 1.7, 1.45); s.yaw = 22; s.pitchLo = -11; s.pitchHi = 14 },
        S("longshot", "Longshot", .precision, "Distant pinpoints. Every miss costs you.",
          "Settle for a beat before you click. Accuracy multiplies your score.") { s, t in
            s.count = 5; s.size = p(t, 1.0, 0.78, 0.6, 0.46, 0.36); s.yaw = 20; s.pitchLo = -8; s.pitchHi = 10; s.dist = 26; s.sepMin = 4 },
        S("headline", "Headline", .precision, "Bots at mixed ranges. Only headshots count.",
          "Travel along head height, so every flick is mostly sideways.") { s, t in
            s.body = .bot; s.headOnly = true; s.count = 3; s.size = p(t, 3.8, 3.1, 2.5, 2.0, 1.6); s.distSpread = 0.25; s.yaw = 32
            s.motion = t < 2 ? .still : .strafe; s.speed = p(t, 0, 0, 4, 7, 10); s.turnLo = 0.6; s.turnHi = 1.5; s.accel = 120; s.sepMin = 8 },

        // ------------------------------------------------------------ dynamic clicking
        S("driftwood", "Driftwood", .dynamic, "Slow drifters that bounce around the room.",
          "Match the drift first, then click. Do not swipe through.") { s, t in
            s.count = 5; s.size = p(t, 3.4, 2.7, 2.1, 1.65, 1.3); s.motion = .bounce; s.speed = p(t, 9, 13, 17, 22, 28)
            s.speedVar = 0.3; s.vertical = 1; s.yaw = 28 },
        S("geyser", "Geyser", .dynamic, "Targets launch upward and fall back. Click them mid-air.",
          "They almost stop at the top. Early on, shoot there.") { s, t in
            s.count = p(t, 2, 3, 3, 4, 4); s.size = p(t, 3.8, 3.1, 2.5, 2.0, 1.6); s.motion = .toss; s.speed = p(t, 6, 9, 12, 15, 18)
            s.speedVar = 0.6; s.accel = p(t, 26, 34, 44, 56, 68); s.yaw = 26; s.pitchLo = -20; s.pitchHi = 24; s.delayVar = 0.4 },
        S("skeet", "Skeet", .dynamic, "Clays fly across from either side in a fast arc.",
          "Swing with the clay and click as you pass through it.") { s, t in
            s.count = 2; s.spawn = .alternate; s.size = p(t, 3.8, 3.1, 2.6, 2.1, 1.7); s.motion = .toss
            s.speed = p(t, 30, 38, 46, 55, 65); s.speedVar = 0.15; s.accel = p(t, 22, 28, 34, 42, 50)
            s.yaw = 40; s.pitchLo = -16; s.pitchHi = 20; s.delay = 0.08; s.delayVar = 0.3 },
        S("rubber", "Rubber Room", .dynamic, "Balls bounce off the floor with real gravity.",
          "Aim for the top of the bounce or time the floor contact.") { s, t in
            s.count = 4; s.size = p(t, 3.6, 2.9, 2.4, 2.0, 1.7); s.motion = .hop; s.speed = p(t, 10, 14, 19, 25, 31); s.speedVar = 0.4
            s.accel = p(t, 45, 55, 66, 78, 90); s.yaw = 30; s.pitchLo = -14; s.pitchHi = 22 },
        S("gnats", "Gnats", .dynamic, "A cloud of small targets that never fly straight.",
          "Pick one and commit. Chasing the pack gets you nothing.") { s, t in
            s.count = 6; s.size = p(t, 3.0, 2.4, 1.9, 1.5, 1.2); s.motion = .strafe; s.vertical = 1; s.speed = p(t, 12, 17, 23, 29, 36)
            s.speedVar = 0.3; s.turnLo = p(t, 0.6, 0.5, 0.4, 0.3, 0.25); s.turnHi = p(t, 1.4, 1.2, 1.0, 0.8, 0.65); s.accel = 220; s.yaw = 26 },
        S("downpour", "Downpour", .dynamic, "Everything falls. Clear targets before they land.",
          "Work from the bottom up. The lowest one is always next.") { s, t in
            s.count = p(t, 3, 4, 4, 5, 5); s.size = p(t, 3.6, 2.9, 2.3, 1.9, 1.55); s.motion = .fall; s.speed = p(t, 12, 16, 21, 27, 33)
            s.speedVar = 0.3; s.yaw = 28; s.pitchLo = -20; s.pitchHi = 26; s.delayVar = 0.5 },
        S("crosswalk", "Crosswalk", .dynamic, "Runners strafing at ground level. One click each.",
          "Put your crosshair where they are going, then wait for them.") { s, t in
            s.body = .bot; s.count = 3; s.size = p(t, 4.4, 3.6, 3.0, 2.4, 2.0); s.motion = .strafe; s.speed = p(t, 12, 17, 23, 30, 37)
            s.turnLo = p(t, 0.9, 0.7, 0.5, 0.4, 0.3); s.turnHi = p(t, 2.0, 1.6, 1.2, 1.0, 0.8); s.accel = 260; s.yaw = 34; s.distSpread = 0.15 },

        // ------------------------------------------------------------ smooth tracking
        S("glide", "Glide", .smooth, "One target on a long, flowing path.",
          "Watch the target, not your crosshair.") { s, t in
            s.size = p(t, 5.2, 4.3, 3.6, 3.0, 2.5); s.motion = .wander; s.speed = p(t, 15, 22, 29, 37, 45); s.speedVar = 0.3
            s.vertical = 0.8; s.yaw = 36; s.pitchLo = -14; s.pitchHi = 20 },
        S("carousel", "Carousel", .smooth, "It circles you completely, speeding up and slowing down.",
          "Lift and reset your mouse in one quick motion.") { s, t in
            s.size = p(t, 6.5, 5.4, 4.5, 3.8, 3.2); s.motion = .orbit; s.speed = p(t, 32, 48, 64, 82, 102); s.speedVar = 0.35
            s.yaw = 180; s.pitchLo = -8; s.pitchHi = 14 },
        S("pendulum", "Pendulum", .smooth, "A steady swing from side to side.",
          "Slow down with it at each end. Most time is lost there.") { s, t in
            s.size = p(t, 5.0, 4.2, 3.5, 2.9, 2.45); s.motion = .sine; s.speed = p(t, 34, 45, 56, 68, 81); s.yaw = 32; s.pitchLo = -2; s.pitchHi = 6 },
        S("infinity", "Infinity", .smooth, "A figure of eight that blends both axes.",
          "Trace the whole shape as one movement.") { s, t in
            s.size = p(t, 4.8, 4.0, 3.3, 2.75, 2.3); s.motion = .sine; s.vertical = 1; s.speed = p(t, 20, 28, 36, 45, 55); s.yaw = 28; s.pitchLo = -12; s.pitchHi = 18 },
        S("kite", "Kite", .smooth, "A flyer above you, drifting nearer and farther.",
          "Looking up changes your posture. Keep your forearm down.") { s, t in
            s.size = p(t, 5.4, 4.6, 3.8, 3.2, 2.7); s.motion = .wander; s.speed = p(t, 17, 24, 31, 39, 47); s.speedVar = 0.4; s.vertical = 1
            s.yaw = 40; s.pitchLo = 10; s.pitchHi = 54; s.distSpread = 0.35 },

        // ------------------------------------------------------------ reactive tracking
        S("juke", "Juke", .reactive, "A strafing bot that changes direction without warning.",
          "Do not guess the turn. React, catch up, settle.") { s, t in
            s.body = .bot; s.size = p(t, 6.0, 5.2, 4.4, 3.7, 3.1); s.motion = .strafe; s.speed = p(t, 18, 25, 32, 40, 49); s.speedVar = 0.15
            s.turnLo = p(t, 0.7, 0.5, 0.4, 0.3, 0.25); s.turnHi = p(t, 1.8, 1.4, 1.1, 0.9, 0.7); s.accel = p(t, 200, 300, 420, 560, 700); s.yaw = 34 },
        S("ricochet", "Ricochet", .reactive, "A flying target that snaps to new directions.",
          "Keep tension low so you can reverse instantly.") { s, t in
            s.size = p(t, 6.0, 5.1, 4.3, 3.7, 3.2); s.motion = .strafe; s.vertical = 1; s.speed = p(t, 21, 28, 36, 44, 53); s.speedVar = 0.25
            s.turnLo = p(t, 0.5, 0.42, 0.35, 0.29, 0.25); s.turnHi = p(t, 1.3, 1.1, 0.92, 0.78, 0.66); s.yaw = 32; s.pitchLo = -14; s.pitchHi = 22 },
        S("stutter", "Stutter Step", .reactive, "Stop, sprint, stop. The rhythm is never the same.",
          "When it stops, stop. Overrunning is the most common mistake.") { s, t in
            s.body = .pill; s.size = p(t, 5.6, 4.8, 4.0, 3.4, 2.8); s.motion = .dash; s.speed = p(t, 34, 46, 58, 72, 88)
            s.turnLo = p(t, 0.35, 0.3, 0.24, 0.18, 0.14); s.turnHi = p(t, 0.95, 0.8, 0.65, 0.5, 0.42); s.accel = 900; s.yaw = 36 },
        S("pointblank", "Point Blank", .reactive, "A bot right in your face, crossing fast.",
          "Big arm movements. Let the wrist handle the reversals.") { s, t in
            s.body = .bot; s.size = p(t, 14, 12.5, 11, 9.8, 8.6); s.motion = .strafe; s.speed = p(t, 50, 68, 86, 106, 128); s.speedVar = 0.2
            s.turnLo = p(t, 0.5, 0.4, 0.32, 0.26, 0.2); s.turnHi = p(t, 1.3, 1.05, 0.85, 0.7, 0.6); s.accel = p(t, 500, 700, 950, 1200, 1500); s.yaw = 60 },
        S("hopscotch", "Hopscotch", .reactive, "It strafes and jumps. Follow the arc.",
          "Jumps fall at the same rate every time. Learn that rate.") { s, t in
            s.body = .pill; s.size = p(t, 6.0, 5.2, 4.4, 3.7, 3.1); s.motion = .strafe; s.speed = p(t, 18, 25, 32, 39, 47); s.jump = p(t, 0.5, 0.6, 0.75, 0.9, 1.1)
            s.turnLo = p(t, 0.7, 0.55, 0.42, 0.34, 0.28); s.turnHi = p(t, 1.7, 1.4, 1.1, 0.9, 0.75); s.accel = 420; s.yaw = 34 },
        S("blinkstep", "Blink Step", .reactive, "It drifts, then teleports a short hop away.",
          "Reacquire with one flick, then go straight back to tracking.") { s, t in
            s.size = p(t, 5.4, 4.6, 3.8, 3.1, 2.5); s.motion = .blink; s.speed = p(t, 8, 12, 16, 21, 26); s.vertical = 1
            s.turnLo = p(t, 1.3, 1.0, 0.8, 0.62, 0.5); s.turnHi = p(t, 2.2, 1.8, 1.4, 1.1, 0.9); s.sepMin = 6; s.sepMax = p(t, 11, 13, 15, 17, 20); s.yaw = 32 },

        // ------------------------------------------------------------ speed switching
        S("roundup", "Roundup", .speedSwitch, "Six slow targets. Melt one and move on.",
          "Leave the instant it breaks. Lingering is the biggest time loss.") { s, t in
            s.count = 6; s.hp = 0.32; s.size = p(t, 5.4, 4.5, 3.7, 3.0, 2.4); s.motion = .bounce; s.speed = p(t, 3, 5, 7, 10, 13); s.vertical = 1; s.yaw = 30 },
        S("crossfire", "Crossfire", .speedSwitch, "Three targets at the edges of your view.",
          "Flick wide and brake hard. Speed only helps if you stop on it.") { s, t in
            s.count = 3; s.hp = 0.4; s.size = p(t, 6.2, 5.2, 4.3, 3.5, 2.9); s.yaw = p(t, 52, 58, 64, 70, 76); s.pitchLo = -14; s.pitchHi = 22; s.sepMin = 28
            s.motion = .bounce; s.speed = p(t, 2, 4, 6, 8, 11); s.vertical = 1 },
        S("dominoes", "Dominoes", .speedSwitch, "A row of quick kills. Sweep from end to end.",
          "Even spacing means even timing. Find the beat.") { s, t in
            s.count = 8; s.spawn = .line; s.wave = true; s.hp = p(t, 0.16, 0.16, 0.14, 0.12, 0.12); s.size = p(t, 4.6, 3.8, 3.1, 2.5, 2.0)
            s.yaw = p(t, 32, 35, 38, 41, 44); s.pitchLo = -10; s.pitchHi = 14; s.delay = 0.1 },
        S("floodgate", "Floodgate", .speedSwitch, "Ten drifting targets. There is always a next one close by.",
          "Plan a path through the group instead of zigzagging.") { s, t in
            s.count = 10; s.hp = 0.22; s.size = p(t, 4.4, 3.6, 3.0, 2.4, 1.95); s.motion = .bounce; s.speed = p(t, 7, 10, 14, 18, 23); s.speedVar = 0.4; s.vertical = 1; s.yaw = 34; s.sepMin = 6 },

        // ------------------------------------------------------------ evasive switching
        S("hydra", "Hydra", .evasive, "Four dodging targets with real health.",
          "Finish what you start. Half damage scores less than a kill.") { s, t in
            s.count = 4; s.hp = 0.75; s.size = p(t, 5.4, 4.6, 3.9, 3.35, 2.85); s.motion = .strafe; s.vertical = 0.7; s.speed = p(t, 16, 22, 29, 36, 43); s.speedVar = 0.3
            s.turnLo = p(t, 0.55, 0.45, 0.36, 0.28, 0.22); s.turnHi = p(t, 1.3, 1.05, 0.85, 0.7, 0.58); s.accel = 420; s.yaw = 34; s.sepMin = 10 },
        S("hornets", "Hornets", .evasive, "Six fast flyers on sweeping curves.",
          "Take one that is flying toward your crosshair.") { s, t in
            s.count = 6; s.hp = 0.38; s.size = p(t, 4.6, 3.9, 3.3, 2.8, 2.4); s.motion = .wander; s.vertical = 1; s.speed = p(t, 18, 25, 32, 40, 48); s.speedVar = 0.35; s.yaw = 36; s.pitchHi = 26 },
        S("bodyguard", "Bodyguard", .evasive, "Three strafing bots on the ground.",
          "Track first, damage second. Rushing onto them loses more time.") { s, t in
            s.body = .bot; s.count = 3; s.hp = 0.9; s.size = p(t, 5.6, 4.8, 4.0, 3.4, 2.8); s.motion = .strafe; s.speed = p(t, 17, 24, 31, 39, 48); s.speedVar = 0.2
            s.turnLo = p(t, 0.6, 0.48, 0.38, 0.3, 0.24); s.turnHi = p(t, 1.5, 1.2, 0.95, 0.8, 0.65); s.accel = 420; s.yaw = 40; s.sepMin = 14; s.distSpread = 0.2 },
        S("leapfrog", "Leapfrog", .evasive, "Four jumpers that refuse to stay on the floor.",
          "Switch to whoever is landing. Their path is the easiest to read.") { s, t in
            s.body = .pill; s.count = 4; s.hp = 0.6; s.size = p(t, 5.2, 4.4, 3.7, 3.1, 2.6); s.motion = .strafe; s.speed = p(t, 15, 21, 28, 35, 43); s.jump = p(t, 0.7, 0.85, 1.0, 1.2, 1.4)
            s.turnLo = 0.4; s.turnHi = p(t, 1.5, 1.2, 1.0, 0.85, 0.7); s.accel = 420; s.yaw = 38; s.sepMin = 10 },

        // ------------------------------------------------------------ reaction and timing
        S("greenlight", "Green Light", .reaction, "Wait. Click the moment it appears. No aiming needed.",
          "Rest your finger on the button with no pressure.") { s, t in
            s.spawn = .aim; s.size = p(t, 12, 8, 5, 3, 1.8); s.delay = p(t, 0.9, 0.8, 0.8, 0.7, 0.6); s.delayVar = p(t, 1.2, 1.6, 2.0, 2.4, 2.8); s.life = p(t, 1.0, 0.8, 0.6, 0.5, 0.42) },
        S("peekaboo", "Peekaboo", .reaction, "A target flashes up near your aim, then it is gone.",
          "Keep your eyes at the centre and let your vision catch the edges.") { s, t in
            s.spawn = .near; s.sepMin = p(t, 4, 5, 6, 7, 8); s.sepMax = p(t, 14, 17, 20, 24, 28); s.size = p(t, 4.6, 3.8, 3.1, 2.6, 2.1); s.yaw = 32
            s.life = p(t, 1.5, 1.2, 0.98, 0.82, 0.7); s.delay = 0.35; s.delayVar = 0.9 },
        S("crossing", "Crossing", .reaction, "Your view is locked. Click as the target passes through.",
          "Click slightly early. Your hand needs time to act.") { s, t in
            s.score = .click; s.lockView = true; s.motion = .cross; s.size = p(t, 4.6, 4.0, 3.4, 2.8, 2.3); s.speed = p(t, 26, 38, 52, 68, 86); s.speedVar = 0.35
            s.yaw = 34; s.pitchLo = 0; s.pitchHi = 0; s.delay = 0.3; s.delayVar = 0.7 },
        S("signals", "Signals", .reaction, "Shoot your colour and leave the other one alone.",
          "Name the colour before you move. Decoy hits cost a kill.") { s, t in
            s.score = .click; s.count = 2; s.decoys = p(t, 1, 1, 2, 3, 4); s.size = p(t, 4.8, 4.0, 3.3, 2.7, 2.2); s.life = p(t, 2.0, 1.7, 1.4, 1.15, 0.98)
            s.yaw = 26; s.delay = 0.1; s.delayVar = 0.6 },

        // ------------------------------------------------------------ strafe aim
        S("counterpoint", "Counterpoint", .strafe, "The target holds still. You must not.",
          "Move left, aim right. Match hand speed to foot speed.") { s, t in
            s.fire = .beam; s.score = .track; s.hp = 0; s.size = p(t, 5.4, 4.4, 3.5, 2.8, 2.2); s.dist = 9
            s.motion = t < 3 ? .still : .bounce; s.speed = p(t, 0, 0, 0, 5, 9); s.vertical = 0.5; s.yaw = 14; s.pitchLo = -4; s.pitchHi = 8 },
        S("stopandpop", "Stop and Pop", .strafe, "Run to call up a target, stop dead, then click it.",
          "Tap the opposite key to stop. Shots while moving do not count.") { s, t in
            s.move = .stopped; s.body = .bot; s.size = p(t, 5.0, 4.1, 3.4, 2.8, 2.3); s.yaw = 26; s.sepMin = 8; s.headOnly = t >= 3 },
        S("runandgun", "Run and Gun", .strafe, "Click still targets while you keep moving.",
          "Let your strafe carry the crosshair onto the target.") { s, t in
            s.count = 4; s.size = p(t, 4.4, 3.6, 2.9, 2.3, 1.85); s.dist = 11; s.yaw = 28; s.pitchLo = -8; s.pitchHi = 14 },
        S("duel", "Duel", .strafe, "You strafe, it strafes. Stay on it.",
          "Strafe with it to slow it down on your screen.") { s, t in
            s.fire = .beam; s.score = .track; s.hp = 0; s.body = .bot; s.size = p(t, 6.0, 5.2, 4.5, 3.9, 3.3); s.motion = .strafe; s.speed = p(t, 14, 20, 26, 33, 41)
            s.turnLo = p(t, 0.7, 0.55, 0.45, 0.35, 0.28); s.turnHi = p(t, 1.7, 1.35, 1.1, 0.9, 0.75); s.accel = 380; s.yaw = 30 },
    ]
    static let byId: [String: Scenario] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static func of(_ t: AimType) -> [Scenario] { all.filter { $0.type == t } }
}

struct Routine: Identifiable {
    let id: String, name: String, blurb: String
    let items: [String]
    static let all: [Routine] = [
        Routine(id: "warm", name: "Quick warm-up", blurb: "One of each basic skill before you queue.",
                items: ["gridlock", "sixfold", "glide", "juke", "roundup"]),
        Routine(id: "click", name: "Click clinic", blurb: "Flicks, tiny targets, then moving ones.",
                items: ["sixfold", "trine", "homeward", "pinprick", "longshot", "driftwood", "gnats", "geyser"]),
        Routine(id: "track", name: "Tracking block", blurb: "Smooth first, then reactive once your hand is loose.",
                items: ["glide", "infinity", "carousel", "kite", "juke", "ricochet", "stutter", "hopscotch"]),
        Routine(id: "switch", name: "Target switching", blurb: "Leave fast, land clean.",
                items: ["dominoes", "roundup", "floodgate", "crossfire", "hydra", "hornets", "bodyguard"]),
        Routine(id: "tac", name: "Tactical shooter", blurb: "Head height, micro-corrections, stopping to shoot. For Valorant and CS2.",
                items: ["headline", "pinprick", "peekaboo", "crosswalk", "stopandpop", "signals", "greenlight"]),
        Routine(id: "arena", name: "Fast shooter", blurb: "Close tracking and evasive targets. For Apex, Overwatch and Rivals.",
                items: ["pointblank", "juke", "duel", "kite", "leapfrog", "hornets", "counterpoint", "skeet"]),
        Routine(id: "bench", name: "Full assessment", blurb: "Two scenarios per aim type to find your weakest area.",
                items: ["sixfold", "longarm", "pinprick", "headline", "driftwood", "gnats", "glide", "infinity", "juke", "ricochet",
                        "roundup", "crossfire", "hydra", "bodyguard", "greenlight", "peekaboo", "counterpoint", "runandgun"]),
    ]
}
