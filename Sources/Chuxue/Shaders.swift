// Compiled at launch with MTLDevice.makeLibrary(source:), so the app builds with the
// Command Line Tools alone (no offline metal compiler needed).
let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct U {
    float2 origin;
    float2 size;
    float time;
    float scale;
    int occN;
    int pad;
};

struct Flake { float4 a; float4 b; float4 c; };
struct Pile { float4 p0; float4 p1; float4 p2; };
struct Sprite { float4 a; float4 b; float4 c; };
struct Figure { float4 f[8]; };
float4 drawResident(Figure F, int species, float2 p, float aa, float time);

constant float2 quadV[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };

float2 toNDC(float2 p, constant U& u) {
    float2 q = (p - u.origin) / u.size;
    return float2(q.x * 2.0 - 1.0, 1.0 - q.y * 2.0);
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0)), c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

bool occluded(float2 p, device const float4* occ, int n) {
    for (int j = 0; j < n; j++) {
        float4 r = occ[j];
        float2 c = r.xy + r.zw * 0.5;
        float2 q = abs(p - c) - r.zw * 0.5 + 11.0;
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 11.0;
        if (d < 0.0) return true;
    }
    return false;
}

float cover(float d, float aa) { return saturate(0.5 - d / aa); }
float sdSeg(float2 p, float2 a, float2 b, thread float& h) {
    float2 pa = p - a, ba = b - a;
    h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-5));
    return length(pa - ba * h);
}
float sdBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
float2 rot2(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }

void over(thread float4& acc, float3 col, float a) {
    acc.rgb = col * a + acc.rgb * (1.0 - a);
    acc.a = a + acc.a * (1.0 - a);
}

// Packed snow: wrap diffuse from a cool sky, a warm key, grain and a few glints.
float3 snowLit(float2 d, float2 texP, float seed, float time) {
    float r2 = dot(d, d);
    float3 n = float3(d.x, d.y, sqrt(max(1.0 - r2, 0.0)));
    float3 L = normalize(float3(-0.55, 0.62, 0.56));
    float ndl = dot(n, L);
    float wrap = saturate((ndl + 0.42) / 1.42);
    float3 col = mix(float3(0.60, 0.69, 0.87), float3(1.0, 0.996, 0.988), pow(wrap, 0.8));
    float rim = pow(saturate(1.0 - n.z), 2.5);
    col = mix(col, float3(0.88, 0.93, 1.0), rim * 0.3);
    col += (vnoise(texP * 1.9 + seed * 13.1) - 0.5) * 0.055 + (vnoise(texP * 5.1 + seed * 3.7) - 0.5) * 0.035;
    float hs = hash21(floor(texP * 1.35) + seed);
    float tw = step(0.95, hs) * pow(saturate(sin(time * 2.6 + hs * 70.0)), 10.0) * saturate(ndl + 0.15);
    return col + tw * 0.85;
}

float3 coalLit(float2 d) {
    float3 n = float3(d.x, d.y, sqrt(max(1.0 - dot(d, d), 0.0)));
    float s = pow(saturate(dot(n, normalize(float3(-0.5, 0.6, 0.62)))), 24.0);
    return float3(0.075, 0.075, 0.09) + s * 0.75;
}

// ---------------------------------------------------------------- flakes

struct FlakeOut {
    float4 pos [[position]];
    float2 local;
    float2 world;
    float size;
    float alpha;
    float kind;
    float seed;
    float rot;
    float occ;
};

