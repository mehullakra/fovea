/// Compiled at launch by the GPU driver, so no Xcode or Metal toolchain is needed to build.
/// Arena style, material and pattern are function constants: each combination becomes its
/// own specialised pipeline with no per-pixel branching.
let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

constant int kStyle [[function_constant(0)]];
constant int kMat   [[function_constant(1)]];
constant int kPat   [[function_constant(2)]];

struct Frame {
    float4x4 viewProj;
    float4 cam;       // eye, time
    float4 right, up; // scaled by the half-FOV tangents
    float4 fwd;       // forward, radians per pixel
    float4 roomMin, roomMax;
    float4 wall, line, floorC, accent;
    float4 arena;     // tile metres, line metres, brightness, fog
    float4 arena2;    // corner shading, image aspect
    float4 hitC;      // rgb, opacity
    float4 outline;   // rgb, pixels
    float4 second;    // rgb, tint-by-health flag
    float4 viewport;  // w, h
};

// ------------------------------------------------------------------ noise
static float hash21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float hash31(float3 p) { p = fract(p * 0.1031); p += dot(p, p.yzx + 33.33); return fract((p.x + p.y) * p.z); }
static float noise2(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x), mix(hash21(i + float2(0, 1)), hash21(i + 1), f.x), f.y);
}
static float noise3(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    float a = mix(mix(hash31(i), hash31(i + float3(1,0,0)), f.x), mix(hash31(i + float3(0,1,0)), hash31(i + float3(1,1,0)), f.x), f.y);
    float b = mix(mix(hash31(i + float3(0,0,1)), hash31(i + float3(1,0,1)), f.x), mix(hash31(i + float3(0,1,1)), hash31(i + 1), f.x), f.y);
    return mix(a, b, f.z);
}
static float fbm3(float3 p, int n) { float s = 0, a = 0.5; for (int i = 0; i < n; i++) { s += a * noise3(p); p = p * 2.03 + 17.1; a *= 0.5; } return s; }

// ------------------------------------------------------------------ filtered patterns
static float gridAA(float2 uv, float2 w, float lw) {
    float2 dw = clamp(float2(lw), w, 0.5), aa = max(w, 1e-5) * 1.5;
    float2 g = 1 - abs(fract(uv) * 2 - 1);
    float2 l = smoothstep(dw + aa, dw - aa, g) * saturate(lw / dw);
    l = mix(l, float2(lw), saturate(w * 2 - 1));
    return mix(l.x, 1.0, l.y);
}
static float checkerAA(float2 p, float2 w) {
    w = max(w, 1e-4);
    float2 i = 2 * (abs(fract((p - 0.5 * w) * 0.5) - 0.5) - abs(fract((p + 0.5 * w) * 0.5) - 0.5)) / w;
    return 0.5 - 0.5 * i.x * i.y;
}
static float hexEdge(float2 p) {
    const float2 s = float2(1, 1.7320508);
    float2 a = fmod(abs(p) + 1000 * s, s) - s * 0.5, b = fmod(abs(p) + 1000 * s + s * 0.5, s) - s * 0.5;
    float2 g = dot(a, a) < dot(b, b) ? a : b; g = abs(g);
    return 0.5 - max(g.x, dot(g, float2(0.5, 0.8660254)));
}

struct BGOut { float4 pos [[position]]; float2 ndc; };
vertex BGOut bg_v(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2) * 2 - 1;
    return { float4(p, 1, 1), p };
}

constexpr sampler linRepeat(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
constexpr sampler linClamp(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));

