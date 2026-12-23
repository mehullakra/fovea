import Foundation

struct PlayItem: Codable, Hashable { var id: String; var tier: Int; var runs: Int }
struct PlaySection: Codable, Hashable { var title: String; var items: [PlayItem]; var note = "" }
/// Scenarios to play in order, each for a set number of runs.
struct Playlist: Codable, Hashable, Identifiable {
    var id: String, name: String, blurb: String
    var sections: [PlaySection]
    var notes: [String] = []
    var items: [PlayItem] { sections.flatMap(\.items) }
    var runs: Int { items.reduce(0) { $0 + $1.runs } }
    /// About how long it takes, counting the pauses between runs.
    var minutes: Int { Self.minutes(runs) }
    static func minutes(_ runs: Int) -> Int { runs == 0 ? 0 : max(1, Int((Double(runs) * 67 / 60).rounded())) }
    var isMine: Bool { id.hasPrefix("my.") }
}

/// Every built-in playlist. Each one is made for a training level, so it always fits the player.
enum Program {
    enum Length: Int, Codable, CaseIterable { case full, half, quick; var label: String { ["Full", "Half", "Quick"][rawValue] } }

    /// A scenario at the difficulty that suits a level.
    static func item(_ id: String, _ runs: Int, _ level: Int) -> PlayItem {
        PlayItem(id: id, tier: Benchmark.isBenchmark(id) ? level / 2 : (id.contains("~") ? level : Level.library[level]), runs: runs)
    }
    private static func section(_ title: String, _ note: String, _ level: Int, _ v: [(String, Int)]) -> PlaySection {
        PlaySection(title: title, items: v.map { item($0.0, $0.1, level) }, note: note)
    }
    /// The build-up to one benchmark scenario: each variation in turn, then the scenario itself.
    private static func ramp(_ id: String, _ level: Int, each: Int, small: Int, goal: Int) -> PlaySection {
        let b = Catalog.byId["b." + id]!, v = Variation.ramp(b.type)
        return PlaySection(title: b.name, items: v.map { item(b.id + "~" + $0.rawValue, $0 == .small ? small : each, level) } + [item(b.id, goal, level)],
                           note: "Build up to \(b.name) on \(Benchmark.difficulties[level / 2]).")
    }

    // MARK: the daily method
    struct Day { let id: String, name: String, types: [AimType], warm: [String], blocks: [(String, Bool)], breaks: [[String]] }
    /// Monday to Saturday. `blocks` are benchmark scenarios; `true` means the full build-up, `false` a short one.
    static let days: [Day] = [
        Day(id: "clicking1", name: "Clicking I", types: [.flick, .linear], warm: ["gridlock", "twostep", "skyline", "pressure"],
            blocks: [("quartet", true), ("broadside", true), ("lanterns", true)], breaks: [["sixfold", "homeward", "dominoes"], ["pinprick", "conveyor"]]),
        Day(id: "clicking2", name: "Clicking II", types: [.dynamic, .linear], warm: ["driftwood", "crossroads", "roundup"],
            blocks: [("flutter", true), ("popper", true), ("dart", false), ("freight", true)], breaks: [["rubber", "gnats"], ["microshift"], ["meltdown"]]),
        Day(id: "tracking1", name: "Tracking I", types: [.smooth, .control], warm: ["glide", "carousel", "steadyhand"],
            blocks: [("threadline", true), ("ribbon", true), ("throttle", true)], breaks: [["pendulum", "thinline", "infinity"], ["undertow", "chimney", "heartbeat"]]),
        Day(id: "tracking2", name: "Tracking II", types: [.reactive, .control], warm: ["longstrides", "quickfeet", "pointblank"],
            blocks: [("groundswell", true), ("aloft", true), ("cloudburst", false), ("marble", true)], breaks: [["juke", "hopscotch", "stutter"], ["ricochet"], ["compass", "kite"]]),
        Day(id: "switching1", name: "Switching I", types: [.speedSwitch, .stability], warm: ["aboutface", "crossfire", "gridlock"],
            blocks: [("pips", true), ("relay", true), ("switchboard", false), ("fiveball", true)], breaks: [["roundup", "dominoes"], [], ["floodgate", "steadyhand"]]),
        Day(id: "switching2", name: "Switching II", types: [.evasive, .stability], warm: ["floodgate", "hornets", "crosswalk"],
            blocks: [("scatter", true), ("starlings", true), ("anchor", true)], breaks: [["hydra", "bodyguard", "leapfrog"], ["slipstream", "escort", "brawl"]]),
    ]
    static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static func daily(_ i: Int, _ level: Int, _ len: Length) -> Playlist {
        let d = days[i], lib = len == .full ? 2 : 1
        var s = [section("Warm-up", "Easy pace. Get your hand loose before you try to score.", level, (len == .quick ? Array(d.warm.prefix(2)) : d.warm).map { ($0, lib) })]
        for (k, b) in d.blocks.enumerated() {
            var r = len == .full ? ramp(b.0, level, each: 3, small: 3, goal: 4) : ramp(b.0, level, each: 1, small: 2, goal: 3)
            if !b.1 { r.items = [r.items[r.items.count - 2], r.items.last!]; r.items[0].runs = len == .full ? 2 : 1; r.items[1].runs = len == .full ? 3 : 2 }
            if len == .quick { r.items = [r.items.first!, r.items[r.items.count - 2], r.items.last!].reduce(into: []) { if !$0.contains($1) { $0.append($1) } }; for j in r.items.indices { r.items[j].runs = j == r.items.count - 1 ? 2 : 1 } }
            s.append(r)
            if len != .quick, k < d.breaks.count, !d.breaks[k].isEmpty { s.append(section("Change of pace", "Same skills in a different setting, so they carry over.", level, d.breaks[k].map { ($0, lib) })) }
        }
        return Playlist(id: "daily.\(d.id).l\(level).\(len.label.lowercased())", name: d.name, blurb: d.types[0].label + " and " + d.types[1].label.lowercased() + ".", sections: s, notes: d.types.flatMap(\.how))
    }