vertex FlakeOut flakeV(uint vid [[vertex_id]], uint iid [[instance_id]],
                       device const Flake* fl [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Flake f = fl[iid];
    float size = f.a.z, kind = f.b.y;
    FlakeOut o;
    if (kind > 6.5 && kind < 8.5) {
        // Rain: a thin streak along the velocity; size is its length.
        float2 v = f.c.xy;
        float sp = length(v);
        float2 d = sp > 1.0 ? v / sp : float2(0, 1);
        float2 q = quadV[vid];
        float W = 1.4;
        float2 off = d * (q.y * size * 0.5) + float2(-d.y, d.x) * (q.x * W);
        o.world = f.a.xy + off;
        o.pos = float4(toNDC(o.world, u), 0, 1);
        o.local = float2(q.x * W, q.y); o.size = size; o.alpha = f.a.w; o.kind = kind; o.seed = f.b.z; o.rot = f.b.x; o.occ = f.c.z;
        return o;
    }
    float ext = kind < 0.5 ? size * 1.5 + 1.0 : (kind < 1.5 ? size * 0.62 + 1.0 : size * 0.85 + 1.0);
    float2 off = quadV[vid] * ext;
    o.world = f.a.xy + off;
    o.pos = float4(toNDC(o.world, u), 0, 1);
    o.local = off; o.size = size; o.alpha = f.a.w; o.kind = kind; o.seed = f.b.z; o.rot = f.b.x; o.occ = f.c.z;
    return o;
}

// A Japanese maple leaf, tip along +x, stalk toward -x: seven pointed, finely toothed lobes
// fanned from the palm, the middle one longest, the lowest pair short.
float momijiSD(float2 p, float R, float seed, thread float& vein) {
    float d = length(p) - R * 0.2;
    vein = 1e5;
    for (int i = 0; i < 7; i++) {
        int k = (i + 1) / 2;
        float sgn = (i % 2 == 0) ? 1.0 : -1.0;
        float a = sgn * float(k) * 0.76 + (fract(seed * (3.1 + float(i) * 1.7)) - 0.5) * 0.14;
        float L = R * (k == 0 ? 1.0 : (k == 1 ? 0.92 : (k == 2 ? 0.72 : 0.44)));
        float2 dir = float2(cos(a), sin(a));
        float s = dot(p, dir);
        float perp = abs(p.x * dir.y - p.y * dir.x);
        float h = saturate(s / L);
        float w = R * 0.2 * (L / R + 0.3) * pow(1.0 - h, 1.2) * (0.55 + 1.7 * h);
        w += R * 0.02 * (1.0 - h) * fract(s / (R * 0.1));
        float di = s < 0.0 ? length(p) - w : (s > L ? length(p - dir * L) : perp - w);
        d = min(d, di);
        if (s > 0.0 && s < L * 0.85) vein = min(vein, perp);
    }
    float hb;
    d = min(d, sdSeg(p, float2(-R * 0.1, 0), float2(-R * 0.74, R * 0.05), hb) - R * 0.03 - 0.15);
    return d;
}

// A ginkgo fan: wedge from the stalk, wavy outer edge cleft in the middle, fine radial veins.
float ginkgoSD(float2 p, float R, float seed, thread float& vein) {
    float2 a = float2(-R * 0.55, 0.0);
    float2 q = p - a;
    float r = length(q);
    float th = atan2(q.y, q.x);
    float rout = R * 1.3 * (1.0 - 0.035 * (0.5 + 0.5 * cos(th * 26.0 + seed * 9.0)));
    rout -= R * 0.34 * exp(-th * th / 0.006);
    rout *= 1.0 - 0.1 * smoothstep(0.75, 1.0, abs(th));
    float d = max(r - rout, (abs(th) - 1.0) * r);
    float hb;
    d = min(d, sdSeg(p, a, a - float2(R * 0.62, R * 0.06), hb) - R * 0.035 - 0.15);
    vein = abs(fract(th * 9.0) - 0.5) / 9.0 * r;
    return d;
}

float3 leafColor(float2 p, float R, float seed, bool ginkgo) {
    float t = fract(seed * 5.3);
    if (ginkgo) return mix(float3(0.99, 0.84, 0.26), float3(0.95, 0.68, 0.12), t) * (0.92 + 0.08 * saturate(p.x / R + 0.5));
    float3 tip = t < 0.4 ? float3(0.76, 0.07, 0.06) : (t < 0.75 ? float3(0.88, 0.17, 0.07) : float3(0.94, 0.4, 0.08));
    float3 mid = mix(tip, float3(0.96, 0.6, 0.12), t > 0.86 ? 0.85 : 0.3);
    return mix(mid, tip, smoothstep(0.1, 0.8, length(p) / R));
}

fragment float4 flakeF(FlakeOut in [[stage_in]], constant U& u [[buffer(1)]], device const float4* occ [[buffer(2)]]) {
    if (in.occ > 0.5 && occluded(in.world, occ, u.occN)) discard_fragment();
    float aa = 0.8 / u.scale;
    if (in.kind > 6.5 && in.kind < 8.5) {
        float line = 1.0 - smoothstep(0.3, 0.3 + aa * 1.6, abs(in.local.x));
        float t = in.local.y * 0.5 + 0.5;              // 0 at the tail, 1 at the head
        float a = line * mix(0.1, 1.0, t * t) * (1.0 - smoothstep(0.9, 1.0, t));
        return float4(float3(0.84, 0.9, 1.0) * a, a) * in.alpha;
    }
    float d = length(in.local);
    float3 snow = float3(0.965, 0.975, 1.0);
    if (in.kind < 0.5) {
        float r = in.size * 0.5;
        float core = 1.0 - smoothstep(r * 0.3, r + aa, d);
        float halo = (1.0 - smoothstep(r * 0.8, r * 1.5 + 0.8, d)) * 0.2;
        float a = core + halo * (1.0 - core);
        return float4(snow * core, a) * in.alpha;
    }
    if (in.kind < 1.5) {
        float R = in.size * 0.5;
        float2 p = rot2(in.local, in.rot);
        float ang = atan2(p.y, p.x);
        float len = length(p);
        float sector = M_PI_F / 3.0;
        ang = fmod(ang + 4.0 * M_PI_F, sector);
        if (ang > sector * 0.5) ang = sector - ang;
        float2 q = float2(cos(ang), sin(ang)) * len;
        float th = max(R * 0.075, 0.42);
        float hh;
        float dist = sdSeg(q, float2(0), float2(R, 0), hh) - th * (1.0 - 0.45 * hh);
        float sd = in.seed;
        for (int k = 0; k < 3; k++) {
            float bp = (0.3 + 0.2 * k + 0.07 * fract(sd * (7.0 + k * 3.1))) * R;
            float bl = R * (0.44 - 0.11 * k) * (0.55 + 0.6 * fract(sd * (13.0 + k * 5.7)));
            float2 a0 = float2(bp, 0);
            float db = sdSeg(q, a0, a0 + float2(0.5, 0.8660254) * bl, hh) - th * 0.78 * (1.0 - 0.4 * hh);
            dist = min(dist, db);
        }
        float hexR = R * (0.12 + 0.12 * fract(sd * 31.0));
        dist = min(dist, len - hexR);
        float cv = cover(dist, aa * 1.1);
        float glint = pow(saturate(cos(in.rot * 2.7 + sd * 40.0)), 18.0) * 0.6;
        float halo = (1.0 - smoothstep(0.0, R * 0.35 + 1.0, dist)) * 0.16;
        float a = cv + halo * (1.0 - cv);
        float3 col = snow * (0.93 + 0.07 * (1.0 - len / R)) + glint;
        return float4(col * cv, a) * in.alpha;
    }
    if (in.kind > 2.5) {
        // Paper, petals and leaves tumble: a flip phase squeezes them and turns their shaded side.
        float R = in.size * 0.5;
        float2 q = rot2(in.local, in.rot);
        float flip = cos(in.rot * 1.7 + in.seed * 6.0);
        float sq = max(abs(flip), 0.18);
        float shade = 0.62 + 0.38 * abs(flip) * (flip > 0.0 ? 1.0 : 0.8);
        float3 col;
        float dist;
        int k = int(in.kind + 0.5);
        if (k == 3) {
            dist = sdBox(q / float2(sq, 1.0), float2(R, R * 0.6), R * 0.12) * sq;
            col = in.seed > 0.88 ? float3(0.96, 0.74, 0.3) : mix(float3(0.7, 0.06, 0.05), float3(0.95, 0.15, 0.1), fract(in.seed * 7.0));
            if (in.seed < 0.0) col = float3(0.42, 0.72, 0.28);
        } else if (k == 4) {
            float2 pq = q / float2(1.0, sq);
            float body = length(pq / float2(1.0, 0.64)) - R;
            float notch = length(pq - float2(R * 1.05, 0.0)) - R * 0.26;
            dist = max(body, -notch) * min(1.0, sq + 0.3);
            col = mix(float3(0.97, 0.66, 0.78), float3(1.0, 0.93, 0.95), saturate(pq.x / R * 0.6 + 0.5));
        } else if (k == 6) {
            // Osmanthus: a tiny four-lobed flower, butter-gold to apricot
            float2 pq = q / float2(1.0, sq);
            float a = atan2(pq.y, pq.x);
            float rr = R * (0.5 + 0.5 * pow(abs(cos(a * 2.0)), 0.7));
            dist = (length(pq) - rr) * min(1.0, sq + 0.3);
            col = mix(float3(1.0, 0.84, 0.42), float3(0.98, 0.6, 0.2), fract(in.seed * 3.7));
            col = mix(col * 0.82, col, smoothstep(R * 0.15, R * 0.5, length(pq)));
        } else {
            float2 pq = q / float2(1.0, sq);
            bool gk = fract(in.seed * 11.3) < 0.3;
            float vein;
            dist = (gk ? ginkgoSD(pq, R * 0.85, in.seed, vein) : momijiSD(pq, R, in.seed, vein)) * min(1.0, sq + 0.3);
            col = leafColor(pq, R, in.seed, gk);
            col *= 1.0 - 0.2 * (1.0 - smoothstep(0.0, 0.25 + R * 0.03, vein));
        }
        float cv = cover(dist, aa);
        return float4(col * shade * cv, cv) * in.alpha;
    }
    float r = in.size * 0.5;
    float2 q = in.local * float2(1.0, 0.78);
    float dq = length(q);
    float a = exp(-dq * dq / (r * r * 0.32)) * in.alpha;
    return float4(snow * a, a * 0.9);
}

// ---------------------------------------------------------------- piles

struct PileOut {
    float4 pos [[position]];
    float2 world;
    uint sid [[flat]];
};

vertex PileOut pileV(uint vid [[vertex_id]], uint iid [[instance_id]],
                     device const Pile* piles [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Pile P = piles[iid];
    float x0 = P.p0.x, y = P.p0.y, n = P.p0.z, cap = P.p1.y, r = P.p1.x;
    float2 lo = float2(x0 - 4.0, y - cap - 10.0), hi = float2(x0 + n + 4.0, y + r + 8.0);
    float2 t = quadV[vid] * 0.5 + 0.5;
    PileOut o;
    o.world = mix(lo, hi, t);
    o.pos = float4(toNDC(o.world, u), 0, 1);
    o.sid = iid;
    return o;
}

float hAt(device const float* H, int off, float n, float x) {
    float xc = clamp(x, 0.0, n - 1.0);
    float i0 = floor(xc);
    float f = xc - i0;
    return mix(H[off + int(i0)], H[off + int(min(i0 + 1.0, n - 1.0))], f);
}

float baseAt(float x, float n, float r) {
    if (r <= 0.0) return 0.0;
    float d = clamp(min(x, n - 1.0 - x), 0.0, r);
    float k = r - d;
    return r - sqrt(max(r * r - k * k, 0.0));
}

// Fallen cherry petals: overlapping notched ovals at random turns; the topmost one shows.
float3 petalHeap(float2 wp, float seed) {
    float2 cs = float2(4.0, 2.8);
    float2 base = floor(wp / cs);
    float best = -1.0;
    float3 col = float3(0.86, 0.6, 0.68);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            float2 c = base + float2(i, j);
            float h = hash21(c + seed * 13.0), h2 = hash21(c * 1.7 + 4.1), h3 = hash21(c * 2.3 + 9.7);
            float2 ctr = (c + 0.5 + (float2(h, h2) - 0.5) * 0.9) * cs;
            float2 q = rot2(wp - ctr, h3 * 6.2831853);
            float d = (length(q / float2(2.7, 1.75)) - 1.0) * 1.75;
            d = max(d, -(length(q - float2(2.85, 0.0)) - 0.6));
            float layer = fract(h3 * 7.1 + h * 3.3);
            if (d < 0.0 && layer > best) {
                best = layer;
                float t = saturate(q.x / 2.7 * 0.5 + 0.5);
                float3 pc = mix(float3(0.94, 0.6, 0.72), float3(1.0, 0.92, 0.94), t);
                pc = mix(pc, float3(1.0, 0.97, 0.98), h2 * 0.35);
                pc *= 1.0 - 0.2 * smoothstep(-0.6, 0.0, d);
                col = pc;
            }
        }
    }
    return col;
}