fragment float4 bg_f(BGOut in [[stage_in]], constant Frame& f [[buffer(0)]],
                     texture2d<float> img [[texture(0)]], texturecube<float> sky [[texture(1)]]) {
    float3 rd = f.fwd.xyz + in.ndc.x * f.right.xyz + in.ndc.y * f.up.xyz, ro = f.cam.xyz;
    float3 dx = f.right.xyz * 2 / f.viewport.x, dy = f.up.xyz * 2 / f.viewport.y;
    float tile = f.arena.x, lw = f.arena.y, bright = f.arena.z, fog = f.arena.w;

    if (kStyle >= 10) {
        float3 c = sky.sample(linClamp, rd * float3(1, 1, -1)).rgb;
        if (kStyle != 11 && kStyle != 15 && rd.y < -1e-4) {
            float t = (f.roomMin.y - ro.y) / rd.y;
            float3 P = ro + rd * t, n = float3(0, 1, 0);
            float3 px = t * (dx - rd * (dx.y / rd.y)), py = t * (dy - rd * (dy.y / rd.y));
            float2 w = (abs(px.xz) + abs(py.xz)) / tile;
            float d = length(P - ro);
            float g = gridAA(P.xz / tile, w, lw * (kStyle == 12 ? 1.6 : 1.0) / tile);
            float3 base = f.floorC.rgb;
            float3 lineC = kStyle == 12 ? f.accent.rgb * 1.6 : mix(base, f.line.rgb, 0.5);
            float3 fl = mix(base, lineC, g);
            float3 hz = sky.sample(linClamp, normalize(float3(rd.x, 0.004, -rd.z)), level(3)).rgb;
            c = mix(hz, fl, exp(-d * (0.012 + 0.02 * fog)));
            (void)n;
        }
        return float4(c * bright, 1);
    }

    // Exit point from the inside of the room box.
    float3 t3 = max((f.roomMin.xyz - ro) / rd, (f.roomMax.xyz - ro) / rd);
    float t; int ax;
    if (t3.x < t3.y && t3.x < t3.z) { t = t3.x; ax = 0; } else if (t3.y < t3.z) { t = t3.y; ax = 1; } else { t = t3.z; ax = 2; }
    float3 P = ro + rd * t;
    // Exact ray differentials: pattern filtering stays stable, with no seams at the corners.
    float3 px = t * (dx - rd * (dx[ax] / rd[ax])), py = t * (dy - rd * (dy[ax] / rd[ax]));
    float3 q = P; q.y -= f.roomMin.y;
    float2 uv, w; float2 lo, hi;
    float3 dmin = P - f.roomMin.xyz, dmax = f.roomMax.xyz - P;
    if (ax == 0) { uv = q.zy; w = abs(px.zy) + abs(py.zy); lo = dmin.zy; hi = dmax.zy; }
    else if (ax == 1) { uv = q.xz; w = abs(px.xz) + abs(py.xz); lo = dmin.xz; hi = dmax.xz; }
    else { uv = q.xy; w = abs(px.xy) + abs(py.xy); lo = dmin.xy; hi = dmax.xy; }
    bool isFloor = ax == 1 && rd.y < 0, isCeil = ax == 1 && rd.y > 0;

    float3 base = isFloor ? f.floorC.rgb : f.wall.rgb, ink = f.line.rgb;
    float2 u = uv / tile, wu = w / tile; float l = lw / tile, wm = max(w.x, w.y) / tile;
    float3 c = base;
    if (kStyle == 1) c = mix(base, ink, gridAA(u, wu, l));
    else if (kStyle == 2) {
        c = mix(base, ink, gridAA(u * 4, wu * 4, l * 1.6) * 0.35);
        c = mix(c, ink, gridAA(u, wu, l * 1.3));
        float2 k = abs(fract(u + 0.5) - 0.5) * tile;               // registration marks
        c = mix(c, f.accent.rgb, smoothstep(0.16 + wm, 0.16, max(k.x, k.y)) * smoothstep(lw + w.x, lw, min(k.x, k.y)));
    }
    else if (kStyle == 3) c = mix(base, mix(base, ink, 0.75), checkerAA(u, wu));
    else if (kStyle == 4) { float d = length(fract(u * 2) - 0.5), r = clamp(l * 2.4, 0.06, 0.4); c = mix(base, ink, smoothstep(r + wm * 2, r - wm * 2, d) * saturate(1.4 - wm * 2)); }
    else if (kStyle == 5) { float e = hexEdge(u * 1.2); c = mix(base, ink, smoothstep(l * 0.8 + wm * 1.2, l * 0.8 - wm * 1.2, e)); }
    else if (kStyle == 6) {
        float2 b = u * float2(0.5, 1); b.x += 0.5 * fmod(floor(b.y), 2.0);
        float2 wb = wu * float2(0.5, 1); float h = hash21(floor(b) + float(ax) * 7.7);
        c = base * (0.86 + 0.28 * h);
        c = mix(c, ink, gridAA(b, wb, l * 0.8));
        c += f.accent.rgb * 0.5 * step(0.94, h) * (1 - gridAA(b, wb, 0.12));
    }
    else if (kStyle == 7) {
        float n = noise2(uv * 0.6) * 0.5 + noise2(uv * 2.7) * 0.3 + noise2(uv * 11.0) * 0.2 * saturate(1.5 - wm * tile * 8);
        c = base * (0.72 + 0.56 * n);
        c = mix(c, ink * 0.6, gridAA(u * 0.5, wu * 0.5, l * 0.3));
        float2 k = (fract(u) - 0.5) * tile; float d = length(k);
        c = mix(c, base * 0.35, smoothstep(0.07 + w.x, 0.07, d) * 0.8);
    }
    else if (kStyle == 8) { float s = (u.x + u.y) * 0.7071, ws = (wu.x + wu.y) * 0.7071; float g = abs(fract(s) - 0.5); c = mix(base, mix(base, ink, 0.6), smoothstep(0.25 - ws, 0.25 + ws, g)); }
    else if (kStyle == 9 && !isFloor && !isCeil) {
        float2 sz = lo + hi, v = lo / sz; v.y = 1 - v.y;
        if (ax == 0 ? rd.x < 0 : rd.z > 0) v.x = 1 - v.x;          // reads left to right from inside, on every wall
        float a = sz.x / sz.y, ia = f.arena2.y;                    // cover the wall, never stretch
        float2 k = a > ia ? float2(1, ia / a) : float2(a / ia, 1);
        c = img.sample(linClamp, (v - 0.5) * k + 0.5).rgb;
    }

    float face = ax == 0 ? 0.80 : (isCeil ? 0.62 : (isFloor ? 0.95 : 1.0));
    float2 e = exp(-lo * 0.8) + exp(-hi * 0.8);
    float ao = 1 - f.arena2.x * 0.75 * saturate(e.x + e.y);
    c *= mix(1.0, face, saturate(f.arena2.x * 1.4)) * ao;
    if (kStyle == 0) c = mix(c, base, 0.35);
    float d = t * length(rd);
    c = mix(f.wall.rgb * 0.35, c, exp(-d * fog * 0.045));
    // Half a step of noise hides banding in dark gradients.
    c += (hash21(in.pos.xy) - 0.5) / 510.0 * max(c, 0.02) * 6;
    return float4(c * bright, 1);
}