    // MARK: benchmark focus
    static func focus(_ t: AimType, _ level: Int) -> Playlist {
        let b = Benchmark.of(t), long = Variation.ramp(t).count > 3, three = b.count > 2
        let s = b.map { ramp(String($0.id.dropFirst(2)), level, each: three ? 2 : (long ? 3 : 4), small: three ? 3 : 4, goal: three ? 4 : 5) }
        return Playlist(id: "focus.\(t.rawValue).l\(level)", name: t.label, blurb: t.trains, sections: s, notes: t.how)
    }

    /// One scenario for each skill, enough to place you.
    static func placement(_ d: Int = 0) -> Playlist {
        Playlist(id: "placement.d\(d)", name: "Placement", blurb: "One scenario for each of the nine skills.", sections: AimGroup.allCases.map { g in
            PlaySection(title: g.label, items: g.types.map { PlayItem(id: Benchmark.of($0)[0].id, tier: d, runs: 1) })
        }, notes: ["Play at your normal pace. This is a measurement, not training.", "One bad run does not matter. You can replay any scenario later."])
    }
    /// The whole benchmark, or only the scenarios without a score.
    static func benchmark(_ d: Int, missing: ((String) -> Bool)? = nil) -> Playlist {
        Playlist(id: "bench.d\(d)" + (missing == nil ? "" : ".missing"), name: "\(Benchmark.difficulties[d]) benchmark", blurb: "All nine skills on \(Benchmark.difficulties[d]).", sections: AimGroup.allCases.compactMap { g in
            let v = Benchmark.all.filter { $0.type.group == g && (missing?($0.id) ?? true) }
            return v.isEmpty ? nil : PlaySection(title: g.label, items: v.map { PlayItem(id: $0.id, tier: d, runs: 1) })
        })
    }

    // MARK: games and weaknesses
    struct Template { let id: String, name: String, blurb: String, notes: [String], parts: [(String, String, [(String, Int)])]
        func build(_ level: Int) -> Playlist { Playlist(id: "\(id).l\(level)", name: name, blurb: blurb, sections: parts.map { section($0.0, $0.1, level, $0.2) }, notes: notes) }
    }
    struct Game: Identifiable { let id: String, name: String, needs: String, fov: Double?, lists: [Template] }