// Fallen leaves lying on a ledge, seen from just above: maple and ginkgo at random turns,
// overlapping, the ones deeper in the heap darker. Each leaf belongs to the heap where its
// middle lies, so the top edge is the leaves' own outline.
float4 leafHeap(float2 wp, device const float* H, int off, float n, float r, float x0, float y, float seed) {
    float2 cs = float2(4.6, 2.0);
    float2 base = floor(wp / cs);
    float best = -1.0;
    float4 out = float4(0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            float2 c = base + float2(i, j);
            float h = hash21(c + seed * 13.0), h2 = hash21(c * 1.7 + 4.1), h3 = hash21(c * 2.3 + 9.7);
            float2 ctr = (c + 0.5 + (float2(h, h2) - 0.5) * 0.9) * cs;
            float cx = ctr.x - x0;
            if (cx < 0.0 || cx > n - 1.0) continue;
            float hc = hAt(H, off, n, cx);
            if (hc < 0.35) continue;
            float bc = y + baseAt(cx, n, r);
            if (ctr.y < bc - hc - 0.6 || ctr.y > bc + 0.4) continue;
            float layer = fract(h3 * 7.1 + h * 3.3);
            if (layer <= best) continue;
            float R = 3.6 + 1.3 * h2;
            float2 q = rot2((wp - ctr) / float2(1.0, 0.6), h3 * 6.2831853);
            bool gk = fract(h * 11.3) < 0.3;
            float vein;
            float d = (gk ? ginkgoSD(q, R * 0.85, h, vein) : momijiSD(q, R, h, vein)) * 0.6;
            if (d > 0.35) continue;
            best = layer;
            float3 col = leafColor(q, R, h, gk);
            col *= 1.0 - 0.22 * (1.0 - smoothstep(0.0, 0.3, vein));
            float depth = saturate((ctr.y - (bc - hc)) / max(hc, 1.0));
            col *= mix(1.04, 0.58, depth) * (0.88 + 0.16 * h2);
            col *= 1.0 - 0.25 * smoothstep(-0.5, 0.0, d);
            out = float4(col, saturate(0.5 - d / 0.7));
        }
    }
    return out;
}