// ------------------------------------------------------------------ baked skies
struct SkyFace { float4 r, u, f; };
static float stars(float3 d, float n, float thr) {
    float3 p = d * n, c = floor(p); float h = hash31(c + 0.5);
    if (h < thr) return 0;
    float3 o = c + 0.5 + (float3(hash31(c + 3.1), hash31(c + 7.7), hash31(c + 1.9)) - 0.5) * 0.5;
    float s = length(cross(p, normalize(o)) ) ;
    float b = (h - thr) / (1 - thr);
    return smoothstep(0.16 + 0.1 * b, 0.0, s) * (0.35 + 0.65 * b);
}
fragment float4 sky_f(BGOut in [[stage_in]], constant SkyFace& s [[buffer(1)]], constant Frame& f [[buffer(0)]],
                      texture2d<float> img [[texture(0)]]) {
    float3 d = normalize(s.f.xyz + in.ndc.x * s.r.xyz + in.ndc.y * s.u.xyz);
    float3 top = f.wall.rgb, hor = f.line.rgb, low = f.floorC.rgb, acc = f.accent.rgb;
    float h = d.y; float3 c;
    if (kStyle == 10) {
        c = mix(hor, top, pow(saturate(h), 0.55));
        float3 sun = normalize(float3(-0.55, 0.42, -0.72));
        float m = saturate(dot(d, sun)); c += acc * (pow(m, 900.0) * 6 + pow(m, 24.0) * 0.18);
        if (h > 0.02) { float2 q = d.xz / (h + 0.12); float n = fbm3(float3(q * 1.1, 3.0), 6); c = mix(c, float3(1.0), smoothstep(0.46, 0.78, n) * saturate(h * 5) * 0.75); }
        if (h < 0) c = mix(hor, low, saturate(-h * 6));
    } else if (kStyle == 11) {
        float n = fbm3(d * 2.2 + 4.0, 6), m = fbm3(d * 3.1 + 11.0 + n, 6);
        c = low * 0.5 + top * pow(smoothstep(0.42, 0.85, n), 1.5) * 0.9 + acc * pow(smoothstep(0.48, 0.9, m), 2.0) * 0.8;
        c += float3(1.0, 0.96, 0.9) * stars(d, 60, 0.965) + float3(0.8, 0.9, 1.0) * stars(d, 110, 0.97) * 0.55;
    } else if (kStyle == 12) {
        c = mix(hor, top, pow(saturate(h * 1.5), 0.45));
        c += float3(1) * stars(d, 80, 0.975) * saturate(h * 2 - 0.3);
        float2 p = float2(d.x, d.y) / max(-d.z, 1e-3); p.y -= 0.24; p /= 0.36;
        if (d.z < 0) {
            float r = length(p); float cut = p.y < 0.15 ? smoothstep(-0.02, 0.02, abs(fract(p.y * 5.5) - 0.5) - (0.04 + 0.22 * saturate(0.15 - p.y))) : 1;
            float3 sc = mix(hor * 1.4, acc * 1.5 + 0.1, saturate(p.y * 0.5 + 0.5));
            c = mix(c, sc, smoothstep(1.01, 0.99, r) * cut); c += hor * 0.35 * exp(-max(r - 1, 0.0) * 2.6);
        }
        float az = atan2(d.x, -d.z); float ridge = 0.03 + 0.09 * noise2(float2(az * 5, 1)) * smoothstep(0.15, 0.7, abs(az)) + 0.05 * noise2(float2(az * 17, 5)) * smoothstep(0.15, 0.7, abs(az));
        if (h < ridge) c = mix(low, hor * 0.25, saturate(h / ridge) * 0.6);
    } else if (kStyle == 13) {
        c = mix(hor * 0.6, top, pow(saturate(h), 0.5)); c += float3(0.9, 0.95, 1) * stars(d, 90, 0.97) * 0.7 * saturate(h * 4);
        if (h > 0.03) {
            float3 a = 0;
            const int M = 260;                                      // curtains: march up thin noisy sheets
            for (int i = 0; i < M; i++) {
                float g = (i + hash31(d * 913.0)) / M; float y = 0.5 + g * 1.8; float2 q = d.xz / (h + 0.05) * y;
                float v = abs(noise2(q * float2(1.3, 0.5) + noise2(q * 0.7) * 1.8) - 0.5);
                float k = smoothstep(0.06, 0.0, v) * exp(-g * 2.4) * (0.65 + 0.35 * noise2(q * 7));
                a += k * mix(acc, float3(0.55, 0.25, 0.9), saturate(g * 1.15)) * (40.0 / M);
            }
            c += a * 0.16 * smoothstep(0.03, 0.22, h);
        }
        if (h < 0.0) c = low;
    } else if (kStyle == 14) {
        c = mix(hor, top, pow(saturate(h * 1.2), 0.6)); c = mix(c, acc, exp(-abs(h) * 9) * 0.7);
        float2 q = float2(atan2(d.x, -d.z) * 1.6, h * 9); float n = fbm3(float3(q.x + h, q.y, 2.0), 6);
        float m = smoothstep(0.42, 0.72, n) * smoothstep(0.0, 0.1, h) * smoothstep(0.75, 0.2, h);
        c = mix(c, mix(top * 0.7, acc * 1.15, smoothstep(0.75, 0.45, n) * exp(-h * 3)), m * 0.8);
        if (h < 0) c = mix(c, low, saturate(-h * 8));
    } else {
        float2 q = float2(atan2(d.x, -d.z) / (2 * M_PI_F) + 0.5, acos(clamp(h, -1.0, 1.0)) / M_PI_F);
        c = img.sample(linRepeat, q, level(0)).rgb;
    }
    return float4(max(c, 0), 1);
}

