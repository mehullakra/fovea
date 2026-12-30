import SwiftUI

enum UI { static var k: CGFloat = 1 }
/// Every dimension goes through `S`, so the interface is laid out at native size on any display.
func S(_ x: CGFloat) -> CGFloat { (x * UI.k * 2).rounded() / 2 }

extension Color {
    init(_ c: RGB) { self.init(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b)) }
    static let ink = Color(RGB(0x0E0F11)), panel = Color(RGB(0x16181B)), raised = Color(RGB(0x1F2226)), line = Color(RGB(0x2B2F35))
    static let text = Color(RGB(0xEDEAE3)), dim = Color(RGB(0x9A9DA3)), faint = Color(RGB(0x6B6F76)), accent = Color(RGB(0xFF5A36))
    static func rank(_ i: Int) -> Color { Color(Rank.colors[max(0, min(Rank.top, i))]) }
    static let star = Color(RGB(0xE9C25A)), good = Color(RGB(0x6FC3A7))
}
extension Font {
    static func ui(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: S(s), weight: w) }
    static func num(_ s: CGFloat, _ w: Font.Weight = .semibold) -> Font { .system(size: S(s), weight: w).monospacedDigit() }
    static func title(_ s: CGFloat) -> Font { let f = Font.system(size: S(s), weight: .bold); if #available(macOS 13, *) { return f.width(.expanded) }; return f }
}
/// Stand-ins for SwiftUI features that older macOS versions lack.
extension View {
    @ViewBuilder func watch<V: Equatable>(_ v: V, _ f: @escaping (V) -> Void) -> some View {
        if #available(macOS 14, *) { onChange(of: v) { _, n in f(n) } } else { onChange(of: v, perform: f) }
    }
    @ViewBuilder func plainScrolling() -> some View { if #available(macOS 13, *) { scrollIndicators(.never) } else { self } }
}
func fmt(_ x: Double) -> String { x.isFinite ? Int(x.rounded()).formatted(.number.grouping(.automatic)) : "0" }

struct Mark: View {
    var body: some View {
        Canvas { c, s in
            let r = s.width / 2, m = CGPoint(x: r, y: r)
            for (i, k) in [1.0, 0.66].enumerated() { c.stroke(Path(ellipseIn: CGRect(x: m.x - r * k + 1, y: m.y - r * k + 1, width: r * k * 2 - 2, height: r * k * 2 - 2)), with: .color(.text.opacity(i == 0 ? 0.9 : 0.45)), lineWidth: s.width * 0.07) }
            let d = r * 0.27; c.fill(Path(ellipseIn: CGRect(x: m.x - d, y: m.y - d, width: d * 2, height: d * 2)), with: .color(.accent))
        }
    }
}

struct Press: ButtonStyle {
    enum Kind { case primary, normal, quiet }
    var kind: Kind = .normal, big = false
    @Local private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(big ? 16 : 13.5, .semibold))
            .padding(.horizontal, S(big ? 24 : 14)).padding(.vertical, S(big ? 13 : 8))
            .foregroundStyle(kind == .primary ? Color.ink : Color.text)
            .background(RoundedRectangle(cornerRadius: S(8)).fill(kind == .primary ? Color.accent : (kind == .quiet ? Color.clear : Color.raised)).brightness(over ? 0.06 : 0))
            .opacity(c.isPressed ? 0.75 : 1).contentShape(Rectangle()).onHover { over = $0 }
    }
}