    static let games: [Game] = [
        Game(id: "valorant", name: "Valorant", needs: "Head height, small corrections and first-shot accuracy.", fov: 103, lists: [
            Template(id: "game.valorant.warm", name: "Warm-up", blurb: "Twelve scenarios, one run each. Loosen up, wake your eyes, then sharpen.", notes: ["Do not chase scores. Finish feeling fast and calm."], parts: [
                ("Loosen up", "Big, easy movement.", [("spraytransfer", 1), ("sixfold", 1), ("thinline", 1)]),
                ("Wake up", "Small moves and reading.", [("microshift", 1), ("peek", 1), ("escort", 1), ("crosswalk", 1)]),
                ("Sharpen", "Full focus, like the first round of a match.", [("pinprick", 1), ("headcount", 1), ("onetap", 1), ("pressure", 1), ("headline", 1)])]),
            Template(id: "game.valorant.full", name: "Full routine", blurb: "Everything a round asks for: hold an angle, land the first bullet, transfer a spray.", notes: ["Keep the crosshair at head height even between targets.", "Take the time to be accurate. In game, the first shot decides most fights."], parts: [
                ("Smooth base", "Steady hands make small corrections easier.", [("thinline", 3)]),
                ("Target acquisition", "Getting there fast and stopping dead.", [("spraytransfer", 3), ("b.pips", 3), ("b.quartet", 4)]),
                ("Heads", "Moving heads and one-shot kills.", [("onetap", 4), ("b.lanterns", 4), ("headcount", 3), ("peek", 4)]),
                ("Micro", "The last few degrees.", [("microshift", 3), ("pinprick", 3)]),
                ("Movement", "Stop before you shoot.", [("stopandpop", 4)])])]),
        Game(id: "cs2", name: "Counter-Strike 2", needs: "Counter-strafing, crosshair placement and spray control.", fov: 106, lists: [
            Template(id: "game.cs2.warm", name: "Warm-up", blurb: "Eight quick runs before you queue.", notes: ["Play it once, then go to deathmatch."], parts: [
                ("Get moving", "", [("sixfold", 1), ("spraytransfer", 1), ("crosswalk", 1)]),
                ("Get sharp", "", [("onetap", 1), ("headcount", 1), ("peek", 1), ("stopandpop", 1), ("pinprick", 1)])]),
            Template(id: "game.cs2.full", name: "Full routine", blurb: "Stop, aim at the head, shoot once. Then practise what happens when they do not die.", notes: ["Tap the opposite key to stop. A shot while moving is a wasted shot.", "Your crosshair should already be at head height when the bot appears."], parts: [
                ("Counter-strafe", "Stop first, shoot second.", [("stopandpop", 5)]),
                ("Heads", "One clean shot each.", [("headline", 4), ("onetap", 4), ("twotap", 3)]),
                ("Angles", "Hold still and react.", [("greenlight", 2), ("peek", 4)]),
                ("Spray", "Stay on, then transfer.", [("spraytransfer", 4), ("b.anchor", 3)]),
                ("Flicks", "", [("b.quartet", 4), ("pinprick", 3)])])]),
        Game(id: "ow2", name: "Overwatch 2", needs: "Long fights against fast, flying and jumping targets.", fov: 103, lists: [
            Template(id: "game.ow2.warm", name: "Warm-up", blurb: "Tracking, flyers and flicks in ten minutes.", notes: [], parts: [
                ("On the ground", "", [("glide", 1), ("juke", 1), ("pointblank", 1)]), ("In the air", "", [("kite", 1), ("airshot", 1), ("skeet", 1)]), ("Swap", "", [("roundup", 1), ("hydra", 1), ("crosswalk", 1)])]),
            Template(id: "game.ow2.track", name: "Tracking heroes", blurb: "For Tracer, Soldier: 76, Sojourn, Zarya and other automatic weapons.", notes: ["Sudden speed changes are normal here. Recover first and worry about smoothness after.", "Strafe during real fights the way you do in the movement block."], parts: [
                ("Ground targets", "Fast strafes and jumps.", [("b.groundswell", 4), ("pointblank", 3), ("hopscotch", 3)]),
                ("Flyers", "Looking up at Pharah and Echo.", [("b.cloudburst", 4), ("kite", 3)]),
                ("Swapping", "Finish low targets.", [("b.scatter", 3), ("leapfrog", 3)]),
                ("Movement", "You move, they move.", [("duel", 3), ("airraid", 3)])]),
            Template(id: "game.ow2.click", name: "Clicking heroes", blurb: "For Cassidy, Ashe, Ana, Hanzo and Widowmaker.", notes: ["Track for a moment, then click. The shot is the end of the movement."], parts: [
                ("Read and click", "Erratic targets.", [("b.flutter", 4), ("crosswalk", 3)]),
                ("In the air", "Jumps and arcs.", [("b.popper", 4), ("airshot", 4), ("skeet", 3)]),
                ("Heads", "Critical hits at range.", [("headcount", 3), ("twotap", 3)]),
                ("Up close", "Shotguns and melee range.", [("swingshot", 3)]),
                ("Movement", "", [("wideswing", 4)])])]),
        Game(id: "rivals", name: "Marvel Rivals", needs: "Flyers, divers and big targets that never stand still.", fov: nil, lists: [
            Template(id: "game.rivals.warm", name: "Warm-up", blurb: "Flyers and close fights, one run each.", notes: [], parts: [("Warm-up", "", [("glide", 1), ("kite", 1), ("pointblank", 1), ("airshot", 1), ("roundup", 1), ("leapfrog", 1), ("swingshot", 1), ("hydra", 1)])]),
            Template(id: "game.rivals.full", name: "Full routine", blurb: "Track flyers, punish jumps and turn on divers.", notes: ["Lead flyers with your eyes. Look at the space in front of them.", "When a diver lands on you, aim big and early instead of small and late."], parts: [
                ("Flyers", "", [("b.cloudburst", 4), ("b.starlings", 4), ("airraid", 3)]),
                ("Divers", "Close, fast and jumping.", [("pointblank", 3), ("brawl", 4), ("leapfrog", 3)]),
                ("Single shots", "", [("b.popper", 3), ("airshot", 3), ("swingshot", 3)]),
                ("Long fights", "", [("b.anchor", 3), ("hydra", 3)])])]),
        Game(id: "apex", name: "Apex Legends", needs: "Long tracking fights while both of you strafe.", fov: nil, lists: [
            Template(id: "game.apex.warm", name: "Warm-up", blurb: "Ten minutes of tracking, then a few flicks.", notes: [], parts: [("Track", "", [("carousel", 1), ("glide", 1), ("juke", 1), ("pointblank", 1)]), ("Swap and click", "", [("escort", 1), ("hydra", 1), ("crosswalk", 1), ("airshot", 1)]), ("Move", "", [("duel", 1)])]),
            Template(id: "game.apex.full", name: "Full routine", blurb: "A bit of everything: tracking first, then clicking, switching and strafing.", notes: ["Most damage in Apex comes from staying on one target. Put your effort into the tracking block."], parts: [
                ("Tracking", "The core of the game.", [("carousel", 2), ("b.groundswell", 4), ("b.threadline", 3), ("pointblank", 3), ("hopscotch", 3), ("chimney", 2)]),
                ("Clicking", "Wingman, shotguns and marksman rifles.", [("twotap", 3), ("b.flutter", 3), ("swingshot", 3)]),
                ("Switching", "Third parties.", [("b.anchor", 3), ("brawl", 3)]),
                ("Strafing", "", [("duel", 4), ("wideswing", 2)])]),
            Template(id: "game.apex.track", name: "Tracking focus", blurb: "Every range and strafe pattern, on the ground and in the air.", notes: ["Range changes how the same strafe feels. Adjust your grip, not your sensitivity."], parts: [
                ("Smooth", "", [("carousel", 2), ("b.threadline", 4), ("thinline", 3)]), ("Mid range", "", [("longstrides", 3), ("quickfeet", 3), ("b.groundswell", 4)]),
                ("Close range", "", [("pointblank", 4), ("hopscotch", 3)]), ("Up and down", "Jump pads and high ground.", [("chimney", 3), ("kite", 3), ("b.marble", 3)])]),
            Template(id: "game.apex.click", name: "Clicking focus", blurb: "For the Wingman, shotguns and snipers.", notes: ["Track, then click. With high damage per shot, one good shot beats three quick ones."], parts: [
                ("Reading", "", [("b.flutter", 4), ("b.freight", 4)]), ("Heads", "", [("twotap", 4), ("headcount", 4)]), ("Jumps", "", [("airshot", 4), ("b.popper", 3)]), ("Up close", "", [("swingshot", 4)]), ("Moving", "", [("wideswing", 4)])]),
            Template(id: "game.apex.switch", name: "Switching focus", blurb: "Finish one player, then get to the next.", notes: ["Armour makes kills slow. Treat every swap as the start of a tracking scenario."], parts: [
                ("Hold", "", [("b.anchor", 5), ("escort", 4)]), ("Dodge", "", [("b.scatter", 4), ("brawl", 4), ("leapfrog", 3)]), ("Wide", "", [("b.relay", 4), ("aboutface", 3)]), ("Moving", "", [("strafeswitch", 4)])]),
            Template(id: "game.apex.strafe", name: "Strafe aim focus", blurb: "Independent hands. Ignore the scores here.", notes: ["Change your strafe at different times from the target.", "If your aim jerks each time you press a key, slow the keys down first."], parts: [
                ("One thing at a time", "The target holds still and you do not.", [("counterpoint", 4), ("runandgun", 3)]), ("Both moving", "", [("duel", 5), ("airraid", 4)]), ("Shoot and swap", "", [("wideswing", 4), ("strafeswitch", 4)])])]),
        Game(id: "cod", name: "Call of Duty and Battlefield", needs: "Fast kills, snap aim and enemies on every side.", fov: nil, lists: [
            Template(id: "game.cod.warm", name: "Warm-up", blurb: "Eight runs to get your snap aim going.", notes: [], parts: [("Warm-up", "", [("gridlock", 1), ("spraytransfer", 1), ("aboutface", 1), ("roundup", 1), ("juke", 1), ("peek", 1), ("crosswalk", 1), ("onetap", 1)])]),
            Template(id: "game.cod.full", name: "Full routine", blurb: "Turn, snap, kill, and turn again.", notes: ["Kills are quick, so the flick matters more than the tracking.", "Aim for the chest first and let recoil carry you up."], parts: [
                ("Turn and shoot", "", [("aboutface", 4), ("b.relay", 4)]), ("Quick kills", "", [("b.pips", 4), ("spraytransfer", 4)]), ("Snap aim", "", [("b.quartet", 4), ("peek", 3), ("onetap", 3)]), ("Runners", "", [("longstrides", 3), ("b.groundswell", 3)])])]),
        Game(id: "warzone", name: "Warzone", needs: "Longer fights at longer range, plus snipers.", fov: nil, lists: [
            Template(id: "game.warzone.full", name: "Full routine", blurb: "Armour means more tracking. Range means smaller targets.", notes: ["At range, small and calm wins. Up close, big and early wins."], parts: [
                ("Tracking", "", [("carousel", 2), ("longstrides", 4), ("b.threadline", 4)]), ("Squads", "", [("b.anchor", 4), ("escort", 3), ("b.scatter", 3)]), ("Snipers", "", [("longshot", 3), ("headcount", 4)]), ("Up close", "", [("b.groundswell", 3), ("duel", 3)])])]),
        Game(id: "siege", name: "Rainbow Six Siege", needs: "Tight angles, one-shot headshots and very little movement.", fov: nil, lists: [
            Template(id: "game.siege.full", name: "Full routine", blurb: "Hold, react, hit the head.", notes: ["Heads always kill. Give up speed for certainty.", "Peek, shoot, reset. Treat each target as its own round."], parts: [
                ("Steady", "", [("thinline", 4), ("heartbeat", 3)]), ("Angles", "", [("greenlight", 2), ("peek", 5), ("signals", 3)]), ("Heads", "", [("onetap", 5), ("headline", 3)]), ("Micro", "", [("b.quartet", 4), ("pinprick", 3)]), ("Transfer", "", [("spraytransfer", 4)])])]),
        Game(id: "fortnite", name: "Fortnite", needs: "Shotgun timing, jumping targets and smooth tracking.", fov: 80, lists: [
            Template(id: "game.fortnite.full", name: "Full routine", blurb: "Track with the rifle, time the shotgun, follow the jumps.", notes: ["With a shotgun, wait for the crosshair to cross the body. Do not click early."], parts: [
                ("Smooth", "", [("glide", 3), ("b.ribbon", 4)]), ("Shotgun", "", [("swingshot", 5), ("airshot", 4)]), ("Swaps", "", [("b.relay", 3), ("spraytransfer", 3)]), ("Flicks", "", [("b.broadside", 4), ("twostep", 3)]), ("Jumps", "", [("hopscotch", 4), ("b.popper", 3)])])]),
        Game(id: "destiny", name: "Destiny 2", needs: "Precision hits, snipers and floaty jumps.", fov: nil, lists: [
            Template(id: "game.destiny.full", name: "Full routine", blurb: "Heads at range, then close fights in the air.", notes: ["Follow the head between shots so the next one is already lined up."], parts: [
                ("Heads", "", [("headcount", 4), ("twotap", 4), ("headline", 3)]), ("Snipers", "", [("peek", 4), ("longshot", 3)]), ("Tracking", "", [("b.threadline", 3), ("hopscotch", 3)]), ("Close", "", [("swingshot", 4), ("airshot", 4)]), ("Swaps", "", [("b.anchor", 4)])])]),
        Game(id: "finals", name: "The Finals", needs: "High health, constant movement and fights from every side.", fov: nil, lists: [
            Template(id: "game.finals.full", name: "Full routine", blurb: "Stay on target for a whole kill, then turn to the next team.", notes: ["Kills take long, so smoothness pays more than speed."], parts: [
                ("Tracking", "", [("b.groundswell", 4), ("hopscotch", 3), ("pointblank", 3)]), ("Long kills", "", [("b.anchor", 4), ("escort", 4), ("brawl", 3)]), ("Turning", "", [("aboutface", 4)]), ("Moving", "", [("duel", 4), ("strafeswitch", 3)])])]),
        Game(id: "splitgate", name: "Splitgate", needs: "Air fights and sudden angles.", fov: nil, lists: [
            Template(id: "game.splitgate.full", name: "Full routine", blurb: "Flyers, wide turns and quick switches.", notes: [], parts: [
                ("Air", "", [("b.cloudburst", 4), ("airshot", 4), ("b.aloft", 3)]), ("Turns", "", [("aboutface", 4), ("carousel", 2)]), ("Swaps", "", [("b.scatter", 4), ("floodgate", 3)]), ("Ground", "", [("b.groundswell", 4), ("duel", 3)])])]),
        Game(id: "arena", name: "Quake and Diabotical", needs: "Lightning gun tracking, railgun flicks and dodging.", fov: nil, lists: [
            Template(id: "game.arena.full", name: "Full routine", blurb: "Beam, rail and rocket range.", notes: ["For rail, swing with the target and click as you pass through."], parts: [
                ("Beam", "", [("b.groundswell", 4), ("longstrides", 3), ("pointblank", 4), ("hopscotch", 3)]), ("Rail", "", [("skeet", 4), ("b.popper", 4), ("crosswalk", 3)]), ("Turns", "", [("carousel", 2), ("aboutface", 3)]), ("Dodging", "", [("duel", 4), ("airraid", 3)])]),
            Template(id: "game.arena.lg", name: "Beam duel", blurb: "Dodge and track at the same time. Pure one on one.", notes: ["Mirroring makes tracking easier and makes you easier to hit. Break it on purpose."], parts: [
                ("Warm-up", "", [("carousel", 1), ("counterpoint", 3)]), ("Duel", "", [("duel", 6), ("airraid", 4)]), ("Pin", "", [("pointblank", 5), ("quickfeet", 4)])])]),
    ]