// ------------------------------------------------------------------ targets
struct Vtx { float4 p, n; };
struct Inst { float4 a, b, color, fx; };   // a: centre/start + radius; b: end + kind; fx: flash, health, tint, patterned
struct TOut { float4 pos [[position]]; float3 wp; float3 n; float3 c; float3 lp; float4 color [[flat]]; float4 fx [[flat]]; float r [[flat]]; };

static TOut place(Vtx v, Inst i, constant Frame& f, float px) {
    TOut o; float r = i.a.w; float grow = px * f.fwd.w * distance(i.a.xyz, f.cam.xyz);
    float3 X, Y, Z;
    if (i.b.w < 0.5) {
        float3 ax = i.b.xyz - i.a.xyz; float L = length(ax);
        Y = L > 1e-4 ? ax / L : float3(0, 1, 0);
        X = normalize(cross(abs(Y.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0), Y)); Z = cross(X, Y);
        r += grow;
        o.wp = mix(i.a.xyz, i.b.xyz, v.p.w) + r * (X * v.p.x + Y * v.p.y + Z * v.p.z);
    } else {
        Z = normalize(-i.a.xyz); X = normalize(cross(float3(0, 1, 0), Z)); Y = cross(Z, X);
        o.wp = i.a.xyz + (r + grow) * (X * v.p.x + Y * v.p.y + Z * v.p.z);
    }
    o.n = X * v.n.x + Y * v.n.y + Z * v.n.z; o.lp = v.p.xyz;
    o.c = (i.a.xyz + i.b.xyz) * 0.5; if (i.b.w > 0.5) o.c = i.a.xyz;
    o.color = i.color; o.fx = i.fx; o.r = i.a.w;
    o.pos = f.viewProj * float4(o.wp, 1);
    return o;
}
vertex TOut tgt_v(uint vid [[vertex_id]], uint iid [[instance_id]], const device Vtx* v [[buffer(1)]],
                  const device Inst* i [[buffer(2)]], constant Frame& f [[buffer(0)]]) { return place(v[vid], i[iid], f, 0); }