struct Seg<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var sel: T
    var fill = true
    var body: some View {
        HStack(spacing: S(2)) {
            ForEach(items, id: \.0) { i in
                Button { sel = i.0 } label: {
                    Text(i.1).font(.ui(12.5, .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: fill ? .infinity : nil).padding(.vertical, S(7)).padding(.horizontal, S(fill ? 4 : 12))
                        .foregroundStyle(sel == i.0 ? Color.ink : Color.dim)
                        .background(RoundedRectangle(cornerRadius: S(6)).fill(sel == i.0 ? Color.text : Color.clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(S(3)).background(RoundedRectangle(cornerRadius: S(8)).fill(Color.raised))
    }
}

/// Wrapping chips for longer option lists.
struct Chips<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var sel: T
    var min: CGFloat = 92
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: S(min)), spacing: S(6))], spacing: S(6)) {
            ForEach(items, id: \.0) { i in
                Button { sel = i.0 } label: {
                    Text(i.1).font(.ui(12.5, .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).padding(.vertical, S(8)).padding(.horizontal, S(4))
                        .foregroundStyle(sel == i.0 ? Color.ink : Color.text)
                        .background(RoundedRectangle(cornerRadius: S(6)).fill(sel == i.0 ? Color.text : Color.raised)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}

struct Slide: View {
    let label: String
    @Binding var v: Double
    let range: ClosedRange<Double>
    var step: Double = 0, text: (Double) -> String = { String(format: "%.1f", $0) }
    var body: some View {
        VStack(alignment: .leading, spacing: S(6)) {
            HStack { Text(label).font(.ui(13)).foregroundStyle(Color.dim); Spacer(); Text(text(v)).font(.num(13, .medium)).foregroundStyle(Color.text) }
            GeometryReader { g in
                let w = g.size.width, r = S(7), f = CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound)), x = r + (w - 2 * r) * min(max(f, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.line).frame(height: S(4)); Capsule().fill(Color.accent).frame(width: x, height: S(4))
                    Circle().fill(Color.text).frame(width: r * 2, height: r * 2).offset(x: x - r)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                        var n = range.lowerBound + Double(min(max((d.location.x - r) / (w - 2 * r), 0), 1)) * (range.upperBound - range.lowerBound)
                        if step > 0 { n = (n / step).rounded() * step }
                        v = min(max(n, range.lowerBound), range.upperBound)
                    })
            }.frame(height: S(18))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(text(v))
        .accessibilityAdjustableAction { d in let s = step > 0 ? step : (range.upperBound - range.lowerBound) / 20; v = min(max(v + (d == .increment ? s : -s), range.lowerBound), range.upperBound) }
    }
}
extension Binding where Value == Float { var d: Binding<Double> { Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Float($0) }) } }
extension Binding where Value == Int { var d: Binding<Double> { Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int($0.rounded()) }) } }

struct Flip: View {
    let label: String
    @Binding var on: Bool
    var note: String? = nil
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: S(12)) {
                VStack(alignment: .leading, spacing: S(2)) { Text(label).font(.ui(13)).foregroundStyle(Color.text); if let n = note { Text(n).font(.ui(11.5)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true) } }
                Spacer()
                ZStack(alignment: on ? .trailing : .leading) { Capsule().fill(on ? Color.accent : Color.line).frame(width: S(34), height: S(20)); Circle().fill(Color.text).frame(width: S(16), height: S(16)).padding(.horizontal, S(2)) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Swatch: View {
    let label: String
    @Binding var c: RGB
    @Local private var open = false
    @Local private var hex = ""
    private var code: String { String(format: "%02X%02X%02X", Int(c.r * 255 + 0.5), Int(c.g * 255 + 0.5), Int(c.b * 255 + 0.5)) }
    static let palette: [UInt32] = [0xFF5A36, 0xE5342B, 0xFF3B6B, 0xFF8A3D, 0xFFB02E, 0xFFE14D, 0xB8F04A, 0x3DFF6E, 0x31D6C4, 0x29F3FF, 0x4E8DFF, 0x3F5BFF, 0x8B5CFF, 0xD05BFF, 0xF2EFE8, 0xFFFFFF, 0xC9CDD2, 0x7C8596, 0x4C535F, 0x2D3138, 0x212429, 0x101114, 0x0F3A6B, 0x12062E]
    var body: some View {
        Button { hex = code; open = true } label: {
            HStack { Text(label).font(.ui(13)).foregroundStyle(Color.dim); Spacer(); RoundedRectangle(cornerRadius: S(5)).fill(Color(c)).overlay(RoundedRectangle(cornerRadius: S(5)).stroke(Color.text.opacity(0.25))).frame(width: S(44), height: S(22)) }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        .popover(isPresented: $open) {
            VStack(spacing: S(10)) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(S(28)), spacing: S(6)), count: 6), spacing: S(6)) {
                    ForEach(Self.palette, id: \.self) { h in Button { c = RGB(h) } label: { RoundedRectangle(cornerRadius: S(5)).fill(Color(RGB(h))).overlay(RoundedRectangle(cornerRadius: S(5)).stroke(c == RGB(h) ? Color.text : Color.text.opacity(0.15), lineWidth: c == RGB(h) ? 2 : 1)).frame(width: S(28), height: S(28)) }.buttonStyle(.plain) }
                }
                HStack {
                    Text("#").foregroundStyle(Color.dim)
                    TextField("Hex", text: $hex).textFieldStyle(.roundedBorder).frame(width: S(90)).watch(hex) { h in
                        let s = h.replacingOccurrences(of: "#", with: "").uppercased()
                        if s.count == 6, s != code, let v = UInt32(s, radix: 16) { c = RGB(v) }
                    }
                    ColorPicker("", selection: Binding(get: { Color(c) }, set: { n in if let q = NSColor(n).usingColorSpace(.sRGB) { c = RGB(Float(q.redComponent), Float(q.greenComponent), Float(q.blueComponent)) } }), supportsOpacity: false).labelsHidden()
                }
            }.padding(S(14)).background(Color.panel)
        }
    }
}