    static let weaknesses: [Template] = [
        Template(id: "skill.fundamentals", name: "Fundamentals", blurb: "All nine skills in one session, for days when you want a bit of everything.", notes: ["One run to warm up, then two on the benchmark scenario: one to feel it, one to beat it."], parts: [
            ("Clicking", "", [("sixfold", 1), ("b.quartet", 2), ("driftwood", 1), ("b.flutter", 2), ("conveyor", 1), ("b.freight", 2)]),
            ("Tracking", "", [("glide", 1), ("b.threadline", 2), ("juke", 1), ("b.groundswell", 2), ("undertow", 1), ("b.throttle", 2)]),
            ("Switching", "", [("roundup", 1), ("b.pips", 2), ("hydra", 1), ("b.scatter", 2), ("steadyhand", 1), ("b.anchor", 2)])]),
        Template(id: "skill.warm", name: "Quick warm-up", blurb: "Five minutes, one run of each basic skill.", notes: [], parts: [("Warm-up", "", [("gridlock", 1), ("sixfold", 1), ("glide", 1), ("juke", 1), ("roundup", 1)])]),
        Template(id: "skill.overflick", name: "Stop overflicking", blurb: "For when your crosshair flies past the target.", notes: ["Stop short on purpose, then finish with a small nudge.", "Loosen your grip before each run. Most overflicks come from tension.", "Accuracy first. Speed returns by itself."], parts: [
            ("Stop short", "Land in front of the target, then correct.", [("b.quartet~sweep", 2), ("homeward", 3), ("b.quartet", 4)]), ("Correct", "", [("pinprick", 4), ("b.quartet~small", 3)]), ("Bring back speed", "", [("b.broadside~speed", 3), ("b.broadside", 3)])]),
        Template(id: "skill.smooth", name: "Smoothness and precision", blurb: "For shaky or jumpy tracking.", notes: ["Go at the speed where the line is smooth, even if the score drops.", "Breathe. Held breath shows up as jitter."], parts: [
            ("Slow and clean", "", [("b.threadline~precision", 4), ("b.ribbon~precision", 4)]), ("Long lines", "", [("pendulum", 3), ("infinity", 3), ("carousel", 3)]), ("Thin", "", [("thinline", 5), ("b.ribbon~small", 4)])]),
        Template(id: "skill.react", name: "Reading and reacting", blurb: "For targets that lose you when they turn.", notes: ["You will always be a little late. Practise the catch-up, not the guess."], parts: [
            ("Turns", "", [("longstrides", 3), ("juke", 4), ("b.groundswell~reactive", 4)]), ("Air", "", [("ricochet", 4), ("b.aloft~reactive", 4)]), ("Chaos", "", [("quickfeet", 4), ("blinkstep", 3)])]),
        Template(id: "skill.fast", name: "Switching speed", blurb: "Five one-minute scenarios, played five times.", notes: ["Go too fast on purpose for the first two rounds, then clean it up."], parts:
            (1...5).map { ("Round \($0)", "", [("b.pips~still", 1), ("b.pips~speed", 1), ("dominoes", 1), ("b.switchboard~speed", 1), ("b.relay~still", 1)]) }),
        Template(id: "skill.micro", name: "Micro-corrections", blurb: "For missing by a hair.", notes: ["Move from your fingertips and keep your arm still."], parts: [
            ("Still", "", [("pinprick", 4), ("b.quartet~small", 4)]), ("Moving", "", [("microshift", 4), ("b.lanterns~small", 4)]), ("Far", "", [("longshot", 4), ("onetap", 4)])]),
        Template(id: "skill.timing", name: "Click timing", blurb: "For clicking early or late on moving targets.", notes: ["Watch the target reach your crosshair, not your crosshair reach the target."], parts: [
            ("Locked view", "Only your finger moves.", [("crossing", 4)]), ("Straight lines", "", [("conveyor", 4), ("b.lanterns", 4), ("b.freight", 4)]), ("Arcs", "", [("geyser", 3), ("b.popper", 4)])]),
        Template(id: "skill.vertical", name: "Vertical aim", blurb: "For high ground, jumps and flyers.", notes: ["Pull with your fingers for down, push for up. Your wrist barely helps."], parts: [
            ("Flicks", "", [("skyline", 5)]), ("Tracking", "", [("chimney", 5), ("kite", 4), ("b.cloudburst", 4)]), ("Jumps", "", [("b.fiveball", 4), ("airshot", 4)])]),
        Template(id: "skill.wide", name: "Wide angles", blurb: "For big turns and flanks.", notes: ["Start the turn with your arm. If you run out of pad, lift early, not at the end."], parts: [
            ("Turn", "", [("longarm", 4), ("carousel", 3)]), ("Swap", "", [("crossfire", 4), ("aboutface", 5), ("b.switchboard", 4)]), ("Flick", "", [("trine", 3), ("b.broadside", 4)])]),
        Template(id: "skill.strafe", name: "Strafe aim", blurb: "Hands that work independently. Do not play for score.", notes: ["Hold a strafe longer than feels natural.", "Change direction at a different moment from the target."], parts: [
            ("Still target", "", [("counterpoint", 5)]), ("Click", "", [("runandgun", 4), ("stopandpop", 4)]), ("Both moving", "", [("duel", 5), ("wideswing", 3), ("airraid", 4)])]),
        Template(id: "skill.reaction", name: "Reaction and focus", blurb: "Short and intense. Play it fresh, not tired.", notes: ["If your times get worse, stop. Fatigue is not training."], parts: [("React", "", [("greenlight", 3), ("peekaboo", 4), ("pressure", 3), ("signals", 3), ("peek", 3)])]),
    ]
}