vertex TOut out_v(uint vid [[vertex_id]], uint iid [[instance_id]], const device Vtx* v [[buffer(1)]],
                  const device Inst* i [[buffer(2)]], constant Frame& f [[buffer(0)]]) { return place(v[vid], i[iid], f, f.outline.w); }
fragment float4 out_f(TOut in [[stage_in]], constant Frame& f [[buffer(0)]]) { float a = in.color.a; return float4(f.outline.rgb * a, a); }

static float3 studio(float3 r) {   // small procedural reflection environment
    float3 c = mix(float3(0.10, 0.11, 0.13), float3(0.75, 0.80, 0.88), smoothstep(-0.2, 0.9, r.y));
    c += 1.6 * smoothstep(0.86, 0.93, dot(r, normalize(float3(-0.5, 0.75, 0.45))));
    c += 0.7 * smoothstep(0.90, 0.97, dot(r, normalize(float3(0.8, 0.25, 0.5))));
    return c;
}
fragment float4 tgt_f(TOut in [[stage_in]], constant Frame& f [[buffer(0)]]) {
    float3 N = normalize(in.n), V = normalize(f.cam.xyz - in.wp), L = normalize(float3(-0.45, 0.8, 0.55));
    float3 base = in.color.rgb, sec = f.second.rgb;
    float ndv = saturate(dot(N, V)), ndl = dot(N, L);

    if (kPat != 0 && in.fx.w > 0.5) {
        // Distance from the centre of the silhouette, in radii.
        float3 o = in.wp - in.c; o -= V * dot(o, V); float rr = length(o) / in.r, w = fwidth(rr) + 1e-4;
        if (kPat == 1) { float b = rr * 2.5 + 0.25; float k = abs(fract(b * 0.5) - 0.5) * 2; base = mix(base, sec, smoothstep(0.5 - w * 2.5, 0.5 + w * 2.5, k)); }
        else if (kPat == 2) base = mix(sec, base, smoothstep(0.34 - w, 0.34 + w, rr));
        else if (kPat == 3) { float s = in.lp.y * 3.0, ws = fwidth(s) + 1e-4; base = mix(base, sec, smoothstep(0.25 - ws, 0.25 + ws, abs(fract(s) - 0.5))); }
        else if (kPat == 4) { float2 q = float2(atan2(in.lp.x, in.lp.z) * 1.2732, in.lp.y * 3); if (abs(in.lp.x) + abs(in.lp.z) < 1e-3) q.x = 0; base = mix(base, sec, step(1.0, fmod(floor(q.x) + floor(q.y) + 20.0, 2.0))); }
        else if (kPat == 5) { float2 q = float2(atan2(in.lp.x, in.lp.z) * 1.9099, in.lp.y * 3.5); float2 g = abs(fract(q) - 0.5), wq = min(fwidth(q), 0.3); float2 l = smoothstep(0.44 - wq, 0.44 + wq, g); base = mix(base * 0.25, sec, max(l.x, l.y)); }
    }
    if (f.second.w > 0.5) base = mix(base * 0.18, base, smoothstep(0.0, 1.0, in.fx.y));

    float3 c; float a = in.color.a * f.hitC.w;
    if (kMat == 0) { float d = 0.5 + 0.5 * ndl; c = base * (0.30 + 0.85 * d * d) + 0.05 * pow(1 - ndv, 3.0); }
    else if (kMat == 1) {
        float d = 0.5 + 0.5 * ndl; float fr = 0.04 + 0.6 * pow(1 - ndv, 5.0);
        c = base * (0.24 + 0.80 * d * d) + studio(reflect(-V, N)) * fr + 1.4 * pow(saturate(dot(normalize(L + V), N)), 140.0);
    }
    else if (kMat == 2) c = mix(base * 1.25, base * 0.4 + 0.75, pow(ndv, 3.5) * 0.65);
    else if (kMat == 3) c = base;
    else if (kMat == 4) {
        float d = ndl * 0.5 + 0.5, w = fwidth(d);
        c = base * mix(0.42, mix(0.78, 1.08, smoothstep(0.70 - w, 0.70 + w, d)), smoothstep(0.38 - w, 0.38 + w, d));
        c = mix(c, float3(1), smoothstep(0.965, 0.975, saturate(dot(normalize(L + V), N))) * 0.8);
    }
    else if (kMat == 5) {
        float fr = pow(1 - ndv, 2.0); float s = 0.5 + 0.5 * sin(in.wp.y * 90 + f.cam.w * 9);
        c = base * (0.5 + 1.6 * fr + 0.35 * s); a *= saturate(0.28 + 0.75 * fr + 0.14 * s);
    }
    else { c = studio(reflect(-V, N)) * mix(base, float3(1), 0.12 + 0.6 * pow(1 - ndv, 5.0)); }
    c = mix(c, f.hitC.rgb, in.fx.x * 0.75);
    return float4(c * a, a);
}