fragment float4 pileF(PileOut in [[stage_in]], device const Pile* piles [[buffer(0)]], constant U& u [[buffer(1)]],
                      device const float4* occ [[buffer(2)]], device const float* H [[buffer(3)]]) {
    Pile P = piles[in.sid];
    float x0 = P.p0.x, y = P.p0.y, n = P.p0.z;
    int off = int(P.p0.w);
    float r = P.p1.x;
    int rank = int(P.p1.z);
    float seed = P.p2.z;
    float alpha = P.p2.x;
    float aa = 0.75 / u.scale;
    float x = in.world.x - x0;
    float py = in.world.y;
    if (x < -0.5 || x > n - 0.5) discard_fragment();
    if (occluded(in.world, occ, min(rank, u.occN))) discard_fragment();

    float hx = hAt(H, off, n, x);
    float b = y + baseAt(x, n, r);
    float fluff = (vnoise(float2(x * 0.3 + seed * 17.0, seed)) - 0.5) * 0.9 + (vnoise(float2(x * 1.1, seed * 3.0)) - 0.5) * 0.4;
    float hh = hx + fluff * saturate(hx / 3.0);
    float top = b - hh;

    float kind = P.p1.w;
    float lip = 0.4;
    if (kind < 1.5) {
        float edge = saturate(min(x, n - x) / max(r * 1.1, 4.0));
        float dn = vnoise(float2(x * 0.16 + seed * 5.0, seed * 1.3));
        float dn2 = vnoise(float2(x * 0.55 + seed, 2.7));
        lip += saturate(hx / 5.0) * edge * (0.5 + 2.1 * dn * dn + 0.5 * dn2);
    }
    float bot = b + lip;
    float inside = smoothstep(-aa, aa, py - top) * (1.0 - smoothstep(bot - aa, bot + aa, py));
    inside *= smoothstep(0.1, 0.5, hh);
    float sh = 0.0;
    if (py > b) sh = 0.26 * exp(-max(py - bot, 0.0) / 1.8) * saturate(hx / 2.5);

    float hl = hAt(H, off, n, x - 2.0), hr = hAt(H, off, n, x + 2.0);
    float slope = (hr - hl) * 0.25;
    float v = saturate((py - top) / max(hh + lip, 0.8));
    float3 col = mix(float3(0.99, 0.993, 1.0), float3(0.70, 0.78, 0.92), smoothstep(0.05, 1.0, v) * 0.6);
    col *= mix(0.9, 1.04, saturate(0.55 + slope * 1.2));
    col += 0.05 * (1.0 - smoothstep(0.0, 1.3, py - top));
    col += (hash21(floor(in.world * u.scale)) - 0.5) * 0.04;
    col += (vnoise(in.world * float2(0.7, 1.4) + seed) - 0.5) * 0.05;
    float2 g = floor(in.world / 1.5);
    float hs = hash21(g + seed);
    int mat = int(P.p2.w + 0.5);
    if (mat == 0 && hs > 0.972 && v < 0.65) {
        float tw = pow(saturate(sin(u.time * 2.1 + hs * 90.0)), 14.0);
        float2 fc = fract(in.world / 1.5) - 0.5;
        col += tw * saturate(1.0 - length(fc) * 2.6) * 1.1;
    }
    if (mat > 0) {
        // A heap of small things: each cell one bit, overlapping like scales, darker deeper in.
        float2 cs = mat == 1 ? float2(2.6, 1.3) : (mat == 2 ? float2(2.2, 1.6) : float2(3.2, 2.2));
        float2 w = in.world / cs + float2(0.0, 0.0);
        w.x += floor(w.y) * 0.5;
        float2 cell = floor(w);
        float2 f = fract(w) - 0.5;
        float h = hash21(cell + seed * 13.0);
        float h2 = hash21(cell * 1.7 + 4.1);
        float3 c;
        if (mat == 1) {
            c = h < 0.12 ? float3(0.96, 0.74, 0.3) : mix(float3(0.62, 0.05, 0.05), float3(0.92, 0.14, 0.1), h2);
        } else if (mat == 2) {
            c = petalHeap(in.world, seed);
        } else {
            c = h < 0.3 ? float3(0.84, 0.18, 0.09) : (h < 0.55 ? float3(0.95, 0.45, 0.1) : (h < 0.8 ? float3(0.97, 0.74, 0.2) : float3(0.55, 0.3, 0.14)));
            c *= 0.85 + 0.25 * h2;
        }
        float edge = smoothstep(0.32, 0.5, max(abs(f.x), abs(f.y) * 1.2));
        if (mat != 2) c *= 1.0 - 0.28 * edge;
        c *= mix(1.05, 0.62, smoothstep(0.1, 1.0, v));
        c *= mix(0.9, 1.06, saturate(0.55 + slope * 1.2));
        col = c;
    }
    if (mat == 3) {
        float4 L = leafHeap(in.world, H, off, n, r, x0, y, seed);
        float la = L.a * alpha * (1.0 - smoothstep(b + 0.6, b + 1.4, py));
        float ls = sh * (1.0 - la) * alpha;
        return float4(L.rgb * la, la + ls);
    }
    float a = inside * alpha;
    float sa = sh * (1.0 - inside) * alpha;
    return float4(col * a, a + sa);
}

// ---------------------------------------------------------------- sprites

struct SpOut {
    float4 pos [[position]];
    float2 local;
    float4 a [[flat]];
    float4 b [[flat]];
    float4 c [[flat]];
};
SpOut festiveV(Sprite s, uint vid, constant U& u);
float2 festiveWorld(SpOut in);
float4 festiveF(SpOut in, constant U& u, texture2d<float> moonTex, texture2d<float> skyTex);