/// What has been done in each playlist, what was finished, and the player's own playlists.
struct TrainingLog: Codable, Equatable {
    struct Progress: Codable, Equatable { var day: String; var done: [Int]; var skipped: [Int] = [] }
    struct Finished: Codable, Equatable { var id: String, name: String, date: Date, runs: Int }
    var progress: [String: Progress] = [:]
    var finished: [Finished] = []
    var mine: [Playlist] = []
    /// Levels chosen by hand. Anything missing follows the player's rank.
    var levels: [String: Int] = [:]
    var length: Program.Length = .full

    /// A training day runs until 4 in the morning.
    static func day(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d.addingTimeInterval(-4 * 3600)); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    /// 0 is Monday.
    static func weekday(_ d: Date = Date()) -> Int { (Calendar.current.component(.weekday, from: d.addingTimeInterval(-4 * 3600)) + 5) % 7 }
    static func weekStart(_ d: Date = Date()) -> Date {
        let c = Calendar.current, s = c.startOfDay(for: d.addingTimeInterval(-4 * 3600)); return c.date(byAdding: .day, value: -weekday(d), to: s)!.addingTimeInterval(4 * 3600)
    }
    /// Runs done per item. Built-in playlists start fresh every day; your own do too.
    func done(_ p: Playlist) -> [Int] {
        guard let g = progress[p.id], g.day == Self.day(), g.done.count == p.items.count else { return Array(repeating: 0, count: p.items.count) }
        return g.done
    }
    func skipped(_ p: Playlist) -> Set<Int> { guard let g = progress[p.id], g.day == Self.day(), g.done.count == p.items.count else { return [] }; return Set(g.skipped) }
    func left(_ p: Playlist) -> Int { let d = done(p), k = skipped(p); return p.items.enumerated().reduce(0) { $0 + (k.contains($1.offset) ? 0 : max(0, $1.element.runs - d[$1.offset])) } }
    /// The first unfinished item at or after `from`, wrapping round.
    func next(_ p: Playlist, from: Int = 0) -> Int? {
        let d = done(p), k = skipped(p), n = p.items.count
        return (0..<n).map { ($0 + from) % n }.first { !k.contains($0) && d[$0] < p.items[$0].runs }
    }
    mutating func mark(_ p: Playlist, _ i: Int) { var d = done(p); d[i] += 1; progress[p.id] = Progress(day: Self.day(), done: d, skipped: Array(skipped(p).subtracting([i]))) }
    mutating func skip(_ p: Playlist, _ i: Int) { progress[p.id] = Progress(day: Self.day(), done: done(p), skipped: Array(skipped(p).union([i])).sorted()) }
    mutating func reset(_ p: Playlist) { progress[p.id] = nil }
    /// Day themes finished this week, by index.
    func week(_ now: Date = Date()) -> Set<Int> {
        let s = Self.weekStart(now)
        return Set(finished.filter { $0.date >= s }.compactMap { f in Program.days.firstIndex { f.id.hasPrefix("daily.\($0.id).") } })
    }

