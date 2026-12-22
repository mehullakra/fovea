import Foundation
import simd

struct Vertex { var p: SIMD4<Float>; var n: SIMD4<Float> }   // p.w: capsule end (0 or 1)

enum Meshes {
    static func icosa() -> ([V3], [(Int, Int, Int)]) {
        let t: Float = 1.61803399
        let v = [V3(-1,t,0),V3(1,t,0),V3(-1,-t,0),V3(1,-t,0),V3(0,-1,t),V3(0,1,t),V3(0,-1,-t),V3(0,1,-t),V3(t,0,-1),V3(t,0,1),V3(-t,0,-1),V3(-t,0,1)].map(simd_normalize)
        let f = [(0,11,5),(0,5,1),(0,1,7),(0,7,10),(0,10,11),(1,5,9),(5,11,4),(11,10,2),(10,7,6),(7,1,8),(3,9,4),(3,4,2),(3,2,6),(3,6,8),(3,8,9),(4,9,5),(2,4,11),(6,2,10),(8,6,7),(9,8,1)]
        return (v, f)
    }
    private static func flat(_ tris: [[V3]]) -> [Vertex] {
        tris.flatMap { t -> [Vertex] in
            var n = simd_normalize(simd_cross(t[1] - t[0], t[2] - t[0])), t = t
            if simd_dot(n, t[0] + t[1] + t[2]) < 0 { n = -n; t.swapAt(1, 2) }
            return t.map { Vertex(p: SIMD4($0, 0), n: SIMD4(n, 0)) }
        }
    }
    /// Sphere split at the equator; the vertex shader slides the halves apart to make capsules.
    static func capsule(_ seg: Int = 40, _ rings: Int = 12) -> [Vertex] {
        var o: [Vertex] = []
        func v(_ i: Int, _ j: Int, _ end: Float) -> Vertex {
            // j: 0 at bottom pole ... rings at equator (bottom half), mirrored for the top half
            let a = Float(i) / Float(seg) * 2 * .pi
            let e = Float(j) / Float(rings) * .pi / 2
            let y = end == 0 ? -cosf(e) : cosf(e), c = sinf(e)
            let n = V3(cosf(a) * c, y, sinf(a) * c)
            return Vertex(p: SIMD4(n, end), n: SIMD4(n, 0))
        }
        func quad(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ d: Vertex) { o += [a, b, c, a, c, d] }
        for i in 0..<seg {
            for j in 0..<rings {
                quad(v(i, j, 0), v(i + 1, j, 0), v(i + 1, j + 1, 0), v(i, j + 1, 0))
                quad(v(i + 1, j, 1), v(i, j, 1), v(i, j + 1, 1), v(i + 1, j + 1, 1))
            }
            quad(v(i, rings, 0), v(i + 1, rings, 0), v(i + 1, rings, 1), v(i, rings, 1))
        }
        // Consistent outward winding.
        for k in stride(from: 0, to: o.count, by: 3) {
            func w(_ q: Vertex) -> V3 { V3(q.p.x, q.p.y + q.p.w, q.p.z) }
            let a = w(o[k]), b = w(o[k + 1]), c = w(o[k + 2])
            let m = o[k].n + o[k + 1].n + o[k + 2].n
            if simd_dot(simd_cross(b - a, c - a), V3(m.x, m.y, m.z)) < 0 { o.swapAt(k + 1, k + 2) }
        }
        return o
    }
    static func solid(_ s: TargetShape) -> [Vertex] {
        let R = Solid.make(s).scale
        switch s {
        case .sphere: return capsule()
        case .cube:
            var t: [[V3]] = []
            for ax in 0..<3 { for sg: Float in [-1, 1] {
                func c(_ u: Float, _ v: Float) -> V3 { var p = V3(); p[ax] = sg; p[(ax + 1) % 3] = u; p[(ax + 2) % 3] = v; return p * R }
                t.append([c(-1, -1), c(1, -1), c(1, 1)]); t.append([c(-1, -1), c(1, 1), c(-1, 1)])
            } }
            return flat(t)
        case .diamond:
            var t: [[V3]] = []
            for x: Float in [-1, 1] { for y: Float in [-1, 1] { for z: Float in [-1, 1] { t.append([V3(x, 0, 0) * R, V3(0, y, 0) * R, V3(0, 0, z) * R]) } } }
            return flat(t)
        case .gem:
            let (v, f) = icosa(); return flat(f.map { [v[$0.0] * R, v[$0.1] * R, v[$0.2] * R] })
        case .disc, .hex:
            let n = s == .hex ? 6 : 64, h: Float = s == .hex ? 0.22 : 0.06
            var t: [[V3]] = []
            for i in 0..<n {
                let a = Float(i) / Float(n) * 2 * .pi, b = Float(i + 1) / Float(n) * 2 * .pi
                let p = V3(cosf(a) * R, sinf(a) * R, 0), q = V3(cosf(b) * R, sinf(b) * R, 0), z = V3(0, 0, h)
                t.append([z, p + z, q + z]); t.append([-z, p - z, q - z]); t.append([p + z, p - z, q - z]); t.append([p + z, q - z, q + z])
            }
            return flat(t)
        }
    }
}