vertex SpOut spriteV(uint vid [[vertex_id]], uint iid [[instance_id]],
                     device const Sprite* sp [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Sprite s = sp[iid];
    float k = s.b.x, r = s.a.z;
    SpOut o;
    o.a = s.a; o.b = s.b; o.c = s.c;
    int ki = int(k + 0.5);
    if (ki >= 11) return festiveV(s, vid, u);
    if (ki == 10) {  // a rect in world space: a.xy origin, c.xy size
        float2 wp = s.a.xy + (quadV[vid] * 0.5 + 0.5) * s.c.xy;
        o.local = wp;
        o.pos = float4(toNDC(wp, u), 0, 1);
        return o;
    }
    if (ki == 7 || ki == 9) {
        float2 p0 = s.a.xy, p1 = s.c.xy;
        float2 dir = normalize(p1 - p0 + float2(1e-4, 0));
        float2 nrm = float2(-dir.y, dir.x);
        float w = ki == 9 ? s.a.z * 7.0 + 2.0 : s.a.z + 1.2;
        float2 t = quadV[vid];
        float2 wp = (t.x < 0 ? p0 - dir * w : p1 + dir * w) + nrm * t.y * w;
        o.local = wp;
        o.pos = float4(toNDC(wp, u), 0, 1);
        return o;
    }
    float2 ext;
    if (k < 0.5) ext = float2(r * 1.45 + 1.0);
    else if (k < 1.5) ext = float2(r * 1.7 + 1.0);
    else if (k < 2.5) ext = float2(r + 2.0, r * s.b.w + 2.0);
    else if (k < 3.5) ext = float2(r * 3.2 + 1.0);
    else if (k < 4.5) ext = float2(r, r * max(s.b.w, 0.05)) * 1.25;
    else if (k < 5.5) ext = float2(r * 1.8 + 2.0, r * 2.4 + 2.0);
    else if (k < 6.5) ext = float2(r * 1.3 + 1.0);
    else ext = float2(r * 1.25);
    float2 off = quadV[vid] * ext;
    o.local = off;
    o.pos = float4(toNDC(s.a.xy + off, u), 0, 1);
    return o;
}

fragment float4 spriteF(SpOut in [[stage_in]], constant U& u [[buffer(1)]], device const float4* occ [[buffer(2)]],
                        texture2d<float> moonTex [[texture(1)]], texture2d<float> skyTex [[texture(2)]]) {
    float k = in.b.x;
    if (u.pad == 1) {  // the sky pass: behind every window and the Dock
        int kk = int(k + 0.5);
        float2 wpos = kk >= 11 ? festiveWorld(in) : ((kk == 7 || kk == 9 || kk == 10) ? in.local : in.a.xy + in.local);
        if (occluded(wpos, occ, u.occN)) discard_fragment();
    }
    if (int(k + 0.5) >= 11) return festiveF(in, u, moonTex, skyTex);
    if (int(k + 0.5) == 10) {  // the scene's sky over the desktop: deepest overhead, a lighter band low down
        float t = saturate((in.local.y - in.a.y) / max(in.c.y, 1.0));
        float a = in.a.w * mix(1.0, 0.8, t * t);
        float3 zen = in.b.yzw;
        // Near the horizon the air holds the town's light: lighter, and warmer by c.z.
        float3 hor = zen * 2.0 + float3(0.11, 0.05, 0.015) * in.c.z;
        float3 col = mix(zen, hor, smoothstep(0.4, 1.0, t));
        // A dark gradient this wide bands in 8 bits; a grain under one level breaks it up.
        col += (hash21(floor(in.local)) - 0.5) / 255.0;
        return float4(col * a, a);
    }
    float r = in.a.z;
    float alpha = in.a.w;
    float aa = 0.8 / u.scale;
    float2 p = in.local;
    float d = length(p);
    if (k < 0.5) {  // snowball / clump
        float irr = in.b.w;
        float ang = atan2(p.y, p.x) + in.b.y;
        float rr = r * (1.0 + irr * (vnoise(float2(ang * 1.6 + in.b.z, in.b.z)) - 0.5) * 1.3);
        float cv = cover(d - rr, aa);
        if (cv <= 0.0) discard_fragment();
        float2 dd = float2(p.x, -p.y) / rr;
        float3 col = snowLit(dd * 0.98, rot2(p, in.b.y) * (2.4 / max(r * 0.35, 1.0)) + in.b.z, in.b.z, u.time);
        col *= 1.0 - 0.12 * saturate(p.y / rr);
        float halo = (1.0 - smoothstep(0.0, 1.6, d - rr)) * 0.14 * (1.0 - cv);
        return float4(col * cv, cv + halo) * alpha;
    }
    if (k < 1.5) {  // powder
        float a = exp(-d * d / (r * r * 0.45)) * alpha;
        return float4(float3(0.97, 0.98, 1.0) * a, a);
    }
    if (k < 2.5) {  // soft contact shadow
        float2 q = p / float2(r, r * in.b.w);
        float a = (1.0 - smoothstep(0.15, 1.0, length(q))) * alpha;
        return float4(in.c.rgb * a, a);
    }
    if (k < 3.5) {  // C7 bulb
        float2 q = rot2(p, -in.b.y);
        float hot = in.b.z;
        float hb;
        float body = min(length(q - float2(0, -r * 0.35)) - r, sdSeg(q, float2(0, -r * 0.4), float2(0, -r * 2.25), hb) - r * (1.0 - hb * 0.82));
        float sock = sdBox(q - float2(0, r * 0.95), float2(r * 0.62, r * 0.55), 0.35);
        float cb = cover(body, aa);
        float cs = cover(sock, aa);
        float4 acc = float4(0);
        float t = saturate(1.0 - length(q - float2(0, -r * 0.9)) / (r * 1.6));
        float3 glass = mix(in.c.rgb * 0.75, mix(in.c.rgb, float3(1.0, 0.98, 0.92), 0.65), t * (0.4 + 0.6 * hot));
        glass += 0.25 * pow(saturate(1.0 - length(q - float2(-r * 0.4, -r * 1.2)) / (r * 0.5)), 2.0);
        over(acc, glass, cb);
        float3 sc = float3(0.11, 0.2, 0.13) * (0.8 + 0.4 * saturate(-q.x / r));
        over(acc, sc, cs);
        return acc * alpha;
    }
    if (k < 4.5) {  // additive glow
        float2 q = p / float2(1.0, max(in.b.w, 0.05));
        float dd = dot(q, q) / (r * r);
        float a = (exp(-dd * 9.0) * 0.75 + exp(-dd * 3.0) * 0.3) * alpha;
        return float4(in.c.rgb * a, 0.0);
    }
    if (k < 5.5) {  // snowball burst on the glass
        float seed = in.b.z;
        float age = in.b.w;
        float ang = atan2(p.y, p.x);
        float rr = r * (0.62 + 0.2 * vnoise(float2(ang * 2.3 + seed, seed)) + 0.16 * pow(vnoise(float2(ang * 6.5 + seed * 3.0, 1.7)), 3.0));
        float body = d - rr;
        float streak = pow(vnoise(float2(ang * 8.0 + seed * 5.0, seed * 0.7)), 2.5);
        body = min(body, d - (rr + r * 0.26 * streak) + r * 0.02);
        for (int i = 0; i < 7; i++) {
            float h1 = fract(sin(seed * 12.9 + i * 78.2) * 43758.5);
            float h2 = fract(sin(seed * 4.1 + i * 31.7) * 24634.6);
            float a2 = h1 * 6.2831;
            float2 c = float2(cos(a2), sin(a2)) * r * (1.0 + 0.45 * h2);
            body = min(body, length(p - c) - r * (0.04 + 0.07 * h2));
        }
        body += (vnoise(p * 0.42 + seed * 7.0) - 0.5) * r * 0.07 + (vnoise(p * 1.1 + seed) - 0.5) * 1.1;
        for (int i = 0; i < 3; i++) {
            float h1 = fract(sin(seed * 7.3 + i * 51.1) * 13758.5);
            float xx = (h1 - 0.5) * r * 1.0;
            float hb;
            float dr = sdSeg(p, float2(xx, r * 0.3), float2(xx, r * (0.5 + 0.9 * age * (0.4 + h1))), hb) - r * 0.06 * (1.0 - hb * 0.45);
            body = min(body, dr);
        }
        float cv = cover(body, aa * 2.2);
        if (cv <= 0.0 && body > 3.0) discard_fragment();
        float th = saturate(-body / (r * 0.45));
        float2 dir = p / max(d, 0.001);
        float slope = (1.0 - th);
        float lit = dot(dir, float2(-0.55, -0.83)) * slope;
        float3 col = mix(float3(0.82, 0.88, 0.97), float3(0.99, 0.995, 1.0), smoothstep(0.0, 0.7, th));
        col += lit * float3(0.10, 0.09, 0.07);
        col += (vnoise(p * 0.9 + seed) - 0.5) * 0.09 + (vnoise(p * 2.6) - 0.5) * 0.05;
        float g = hash21(floor(p * 1.3) + seed);
        col += step(0.988, g) * (0.5 + 0.5 * sin(u.time * 5.0 + g * 60.0)) * 0.35;
        float rim = (1.0 - smoothstep(0.0, 2.4, body)) * 0.18 * (1.0 - cv);
        float a = cv * mix(0.5, 0.97, smoothstep(0.0, 0.55, th));
        return float4(col * a, a + rim) * alpha;
    }
    if (k < 6.5) {  // four-point sparkle
        float2 q = rot2(p, in.b.y) / r;
        float s = exp(-abs(q.x) * 9.0) * exp(-abs(q.y) * 1.6) + exp(-abs(q.y) * 9.0) * exp(-abs(q.x) * 1.6);
        s += exp(-dot(q, q) * 6.0) * 0.8;
        float a = s * alpha;
        return float4(in.c.rgb * a, a * 0.25);
    }
    int ki = int(k + 0.5);
    if (ki == 8) {  // smoke: soft, lumpy, lit by whatever burst is near
        float2 q = p / r;
        float n = vnoise(q * 1.7 + in.b.z * 3.1 + u.time * 0.03) * 0.6 + vnoise(q * 4.1 - in.b.z) * 0.4;
        float a = saturate(1.0 - length(q) * (0.85 + 0.5 * n)) ;
        a = a * a * alpha;
        return float4(in.c.rgb * a, a);
    }
    if (ki == 9) {  // beam: a line of light (a rising shell's trail, burst light on an edge)
        float hb;
        float dw = sdSeg(p, in.a.xy, in.c.xy, hb);
        float w = in.a.z;
        float core = exp(-(dw * dw) / (w * w) * 1.5);
        float halo = exp(-dw / (w * 2.5)) * 0.35;
        // c.z tapers the line toward its start: a rising shell's trail cools behind the head.
        float taper = mix(1.0, pow(hb, 1.8), in.c.z);
        float3 rgb = in.b.yzw * (core + halo) * alpha * taper;
        return float4(rgb, max(rgb.r, max(rgb.g, rgb.b)) * 0.4);
    }
    // wire
    float hb;
    float dw = sdSeg(p, in.a.xy, in.c.xy, hb) - in.a.z;
    float cv = cover(dw, aa);
    float3 wc = in.b.y + in.b.z + in.b.w > 0.0 ? in.b.yzw : float3(0.06, 0.09, 0.07);
    return float4(wc * cv, cv) * alpha;
}

// ---------------------------------------------------------------- figures

struct FigOut {
    float4 pos [[position]];
    float2 local;
    uint iid [[flat]];
};

vertex FigOut figV(uint vid [[vertex_id]], uint iid [[instance_id]],
                   device const Figure* figs [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Figure F = figs[iid];
    float sc = max(F.f[0].z, 0.01);
    float bodyR = F.f[6].x, headR = F.f[6].y;
    bool hatOnly = F.f[4].w > 0.5;
    float2 lo, hi;
    int species = int(F.f[4].y + 0.5);
    if (hatOnly) { lo = float2(-headR * 2.0, -headR * 1.2); hi = float2(headR * 2.0, headR * 2.6); }
    else if (species == 2) { lo = float2(-40.0, -4.0); hi = float2(40.0, bodyR * 2.0 + headR * 2.2 + 30.0); }
    else if (species == 6) { lo = float2(-bodyR * 3.8, -2.0); hi = float2(bodyR * 3.8, bodyR * 4.8); }
    else if (species == 7) { lo = float2(-bodyR * 5.0, -bodyR * 2.6); hi = float2(bodyR * 5.0, bodyR * 4.6); }
    else if (species == 5) { lo = float2(-bodyR * 1.9, -bodyR * 1.3); hi = float2(bodyR * 1.9, bodyR * 2.2); lo = min(lo, F.f[6].zw - 3.0); hi = max(hi, F.f[6].zw + 3.0); }
    else { lo = float2(-bodyR - 20.0, -6.0); hi = float2(bodyR + 20.0, bodyR * 2.0 + headR * 3.4 + 12.0); }
    float2 t = quadV[vid] * 0.5 + 0.5;
    float2 l = mix(lo, hi, t);
    float2 r = rot2(l, F.f[1].z);
    float2 wp = float2(F.f[0].x + r.x * sc, F.f[0].y - r.y * sc);
    FigOut o;
    o.pos = float4(toNDC(wp, u), 0, 1);
    o.local = l;
    o.iid = iid;
    return o;
}

float3 knit(float3 base, float2 q, float ribs) {
    float rib = 0.5 + 0.5 * sin(q.x * ribs);
    return base * (0.86 + 0.16 * rib) + (vnoise(q * 3.0) - 0.5) * 0.05;
}

void drawHat(thread float4& acc, float2 q, int type, float headR, float3 wool, float aa, float time) {
    if (type == 1) {  // top hat with a band and a cap of snow
        float brim = sdBox(q - float2(0, 0.7), float2(headR * 1.12, 0.8), 0.75);
        float2 cq = q - float2(0, 1.2 + headR * 0.7);
        float crown = sdBox(cq, float2(headR * 0.68 + cq.y * 0.04, headR * 0.72), 0.9);
        float3 felt = float3(0.085, 0.085, 0.10);
        float sheen = exp(-pow((q.x + headR * 0.32) / (headR * 0.22), 2.0)) * 0.09;
        over(acc, felt + sheen, cover(brim, aa));
        over(acc, felt + sheen + 0.02 * saturate(cq.y / headR), cover(crown, aa));
        float band = max(crown, abs(q.y - 2.4) - 1.0);
        over(acc, wool * 0.95, cover(band, aa));
        float cap = max(crown, -(cq.y - headR * 0.72 + 1.3));
        over(acc, float3(0.97, 0.98, 1.0), cover(cap, aa) * 0.95);
    } else if (type == 2) {  // beanie with cuff and pompom
        float2 dq = (q - float2(0, 1.2)) / float2(headR * 1.0, headR * 0.98);
        float dome = max(length(dq) - 1.0, -q.y + 1.2) * headR * 0.98;
        float3 w = knit(wool, q, 2.6);
        float3 n = float3(dq.x, dq.y, sqrt(max(1.0 - dot(dq, dq), 0.0)));
        w *= 0.78 + 0.32 * saturate(dot(n, normalize(float3(-0.5, 0.6, 0.6))));
        over(acc, w, cover(dome, aa));
        float cuff = sdBox(q - float2(0, 1.5), float2(headR * 1.07, 1.75), 1.4);
        float3 cream = knit(float3(0.95, 0.93, 0.88), q, 3.2);
        over(acc, mix(cream, w, 0.12), cover(cuff, aa));
        float2 pp = q - float2(0, 1.2 + headR * 0.98 + 1.4);
        float pr = 2.5 + (vnoise(float2(atan2(pp.y, pp.x) * 3.0, 1.0)) - 0.5) * 0.8;
        float pom = length(pp) - pr;
        float3 pn = float3(pp / pr, 0.6);
        over(acc, float3(0.96, 0.95, 0.92) * (0.82 + 0.25 * saturate(dot(normalize(pn), normalize(float3(-0.5, 0.6, 0.6))))), cover(pom, aa));
    } else if (type == 3) {  // upturned pail
        float hgt = headR * 1.0;
        float2 pq = q - float2(0, 0.6 + hgt * 0.5);
        float wTop = headR * 0.72, wBot = headR * 0.92;
        float halfW = mix(wBot, wTop, saturate(pq.y / hgt + 0.5));
        float pail = max(abs(pq.x) - halfW, abs(pq.y) - hgt * 0.5);
        float rim = sdBox(q - float2(0, 0.7), float2(headR * 1.0, 0.75), 0.6);
        float3 metal = float3(0.46, 0.53, 0.62);
        float band = 0.5 + 0.5 * sin(pq.x / halfW * 3.2 + 1.2);
        metal *= 0.72 + 0.45 * band;
        over(acc, metal, cover(pail, aa));
        over(acc, metal * 1.12, cover(rim, aa));
        float cap = max(pail, -(pq.y - hgt * 0.5 + 1.1));
        over(acc, float3(0.97, 0.98, 1.0), cover(cap, aa) * 0.95);
    } else if (type == 4) {  // earmuffs
        float2 hq = q - float2(0, -headR * 0.78);
        float arc = abs(length(hq) - headR * 1.07) - 1.05;
        arc = max(arc, -hq.y + headR * 0.05);
        float3 bandCol = knit(wool * 0.92, q, 4.0) * (0.8 + 0.3 * saturate(hq.y / headR - hq.x / headR * 0.5));
        over(acc, bandCol, cover(arc, aa));
        for (int s = -1; s <= 1; s += 2) {
            float2 mq = hq - float2(s * headR * 0.98, 0);
            float mr = headR * 0.36 + (vnoise(float2(atan2(mq.y, mq.x) * 3.0, s)) - 0.5) * 0.6;
            float muff = length(mq) - mr;
            float3 mn = normalize(float3(mq / mr, 0.7));
            over(acc, knit(wool, q, 5.0) * (0.75 + 0.35 * saturate(dot(mn, normalize(float3(-0.5, 0.6, 0.6))))), cover(muff, aa));
        }
    }
}

constant float3 woolColors[6] = {
    float3(0.78, 0.13, 0.14), float3(0.93, 0.66, 0.16), float3(0.13, 0.44, 0.30),
    float3(0.16, 0.27, 0.56), float3(0.93, 0.91, 0.84), float3(0.55, 0.20, 0.36)
};

void drawArm(thread float4& acc, float2 p, float side, float ang, float bodyR, float sx, float sy, float aa, float a) {
    float2 sh = float2(side * bodyR * sx * 0.62, bodyR * sy * 1.38);
    float2 dir = float2(side * cos(ang), sin(ang));
    float L = bodyR * 1.35;
    float hb;
    float d = sdSeg(p, sh, sh + dir * L, hb) - mix(0.95, 0.5, hb);
    float2 f1 = sh + dir * L * 0.62;
    float2 dir1 = rot2(dir, side * 0.7);
    d = min(d, sdSeg(p, f1, f1 + dir1 * L * 0.34, hb) - mix(0.6, 0.35, hb));
    float2 f2 = sh + dir * L * 0.84;
    float2 dir2 = rot2(dir, -side * 0.55);
    d = min(d, sdSeg(p, f2, f2 + dir2 * L * 0.2, hb) - 0.4);
    float3 bark = float3(0.31, 0.215, 0.15);
    over(acc, bark, cover(d, aa) * a);
}

fragment float4 figF(FigOut in [[stage_in]], device const Figure* figs [[buffer(0)]], constant U& u [[buffer(1)]]) {
    Figure F = figs[in.iid];
    float2 p = in.local;
    float aa = max(fwidth(p.x), fwidth(p.y)) * 0.9 + 1e-4;
    float alpha = F.f[0].w;
    float facing = F.f[1].x, sy = F.f[1].y, headDx = F.f[1].w;
    float headDy = F.f[2].x, armR = F.f[2].y, armL = F.f[2].z, blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float held = F.f[3].z, side = F.f[3].w;
    int hatType = int(F.f[4].x + 0.5);
    int scarf = int(F.f[4].z + 0.5);
    bool hatOnly = F.f[4].w > 0.5;
    float seed = F.f[5].x, tail = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, headR = F.f[6].y;
    bool armsFront = F.f[6].z > 0.5;
    float mouth = F.f[6].w;
    float3 wool = woolColors[clamp(scarf, 0, 5)];
    float4 acc = float4(0);

    if (hatOnly) {
        drawHat(acc, p, hatType, headR, woolColors[int(fmod(float(hatType) * 2.0, 6.0))], aa, u.time);
        return acc * alpha;
    }

    int species = int(F.f[4].y + 0.5);
    if (species > 0) return drawResident(F, species, p, aa, u.time) * alpha;

    float sx = 1.0 / sqrt(max(sy, 0.4));
    float2 cb = float2(0, bodyR * sy);
    float2 ch = float2(headDx, 2.0 * bodyR * sy + headR * 0.72 + headDy);
    float wa = smoothstep(0.35, 1.0, wake);

    if (!armsFront) {
        drawArm(acc, p, 1.0, armR, bodyR, sx, sy, aa, wa);
        drawArm(acc, p, -1.0, armL, bodyR, sx, sy, aa, wa);
    }

    // Body
    float2 db = (p - cb) / float2(bodyR * sx, bodyR * sy);
    float lb = length(db);
    float bodyD = (lb - 1.0) * bodyR * min(sx, sy);
    float cvb = cover(bodyD, aa);
    if (cvb > 0.0) {
        float3 col = snowLit(min(lb, 0.999) * normalize(db + 1e-5), p, seed, u.time);
        float aoHead = 1.0 - 0.2 * saturate(1.0 - (length(p - ch) - headR) / (headR * 0.55));
        float aoGround = 1.0 - 0.16 * saturate(1.0 - p.y / 3.5);
        over(acc, col * aoHead * aoGround, cvb);
    }
    // Coal buttons
    if (wa > 0.0 && abs(facing) < 0.97) {
        for (int i = 0; i < 2; i++) {
            float2 bc = float2(facing * bodyR * sx * 0.45, cb.y + bodyR * sy * (0.5 - 0.42 * i));
            float br = 1.05;
            float dd = length(p - bc) - br;
            over(acc, coalLit((p - bc) / br), cover(dd, aa) * wa * (1.0 - smoothstep(0.75, 0.97, abs(facing))));
        }
    }
    // Scarf tail, on the side away from where the snowman faces
    float neckY = 2.0 * bodyR * sy + 0.3;
    if (scarf >= 0 && wa > 0.0) {
        float ts = side >= 0.0 ? -1.0 : 1.0;
        float2 t0 = float2(ts * headR * 0.55 + headDx * 0.5, neckY - 0.6);
        float2 tdir = float2(sin(tail), -cos(tail));
        float hb;
        float td = sdSeg(p, t0, t0 + tdir * bodyR * 0.95, hb) - 1.55;
        float3 tc = knit(wool, float2(dot(p - t0, float2(-tdir.y, tdir.x)), hb * 8.0) * 2.0, 2.0);
        tc *= (fmod(floor(hb * 3.999), 2.0) < 0.5) ? 1.0 : 0.88;
        over(acc, tc * 0.95, cover(td, aa) * wa);
        float2 fe = t0 + tdir * bodyR * 0.95;
        for (int i = -1; i <= 1; i++) {
            float2 fs = fe + float2(-tdir.y, tdir.x) * (i * 0.95);
            float fd = sdSeg(p, fs, fs + tdir * 2.0, hb) - 0.35;
            over(acc, wool * 0.85, cover(fd, aa) * wa);
        }
    }
    // Head
    float2 dh = (p - ch) / headR;
    float lh = length(dh);
    float headD = (lh - 1.0) * headR;
    float cvh = cover(headD, aa);
    if (cvh > 0.0) {
        float3 col = snowLit(min(lh, 0.999) * normalize(dh + 1e-5), p + 37.0, seed + 1.0, u.time);
        over(acc, col, cvh);
    }
    // Scarf wrap
    if (scarf >= 0 && wa > 0.0) {
        float2 c = float2(headDx * 0.6, neckY);
        float2 q = p - c;
        q.y += 0.08 * q.x * q.x / headR;
        float sd = sdBox(q, float2(headR * 0.98, 1.85), 1.6);
        float3 sc = knit(wool, p, 2.4);
        float cyl = q.x / (headR * 0.98);
        sc *= 0.78 + 0.3 * saturate(1.0 - pow(cyl + 0.35, 2.0));
        over(acc, sc, cover(sd, aa) * wa);
    }
    // Face
    if (wake > 0.05) {
        float fx = facing;
        float ox = fx * headR * 0.42;
        float sep = headR * 0.33 * (1.0 - 0.32 * abs(fx));
        float ey = ch.y + headR * 0.16;
        float surprise = saturate(-mouth - 0.8) * 5.0;
        float er = 1.1 * (1.0 + 0.25 * surprise) * smoothstep(0.0, 0.6, wake);
        float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
        for (int i = -1; i <= 1; i += 2) {
            float2 ec = float2(ch.x + ox + i * sep, ey) + look * 0.45;
            bool far = (fx > 0.0 && i < 0) || (fx < 0.0 && i > 0);
            float fa = far ? 1.0 - smoothstep(0.6, 0.92, abs(fx)) : 1.0;
            float2 ed = (p - ec) / float2(er, max(er * (1.0 - close), 0.28));
            float dd = (length(ed) - 1.0) * er * max(1.0 - close, 0.28);
            over(acc, coalLit(ed * 0.9), cover(dd, aa) * fa);
        }
        // Mouth: an arc of coal, or a little o when surprised
        float2 mc = float2(ch.x + ox * 1.05, ch.y - headR * 0.42);
        if (surprise > 0.5) {
            float2 md = (p - mc) / float2(1.05, 1.3);
            over(acc, float3(0.09, 0.08, 0.1), cover((length(md) - 1.0) * 1.05, aa) * smoothstep(0.5, 1.0, wake));
        } else {
            for (int k = -2; k <= 2; k++) {
                float2 dc = mc + float2(k * 1.3 * (1.0 - 0.3 * abs(fx)), mouth * 0.28 * k * k);
                float dd = length(p - dc) - 0.52;
                over(acc, float3(0.09, 0.085, 0.1), cover(dd, aa) * smoothstep(0.5, 1.0, wake));
            }
        }
        // Carrot
        float sgn = fx >= 0.0 ? 1.0 : -1.0;
        float2 root = float2(ch.x + fx * headR * 0.62, ch.y - headR * 0.05);
        float2 ndir = normalize(float2(sgn * max(abs(fx), 0.02), -0.12));
        float nl = 1.0 + 6.2 * abs(fx);
        float hb;
        float nd = sdSeg(p, root, root + ndir * nl, hb) - mix(1.4, 0.22, hb);
        float3 carrot = float3(0.97, 0.47, 0.13);
        float lit = 0.8 + 0.3 * saturate((p.y - root.y) / 1.4 + 0.5);
        float ridge = 1.0 - 0.18 * smoothstep(0.25, 0.0, abs(fract(hb * 3.0) - 0.5) - 0.32);
        over(acc, carrot * lit * ridge, cover(nd, aa) * smoothstep(0.3, 0.8, wake));
    }
    // Hat
    if (hatType > 0 && wa > 0.0) {
        float2 anchor = ch + float2(facing * headR * 0.08, headR * 0.8);
        float2 q = rot2(p - anchor, -headDx * 0.03);
        float4 hacc = float4(0);
        drawHat(hacc, q, hatType, headR, hatType == 2 ? wool : woolColors[(clamp(scarf, 0, 5) + 3) % 6], aa, u.time);
        over(acc, hacc.a > 0.0 ? hacc.rgb / hacc.a : float3(0), hacc.a * wa);
    }
    if (armsFront) {
        drawArm(acc, p, 1.0, armR, bodyR, sx, sy, aa, wa);
        drawArm(acc, p, -1.0, armL, bodyR, sx, sy, aa, wa);
    }
    // Snowball in hand
    if (held > 0.1) {
        float ang = side > 0.0 ? armR : armL;
        float2 sh = float2(side * bodyR * sx * 0.62, bodyR * sy * 1.38);
        float2 hc = sh + float2(side * cos(ang), sin(ang)) * bodyR * 1.35 * 0.95;
        float2 dd = (p - hc) / held;
        float cv = cover((length(dd) - 1.0) * held, aa);
        if (cv > 0.0) over(acc, snowLit(min(length(dd), 0.999) * normalize(dd + 1e-5), p * 2.0, seed + 5.0, u.time), cv);
    }
    float3 L = F.f[7].rgb;
    acc.rgb = acc.rgb * (1.0 + L * 0.8) + L * 0.05 * acc.a;
    return acc * alpha;
}
"""#