    private static let url = Store.dir.appendingPathComponent("training.json")
    static func load() -> TrainingLog {
        guard let d = try? Data(contentsOf: url) else { return TrainingLog() }
        if let l = Store.merged(TrainingLog(), with: d) { return l }
        try? FileManager.default.copyItem(at: url, to: Store.dir.appendingPathComponent("training.unreadable.json")); return TrainingLog()
    }
    func save() {
        var c = self; let day = Self.day(); c.progress = progress.filter { $0.value.day == day }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try? e.encode(c).write(to: Self.url, options: .atomic)
    }
}

/// Playlists as text, to send to a friend.
enum ShareCode {
    private struct Payload: Codable { var n: String; var b: String; var s: [PlaySection]; var c: [ScenarioSpec] }
    static let prefix = "FOVEA1-"
    static func make(_ p: Playlist, custom: [ScenarioSpec]) -> String {
        let used = Set(p.items.map(\.id))
        guard let d = try? JSONEncoder().encode(Payload(n: p.name, b: p.blurb, s: p.sections, c: custom.filter { used.contains($0.id) })), let z = try? (d as NSData).compressed(using: .zlib) else { return "" }
        return prefix + z.base64EncodedString()
    }
    /// Reads a code from someone else, so everything in it is checked and limited.
    static func read(_ code: String) -> (Playlist, [ScenarioSpec])? {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(prefix), t.count < 200_000, let z = Data(base64Encoded: String(t.dropFirst(prefix.count))), let d = try? (z as NSData).decompressed(using: .zlib), d.count < 2_000_000,
              let p = try? JSONDecoder().decode(Payload.self, from: d as Data) else { return nil }
        let specs = p.c.prefix(50).filter { $0.id.hasPrefix("lab-") }.map(\.safe)
        let known = Set(specs.map(\.id))
        let sections = p.s.prefix(30).map { s in
            PlaySection(title: String(s.title.prefix(60)), items: s.items.prefix(100).filter { known.contains($0.id) || Catalog.byId[$0.id] != nil }.map { PlayItem(id: $0.id, tier: min(max($0.tier, 0), 5), runs: min(max($0.runs, 1), 20)) }, note: String(s.note.prefix(200)))
        }.filter { !$0.items.isEmpty }
        guard !sections.isEmpty else { return nil }
        return (Playlist(id: "my.\(UUID().uuidString.prefix(8))", name: String(p.n.prefix(60)), blurb: String(p.b.prefix(200)), sections: Array(sections)), Array(specs))
    }
}
extension ScenarioSpec {
    /// The same scenario with every number inside playable limits.
    var safe: ScenarioSpec {
        var s = self
        func c(_ v: Float, _ a: Float, _ b: Float) -> Float { v.isFinite ? min(max(v, a), b) : a }
        s.name = String(name.prefix(60)); s.id = String(id.prefix(60)); s.tier = min(max(tier, 0), 4); s.duration = duration.isFinite ? min(max(duration, 10), 600) : 60
        s.count = min(max(count, 1), 16); s.size = c(size, 0.3, 20); s.hp = c(hp, 0, 20); s.life = c(life, 0, 30); s.dist = c(dist, 4, 60); s.distSpread = c(distSpread, 0, 0.6)
        s.yaw = c(yaw, 1, 180); s.pitchLo = c(pitchLo, -45, 40); s.pitchHi = max(c(pitchHi, -40, 70), s.pitchLo + 1); s.delay = c(delay, 0, 10); s.delayVar = c(delayVar, 0, 10)
        s.sepMin = c(sepMin, 0, 90); s.sepMax = max(c(sepMax, 0, 180), s.sepMin); s.cols = min(max(cols, 1), 12); s.rows = min(max(rows, 1), 12); s.speed = c(speed, 0, 300); s.speedVar = c(speedVar, 0, 0.9)
        s.turnLo = c(turnLo, 0.05, 10); s.turnHi = max(c(turnHi, 0.05, 10), s.turnLo + 0.01); s.accel = c(accel, 0, 4000); s.vertical = c(vertical, 0, 2); s.jump = c(jump, 0, 4); s.decoys = min(max(decoys, 0), 8); s.regen = c(regen, 0, 10)
        return s
    }
}