struct Group2<C: View>: View {
    let title: String
    @ViewBuilder let content: C
    var body: some View { VStack(alignment: .leading, spacing: S(12)) { Text(title).font(.ui(15, .semibold)).foregroundStyle(Color.text); content }.frame(maxWidth: .infinity, alignment: .leading) }
}
struct Panel: ViewModifier { var pad: CGFloat = 20; func body(content: Content) -> some View { content.padding(S(pad)).background(RoundedRectangle(cornerRadius: S(12)).fill(Color.panel)) } }
extension View { func panel(_ p: CGFloat = 20) -> some View { modifier(Panel(pad: p)) } }

// MARK: scenario traces
/// Runs the real simulation for a few seconds and records where targets go.
struct Trace { var paths: [[SIMD2<Float>]] = [], dots: [SIMD3<Float>] = [], x: Float = 30, lo: Float = -15, hi: Float = 20, decoys: [SIMD3<Float>] = [] }
final class TraceStore: ObservableObject {
    static let shared = TraceStore()
    @Published private(set) var map: [ScenarioSpec: Trace] = [:]
    private var busy = Set<ScenarioSpec>()
    private let q = DispatchQueue(label: "trace", qos: .utility, attributes: .concurrent)
    func get(_ s: ScenarioSpec) -> Trace? {
        if let t = map[s] { return t }
        if busy.insert(s).inserted { q.async { let t = Self.make(s); DispatchQueue.main.async { self.map[s] = t; self.busy.remove(s) } } }
        return nil
    }
    static func make(_ s: ScenarioSpec) -> Trace {
        var t = Trace(), live: [Int: [SIMD2<Float>]] = [:], n = 0, seen = Set<Int>()
        let still = s.motion == .still
        _ = Bot.play(s, skill: 0.9, seed: 3, duration: still ? (s.score == .reaction ? 14 : 7) : (s.motion == .fall || s.motion == .toss ? 3 : s.count > 3 ? 1.6 : (s.type == .smooth ? 9 : 5))) { sim in
            n += 1
            for x in sim.targets where x.born <= sim.now {
                let p = SIMD2(x.yaw, sim.spec.body == .ball ? x.pitch : x.lift * 6), r = s.size / 2
                if seen.insert(x.id).inserted && (still || s.count > 1) { if x.decoy { t.decoys.append(SIMD3(p.x, p.y, r)) } else if t.dots.count < 26 { t.dots.append(SIMD3(p.x, p.y, r)) } }
                if !still && n % 4 == 0 {
                    if let l = live[x.id]?.last, abs(l.x - p.x) > 5 || abs(l.y - p.y) > 5 { t.paths.append(live[x.id]!); live[x.id] = [] }
                    live[x.id, default: []].append(p)
                }
            }
        }
        t.paths += live.values.filter { $0.count > 1 }
        t.x = max(min(s.yaw, 180) * 1.08, 16); t.lo = s.body == .ball ? s.pitchLo - s.size : -8; t.hi = s.body == .ball ? s.pitchHi + s.size : 12
        return t
    }
}
struct TraceView: View {
    let spec: ScenarioSpec
    var color: Color = .accent
    @ObservedObject private var store = TraceStore.shared
    var body: some View {
        let t = store.get(spec)
        Canvas { c, s in
            guard let t else { return }
            let k = min(s.width / CGFloat(t.x * 2), s.height / CGFloat(max(t.hi - t.lo, 24))) * 0.94, my = CGFloat(t.lo + t.hi) / 2
            func P(_ x: Float, _ y: Float) -> CGPoint { CGPoint(x: s.width / 2 + CGFloat(x) * k, y: s.height / 2 - (CGFloat(y) - my) * k) }
            for p in t.paths { var q = Path(); q.move(to: P(p[0].x, p[0].y)); for v in p.dropFirst() { q.addLine(to: P(v.x, v.y)) }; c.stroke(q, with: .color(color.opacity(0.55)), style: StrokeStyle(lineWidth: S(1.4), lineCap: .round, lineJoin: .round)) }
            func dot(_ p: CGPoint, _ r: CGFloat, _ f: Color) { c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(f)) }
            if t.paths.isEmpty || t.dots.count > 1 { for (i, d) in t.dots.enumerated() { dot(P(d.x, d.y), max(CGFloat(d.z) * k, S(1.6)), color.opacity(t.paths.isEmpty ? (i < max(spec.count, 1) ? 1 : 0.38) : 0.9)) } }
            for d in t.decoys.prefix(5) { dot(P(d.x, d.y), max(CGFloat(d.z) * k, S(1.6)), Color(RGB(0x4E8DFF)).opacity(0.7)) }
            for p in t.paths where t.dots.count <= 1 { if let l = p.last { dot(P(l.x, l.y), max(CGFloat(spec.size / 2) * k, S(2)), color) } }
        }
    }
}