// ------------------------------------------------------------------ sprites: glow, particles, rings, health bars, shadows
struct Spr { float4 p, color, k; };        // p: xyz size; k: kind, param, rotation, aspect
struct SOut { float4 pos [[position]]; float2 q; float4 color [[flat]]; float4 k [[flat]]; };
vertex SOut spr_v(uint vid [[vertex_id]], uint iid [[instance_id]], const device Spr* s [[buffer(1)]], constant Frame& f [[buffer(0)]]) {
    Spr i = s[iid]; float2 q = float2(vid & 1, vid >> 1) * 2 - 1; SOut o;
    float3 R = normalize(f.right.xyz), U = normalize(f.up.xyz);
    if (i.k.x == 4) { R = float3(1, 0, 0); U = float3(0, 0, 1); }
    float cs = cos(i.k.z), sn = sin(i.k.z); float2 r = float2(q.x * cs - q.y * sn, q.x * sn + q.y * cs) * float2(1, i.k.w);
    o.pos = f.viewProj * float4(i.p.xyz + (R * r.x + U * r.y) * i.p.w, 1); o.q = q; o.color = i.color; o.k = i.k; return o;
}
fragment float4 spr_f(SOut in [[stage_in]]) {
    float r = length(in.q); int k = int(in.k.x);
    if (k == 0) { float g = saturate(1 - r); return float4(in.color.rgb * g * g * g, 0); }
    if (k == 1) return in.color;
    if (k == 2) { float w = fwidth(r); float t = in.k.y; return in.color * smoothstep(1.0, 1.0 - w * 1.5, r) * smoothstep(1 - t - w * 1.5, 1 - t, r); }
    if (k == 3) { float x = in.q.x * 0.5 + 0.5; float e = fwidth(x); float on = smoothstep(in.k.y + e, in.k.y - e, x); float4 bgc = float4(0, 0, 0, 0.55); return mix(bgc, in.color, on); }
    float g = saturate(1 - r); return float4(0, 0, 0, in.color.a * g * g);
}