struct LineChart: View {
    let v: [Double]
    var color: Color = .accent, guides: [(Double, Color)] = [], area = true, zero = true
    var body: some View {
        Canvas { c, s in
            guard v.count > 1 else { return }
            let hi = max(v.max()!, 1) * 1.06, lo = zero ? 0 : max(0, v.min()! - (v.max()! - v.min()!) * 0.4 - 1), sx = s.width / CGFloat(v.count - 1)
            func Y(_ x: Double) -> CGFloat { s.height * (1 - CGFloat((x - lo) / max(hi - lo, 1e-6))) }
            for g in guides where g.0 > lo && g.0 < hi { var p = Path(); p.move(to: CGPoint(x: 0, y: Y(g.0))); p.addLine(to: CGPoint(x: s.width, y: Y(g.0))); c.stroke(p, with: .color(g.1.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 4])) }
            var p = Path(); for (i, x) in v.enumerated() { let q = CGPoint(x: CGFloat(i) * sx, y: Y(x)); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
            if area { var a = p; a.addLine(to: CGPoint(x: s.width, y: s.height)); a.addLine(to: CGPoint(x: 0, y: s.height)); a.closeSubpath(); c.fill(a, with: .color(color.opacity(0.12))) }
            c.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: S(2), lineCap: .round, lineJoin: .round))
            if v.count < 40, !area || v.count < 12 { for (i, x) in v.enumerated() { let q = CGPoint(x: CGFloat(i) * sx, y: Y(x)), r = S(2.6); c.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(color)) } }
        }
    }
}
extension AimType {
    var color: Color {
        switch self {
        case .flick: return Color(RGB(0xFF7461)); case .dynamic: return Color(RGB(0xFFB95C)); case .linear: return Color(RGB(0xFF945A)); case .precision: return Color(RGB(0xF7D37A)); case .reaction: return Color(RGB(0xF2A0A0))
        case .smooth: return Color(RGB(0x5FD6B4)); case .reactive: return Color(RGB(0x45C4DA)); case .control: return Color(RGB(0x9CDB80)); case .strafe: return Color(RGB(0x86B8C9))
        case .speedSwitch: return Color(RGB(0xB692FF)); case .evasive: return Color(RGB(0xE78FE0)); case .stability: return Color(RGB(0x93A2FF))
        }
    }
}
extension AimGroup { var color: Color { switch self { case .clicking: return AimType.linear.color; case .tracking: return AimType.smooth.color; case .switching: return AimType.speedSwitch.color } } }