// ------------------------------------------------------------------ HUD
struct HQ { float4 rect, color, uv, k; };  // rect: centre x y, half w h (pixels); k: kind, param, rotation
struct HOut { float4 pos [[position]]; float2 q; float2 uv; float4 color [[flat]]; float4 k [[flat]]; float2 half_ [[flat]]; };
vertex HOut hud_v(uint vid [[vertex_id]], uint iid [[instance_id]], const device HQ* s [[buffer(1)]], constant Frame& f [[buffer(0)]]) {
    HQ i = s[iid]; float2 q = float2(vid & 1, vid >> 1) * 2 - 1; HOut o;
    float cs = cos(i.k.z), sn = sin(i.k.z); float2 h = i.rect.zw * q; h = float2(h.x * cs - h.y * sn, h.x * sn + h.y * cs);
    float2 p = (i.rect.xy + h) / f.viewport.xy * 2 - 1; o.pos = float4(p.x, -p.y, 0, 1);
    o.q = q; o.uv = mix(i.uv.xy, i.uv.zw, q * 0.5 + 0.5); o.color = i.color; o.k = i.k; o.half_ = i.rect.zw; return o;
}
fragment float4 hud_f(HOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler s(filter::linear); int k = int(in.k.x); float a = 1;
    if (k == 1) a = atlas.sample(s, in.uv).r;
    else if (k == 2) { float d = length(in.q * in.half_) - in.half_.x + 0.5; a = saturate(0.5 - d); }
    else if (k == 3) { float d = length(in.q * in.half_); a = saturate(in.half_.x - d) * saturate(d - (in.half_.x - in.k.y) + 1); }
    else if (k == 4) { float2 e = abs(in.q * in.half_) - in.half_ + in.k.y; float d = length(max(e, 0)) + min(max(e.x, e.y), 0.0) - in.k.y; a = saturate(0.5 - d); }
    a *= in.color.a; return float4(in.color.rgb * a, a);
}
"""#