/// A rank as an eye: the filled arcs count its step within a difficulty, and the iris gains detail with each difficulty.
struct Badge: View {
    let rank: Int
    var size: CGFloat = 24
    var body: some View {
        Canvas { c, s in
            let m = CGPoint(x: s.width / 2, y: s.height / 2), R = s.width / 2, col = Color.rank(rank), step = rank == 0 ? 0 : (rank - 1) % 4 + 1, tier = rank == 0 ? -1 : (rank - 1) / 4
            for i in 0..<4 {
                var p = Path(); let a = -90.0 + Double(i) * 90 + 9; p.addArc(center: m, radius: R * 0.88, startAngle: .degrees(a), endAngle: .degrees(a + 72), clockwise: false)
                c.stroke(p, with: .color(i < step ? col : Color.line), style: StrokeStyle(lineWidth: R * 0.18, lineCap: .round))
            }
            func ring(_ r: CGFloat, _ w: CGFloat, _ o: Double) { c.stroke(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)), with: .color(col.opacity(o)), lineWidth: w) }
            if tier == 1 { ring(R * 0.52, R * 0.09, 0.75) }
            if tier == 2 { for i in 0..<8 { let a = Double(i) * .pi / 4; var p = Path(); p.move(to: CGPoint(x: m.x + cos(a) * R * 0.36, y: m.y + sin(a) * R * 0.36)); p.addLine(to: CGPoint(x: m.x + cos(a + 0.42) * R * 0.64, y: m.y + sin(a + 0.42) * R * 0.64)); c.stroke(p, with: .color(col.opacity(0.85)), style: StrokeStyle(lineWidth: R * 0.09, lineCap: .round)) } }
            let d = R * (tier == 0 ? 0.36 : 0.26); let dot = Path(ellipseIn: CGRect(x: m.x - d, y: m.y - d, width: d * 2, height: d * 2))
            if rank == 0 { c.stroke(dot, with: .color(.line), lineWidth: R * 0.09) } else { c.fill(dot, with: .color(col)) }
        }.frame(width: S(size), height: S(size)).accessibilityLabel(Rank.names[rank])
    }
}
struct StarRow: View {
    let n: Int
    var size: CGFloat = 9
    var body: some View { HStack(spacing: S(1.5)) { ForEach(0..<5, id: \.self) { i in Image(systemName: i < n ? "star.fill" : "star").font(.ui(size)).foregroundStyle(i < n ? Color.star : Color.line) } }.accessibilityElement(children: .ignore).accessibilityLabel("\(n) of 5 stars") }
}
/// What a score earned: a rank for benchmark scenarios, stars for the rest.
struct ScoreTag: View {
    let id: String, tier: Int, score: Double?
    var body: some View {
        if let v = score {
            if let th = Rank.thresholds(id, tier) { let k = th.filter { v >= Double($0) }.count, r = k == 0 ? 0 : tier * 4 + k; Text(k == 0 ? "Below \(Rank.names[tier * 4 + 1])" : Rank.names[r]).font(.ui(11.5, .semibold)).foregroundStyle(Color.rank(r)) }
            else if let n = Stars.of(id, tier, v) { StarRow(n: n) }
        }
    }
}
struct Meter: View {
    var v: Double, color: Color = .accent, height: CGFloat = 6
    var body: some View { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Color.line); if v > 0 { Capsule().fill(color).frame(width: max(g.size.width * min(v, 1), S(height))) } } }.frame(height: S(height)) }
}
/// Twelve steps from Iron to Fovea, filled by energy.
struct EnergyBar: View {
    let energy: Int
    var body: some View {
        HStack(spacing: S(4)) { ForEach(1...Rank.top, id: \.self) { r in Meter(v: Double(energy - (r - 1) * 100) / 100, color: .rank(r), height: 8).help("\(Rank.names[r]), \(r * 100) energy") } }
    }
}
struct TypeTag: View { let type: AimType; var full = false; var body: some View { HStack(spacing: S(6)) { Circle().fill(type.color).frame(width: S(7), height: S(7)); Text(full ? type.label : type.short).font(.ui(12)).foregroundStyle(Color.dim).lineLimit(1) } } }
struct Bullets: View { let v: [String]; var body: some View { VStack(alignment: .leading, spacing: S(8)) { ForEach(v, id: \.self) { t in HStack(alignment: .firstTextBaseline, spacing: S(9)) { Circle().fill(Color.accent).frame(width: S(4), height: S(4)).alignmentGuide(.firstTextBaseline) { $0.height + S(3) }; Text(t).font(.ui(13.5)).foregroundStyle(Color.text.opacity(0.88)).fixedSize(horizontal: false, vertical: true) } } } } }
struct SearchBox: View {
    @Binding var text: String
    var hint = "Search"
    var body: some View {
        HStack(spacing: S(8)) { Image(systemName: "magnifyingglass").font(.ui(12)).foregroundStyle(Color.faint); TextField(hint, text: $text).textFieldStyle(.plain).font(.ui(13.5)); if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.ui(12)).foregroundStyle(Color.faint) }.buttonStyle(.plain).help("Clear") } }
            .padding(.horizontal, S(12)).frame(height: S(34)).background(RoundedRectangle(cornerRadius: S(8)).fill(Color.raised))
    }
}
/// Selectable row for side lists.
struct SideRow<L: View>: View {
    let on: Bool, action: () -> Void
    @ViewBuilder let label: L
    @Local private var over = false
    var body: some View { Button(action: action) { label.padding(.horizontal, S(12)).padding(.vertical, S(9)).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: S(7)).fill(on ? Color.raised : (over ? Color.raised.opacity(0.5) : .clear))).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { over = $0 }.accessibilityAddTraits(on ? .isSelected : []) }
}
