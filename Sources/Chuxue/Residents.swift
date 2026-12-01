import Foundation

/// Who lives on the Dock. Every species walks, hops, gets picked up and flung the same way;
/// they differ in how they look and in what they do when left alone.
enum Species: Int {
    case snowman = 0, yukata = 1, lion = 2, rabbit = 3, mejiro = 4, frog = 5, squirrel = 6, magpie = 7
}

extension SceneID {
    var species: Species? {
        switch self {
        case .snow, .countdown: return .snowman
        case .fireworks: return .yukata
        case .lunarNewYear: return .lion
        case .midAutumn: return .rabbit
        case .sakura: return .mejiro
        case .rain: return .frog
        case .autumn: return .squirrel
        case .qixi: return .magpie
        default: return nil
        }
    }
}

/// Figures other than snowmen. Same Figure record as the snowman:
/// f0 x, y, scale, alpha    f1 facing, squash, lean, headDx    f2 headDy, arm (side), arm (other), blink
/// f3 look.xy, prop, side   f4 style, species, palette, 0      f5 seed, prop angle, squint, wake
/// f6 bodyR, headR, armsFront, mouth                           f7 light rgb, 0
let residentShaderSource = #"""

float3 clayLit(float3 base, float2 d) {
    float r2 = dot(d, d);
    float3 n = float3(d.x, d.y, sqrt(max(1.0 - r2, 0.0)));
    float3 L = normalize(float3(-0.55, 0.62, 0.56));
    float ndl = dot(n, L);
    float wrap = saturate((ndl + 0.5) / 1.5);
    float3 col = base * mix(0.6, 1.07, pow(wrap, 0.85));
    col += base * float3(0.09, 0.05, 0.02) * saturate(-n.y);
    float rim = pow(saturate(1.0 - n.z), 3.0);
    col = mix(col, col * 1.18 + 0.03, rim * 0.22);
    float spec = pow(saturate(dot(reflect(-L, n), float3(0, 0, 1))), 20.0) * 0.1;
    return col + spec;
}

float sdTaper(float2 p, float y0, float y1, float w0, float w1, float r) {
    float t = saturate((p.y - y0) / (y1 - y0));
    float w = mix(w0, w1, t);
    float2 q = float2(abs(p.x) - w + r, max(y0 - p.y, p.y - y1) + r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float flowerSD(float2 q, float r, float rot) {
    float a = atan2(q.y, q.x) + rot;
    return length(q) - r * (0.58 + 0.42 * abs(cos(a * 2.5)));
}

// Yukata: ground colour, motif colour, obi, motif kind (0 asagao, 1 stripes, 2 dots)
constant float3 yuBase[6] = { float3(0.13, 0.18, 0.38), float3(0.95, 0.94, 0.9), float3(0.96, 0.66, 0.7),
                              float3(0.12, 0.14, 0.26), float3(0.58, 0.8, 0.7), float3(0.78, 0.16, 0.2) };
constant float3 yuMotif[6] = { float3(0.96, 0.95, 0.92), float3(0.22, 0.33, 0.66), float3(0.86, 0.24, 0.36),
                               float3(0.36, 0.43, 0.6), float3(0.97, 0.97, 0.94), float3(0.98, 0.9, 0.86) };
constant float3 yuObi[6] = { float3(0.98, 0.76, 0.22), float3(0.84, 0.18, 0.24), float3(0.46, 0.32, 0.62),
                             float3(0.74, 0.7, 0.62), float3(0.96, 0.5, 0.2), float3(0.98, 0.84, 0.42) };
constant int yuKind[6] = { 0, 0, 0, 1, 2, 0 };

float3 yukataCloth(int pal, float2 mp, float2 shade, float seed) {
    float3 base = yuBase[pal];
    float3 col = base;
    int kind = yuKind[pal];
    if (kind == 0) {
        float2 g = mp / 6.2;
        float row = floor(g.y);
        g.x += fmod(abs(row), 2.0) * 0.5;
        float2 cell = floor(g);
        float2 f = (fract(g) - 0.5) * 6.2;
        float h = hash21(cell + float(pal) * 7.0 + seed);
        float d = flowerSD(f + float2(h - 0.5, 0.0) * 1.2, 1.75 + h * 0.5, h * 6.28);
        float fm = saturate(0.5 - d / 0.35);
        col = mix(col, yuMotif[pal], fm);
        col = mix(col, mix(yuMotif[pal], float3(0.98, 0.86, 0.5), 0.5), saturate(0.5 - (length(f + float2(h - 0.5, 0.0) * 1.2) - 0.45) / 0.3));
    } else if (kind == 1) {
        float s = abs(fract(mp.x / 2.3) - 0.5) * 2.3;
        col = mix(col, yuMotif[pal], saturate(0.5 - (s - 0.32) / 0.25) * 0.85);
    } else {
        float2 g = mp / 3.6;
        g.x += fmod(abs(floor(g.y)), 2.0) * 0.5;
        float d = length((fract(g) - 0.5) * 3.6) - 0.62;
        col = mix(col, yuMotif[pal], saturate(0.5 - d / 0.3));
    }
    col *= 0.95 + 0.05 * sin(mp.x * 1.4 + seed);
    return clayLit(col, shade);
}

void kidHair(thread float4& acc, float2 p, float2 ch, float hr, float facing, int style, float aa, bool back) {
    float3 hairC = float3(0.085, 0.07, 0.075);
    float fs = facing >= 0.0 ? 1.0 : -1.0;
    if (back) {
        if (style == 3) {  // ponytail behind the head
            float2 tq = rot2(p - (ch + float2(-fs * hr * (0.55 + 0.4 * abs(facing)), hr * 0.05)), fs * 0.5);
            float d = length(tq / float2(hr * 0.42, hr * 0.7)) - 1.0;
            over(acc, hairC * 1.1, cover(d * hr * 0.42, aa));
        }
        return;
    }
    float2 fc = ch + float2(facing * hr * 0.42, -hr * 0.1);
    float cap = length(p - (ch + float2(-facing * hr * 0.04, hr * 0.1))) - hr * 1.07;
    float d;
    if (style == 2 || style == 4) {
        float jag = hr * 0.1 * abs(sin((p.x - ch.x) * 1.6));
        d = max(cap, (ch.y + hr * 0.2 - jag) - p.y);
        float side = max(cap, max(abs(p.x - fc.x) - hr * 0.62, (ch.y - hr * 0.05) - p.y));
        d = min(d, max(side, -(abs(p.x - fc.x) - hr * 0.7)));
    } else {
        float face = sdBox(p - (fc + float2(0, -hr * 0.22)), float2(hr * 0.6, hr * 0.56), hr * 0.18);
        d = max(cap, -face);
        float cut = style == 3 ? ch.y - hr * 0.15 : ch.y - hr * 0.5;
        d = max(d, cut - p.y);
    }
    if (style == 1) {
        for (int s = -1; s <= 1; s += 2) d = min(d, length(p - (ch + float2(s * hr * 0.56, hr * 0.86))) - hr * 0.38);
    }
    float2 hq = (p - ch) / (hr * 1.07);
    float sheen = exp(-pow((length(hq + float2(0.1, -0.05)) - 0.72) / 0.09, 2.0)) * saturate(0.4 - hq.x * 0.6 + hq.y * 0.5);
    float3 hc = clayLit(hairC, saturate(length(hq)) * normalize(hq + 1e-4) * 0.9) + sheen * 0.16;
    over(acc, hc, cover(d, aa));
    if (style == 3) {  // a kanzashi flower
        float2 kp = p - (ch + float2(fs * hr * 0.55, hr * 0.72));
        float fd = flowerSD(kp, hr * 0.3, 0.3);
        over(acc, clayLit(float3(0.98, 0.56, 0.68), kp / (hr * 0.32)), cover(fd, aa));
        over(acc, float3(1.0, 0.9, 0.55), cover(length(kp) - hr * 0.08, aa));
    }
    if (style == 4) {  // a fox mask pushed to the side of the head
        float2 mp = rot2(p - (ch + float2(-fs * hr * 0.78, hr * 0.42)), -fs * 0.5);
        float md = (length(mp / float2(hr * 0.42, hr * 0.5)) - 1.0) * hr * 0.42;
        for (int s = -1; s <= 1; s += 2) {
            float2 e = mp - float2(s * hr * 0.26, hr * 0.42);
            md = min(md, max(length(e) - hr * 0.16, -e.y));
        }
        over(acc, clayLit(float3(0.97, 0.96, 0.93), mp / (hr * 0.5)), cover(md, aa));
        for (int s = -1; s <= 1; s += 2) {
            float2 e = rot2(mp - float2(s * hr * 0.17, hr * 0.06), s * 0.5);
            over(acc, float3(0.86, 0.14, 0.14), cover(length(e / float2(1.0, 0.35)) - hr * 0.12, aa));
        }
        over(acc, float3(0.1, 0.08, 0.08), cover(length(mp - float2(0, -hr * 0.28)) - hr * 0.06, aa));
    }
}

void kidSleeve(thread float4& acc, float2 p, float2 sh, float ang, float s, float L, int pal, float seed, float aa,
               thread float2& hand) {
    float a = ang - 0.6;
    float2 dir = float2(s * cos(a), sin(a));
    float hb;
    float arm = sdSeg(p, sh, sh + dir * L * 0.8, hb) - 2.2;
    float2 mid = sh + dir * L * 0.5;
    float2 pq = p - (mid + float2(0, -2.6));
    float pouch = sdBox(pq, float2(2.3, 2.5), 1.6);
    float d = min(arm, pouch);
    float2 sp = float2((p.x - sh.x) / 3.0, (p.y - mid.y) / 6.0);
    over(acc, yukataCloth(pal, p * 1.0 + float2(s * 9.0, 0), clamp(sp, -0.9, 0.9), seed), cover(d, aa));
    hand = sh + dir * L;
    float hd = length(p - hand) - 1.45;
    over(acc, clayLit(float3(0.99, 0.84, 0.73), (p - hand) / 1.45), cover(hd, aa));
}

void uchiwa(thread float4& acc, float2 p, float2 hand, float ang, int pal, float aa) {
    float2 dir = float2(sin(ang), cos(ang));
    float hb;
    float hdl = sdSeg(p, hand - dir * 0.6, hand + dir * 3.4, hb) - 0.42;
    over(acc, float3(0.72, 0.56, 0.36), cover(hdl, aa));
    float2 c = hand + dir * 7.0;
    float2 q = rot2(p - c, ang);
    float face = length(q / float2(4.1, 3.7)) - 1.0;
    float fd = face * 3.7;
    float3 paper = float3(0.97, 0.95, 0.9);
    float rib = abs(fract(atan2(q.y + 3.7, q.x) * 5.0) - 0.5);
    paper *= 0.95 + 0.05 * smoothstep(0.1, 0.0, rib);
    // A goldfish, or a blue wave, painted on the paper
    float3 ink = pal % 2 == 0 ? float3(0.88, 0.22, 0.16) : float3(0.18, 0.32, 0.66);
    float2 g = q - float2(-0.6, 0.2);
    float fish = length(g / float2(1.6, 1.0)) - 1.0;
    float tail = length((g - float2(1.9, 0)) / float2(0.8, 1.1)) - 1.0;
    float paint = min(fish, max(tail, -(g.x - 1.3)));
    paper = mix(paper, ink, saturate(0.5 - paint * 1.4 / 0.6));
    over(acc, clayLit(paper, q / float2(4.6, 4.2) * 0.6), cover(fd, aa));
    over(acc, float3(0.32, 0.26, 0.2), cover(abs(fd) - 0.28, aa) * 0.6);
}

float4 drawKid(Figure F, float2 p, float aa, float time) {
    float facing = F.f[1].x, sy = F.f[1].y, headDx = F.f[1].w;
    float headDy = F.f[2].x, armA = F.f[2].y, armB = F.f[2].z, blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float side = F.f[3].w;
    int style = int(F.f[4].x + 0.5);
    int pal = clamp(int(F.f[4].z + 0.5), 0, 5);
    float seed = F.f[5].x, fanAng = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, hr = F.f[6].y;
    float mouth = F.f[6].w;
    float4 acc = float4(0);

    float shoulderY = bodyR * 2.0 * sy;
    float wb = bodyR * 0.8, wt = bodyR * 0.6;
    float obiC = bodyR * 1.18 * sy, obiH = bodyR * 0.2;
    float2 ch = float2(headDx, shoulderY + hr * 0.8 + headDy);
    float fs = facing >= 0.0 ? 1.0 : -1.0;
    float L = bodyR * 0.95;

    // Geta
    for (int s = -1; s <= 1; s += 2) {
        float2 g = p - float2(s * 2.4 + facing * 1.4, 0.55);
        over(acc, clayLit(float3(0.58, 0.4, 0.25), g / float2(1.9, 1.2)), cover(sdBox(g, float2(1.8, 0.6), 0.35), aa));
    }
    // The bow of the obi, behind
    float2 bowC = float2(-facing * wt * 0.9, obiC + 0.4);
    for (int s = -1; s <= 1; s += 2) {
        float2 b = rot2(p - bowC - float2(s * (wt * (1.0 - abs(facing) * 0.6) + 1.4), 0.6), s * 0.45);
        float d = length(b / float2(3.0, 2.2)) - 1.0;
        float3 oc = yuObi[pal] * 1.02;
        oc = mix(oc, float3(1.0), 0.15);
        over(acc, clayLit(oc, clamp(b / float2(3.0, 2.2), -0.95, 0.95)), cover(d * 2.2, aa));
    }
    kidHair(acc, p, ch, hr, facing, style, aa, true);

    // Sleeves: f2.y is the arm on +x, f2.z the one on -x; the fan is in the hand on `side`.
    float2 shR = float2(wt * 0.95, shoulderY - 2.0), shL = float2(-wt * 0.95, shoulderY - 2.0);
    float2 handR = float2(0), handL = float2(0);
    bool rFar = facing < -0.35, lFar = facing > 0.35;
    bool fanR = side > 0.0;
    if (rFar) { kidSleeve(acc, p, shR, armA, 1.0, L, pal, seed, aa, handR); if (fanR) uchiwa(acc, p, handR, fanAng, pal, aa); }
    if (lFar) { kidSleeve(acc, p, shL, armB, -1.0, L, pal, seed, aa, handL); if (!fanR) uchiwa(acc, p, handL, fanAng, pal, aa); }

    // Robe
    float dRobe = sdTaper(p, 1.1, shoulderY, wb, wt, 2.2);
    if (dRobe < aa * 2.0) {
        float t = saturate((p.y - 1.1) / (shoulderY - 1.1));
        float halfW = mix(wb, wt, t);
        float2 sh = float2(clamp(p.x / halfW, -0.97, 0.97), (t - 0.55) * 0.35);
        float3 col = yukataCloth(pal, p + float2(facing * 3.0, 0), sh, seed);
        // Collar: left over right, so the line from the viewer's right shoulder lies on top.
        float fx = facing * wt * 0.5;
        float vis = 1.0 - smoothstep(0.5, 0.9, abs(facing));
        float hb;
        float under = sdSeg(p, float2(-2.0 + fx, shoulderY + 0.4), float2(0.8 + fx, obiC + obiH), hb);
        float top = sdSeg(p, float2(2.0 + fx, shoulderY + 0.4), float2(-1.3 + fx, obiC + obiH), hb);
        float3 collar = mix(yuBase[pal], yuMotif[pal], 0.15) * 0.8;
        col = mix(col, float3(0.96, 0.95, 0.92), saturate(0.5 - (under - 1.25) / 0.4) * vis);
        col = mix(col, collar, saturate(0.5 - (under - 0.65) / 0.4) * vis);
        col = mix(col, float3(0.96, 0.95, 0.92), saturate(0.5 - (top - 1.25) / 0.4) * vis);
        col = mix(col, collar, saturate(0.5 - (top - 0.65) / 0.4) * vis);
        // Obi with a cord
        float ob = abs(p.y - obiC) - obiH;
        float3 oc = clayLit(yuObi[pal], float2(sh.x, (p.y - obiC) / obiH * 0.4));
        oc *= 0.94 + 0.06 * step(0.5, fract((p.y - obiC) * 0.7));
        col = mix(col, oc, saturate(0.5 - ob / 0.4));
        col = mix(col, mix(yuObi[(pal + 2) % 6], float3(0.9, 0.2, 0.3), 0.5), saturate(0.5 - (abs(p.y - obiC + 0.4) - 0.3) / 0.3));
        float ao = 1.0 - 0.18 * saturate(1.0 - (length(p - ch) - hr) / (hr * 0.5));
        over(acc, col * ao, cover(dRobe, aa));
    }

    // Neck and head
    over(acc, clayLit(float3(0.97, 0.8, 0.69), float2((p.x - ch.x) / 2.4, 0)), cover(sdBox(p - float2(ch.x * 0.6, shoulderY + 0.6), float2(2.0, 1.6), 0.8), aa));
    float headD = length(p - ch) - hr;
    if (headD < aa * 2.0) {
        float2 dh = (p - ch) / hr;
        float3 skin = clayLit(float3(0.99, 0.85, 0.74), min(length(dh), 0.999) * normalize(dh + 1e-5));
        over(acc, skin, cover(headD, aa));
    }
    // Face
    if (wake > 0.05) {
        float2 fc = ch + float2(facing * hr * 0.42, -hr * 0.12) + look * 0.5;
        float sep = hr * 0.33 * (1.0 - 0.35 * abs(facing));
        float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
        for (int i = -1; i <= 1; i += 2) {
            bool far = (facing > 0.0 && i < 0) || (facing < 0.0 && i > 0);
            float fa = far ? 1.0 - smoothstep(0.3, 0.6, abs(facing)) : 1.0;
            float2 bc = fc + float2(i * sep * 1.12, -hr * 0.26);
            over(acc, float3(0.98, 0.56, 0.56), cover(length((p - bc) / float2(1.35, 0.8)) - 1.0, aa * 0.8) * 0.4 * fa);
            float2 ec = fc + float2(i * sep, hr * 0.04);
            float er = 0.95;
            float2 ed = (p - ec) / float2(er * 0.9, max(er * 1.15 * (1.0 - close), 0.22));
            float dd = (length(ed) - 1.0) * er * max(1.0 - close, 0.25);
            over(acc, float3(0.13, 0.08, 0.07), cover(dd, aa) * fa);
            over(acc, float3(1.0), cover(length(p - ec - float2(-0.3, 0.35)) - 0.28, aa) * fa * (1.0 - close));
        }
        float2 mc = fc + float2(0, -hr * 0.36);
        if (mouth < -0.5) {
            float2 md = (p - mc) / float2(0.9, 1.1);
            over(acc, float3(0.55, 0.16, 0.18), cover((length(md) - 1.0) * 0.9, aa));
        } else {
            float hb;
            float2 q = p - mc;
            q.y -= 0.12 * q.x * q.x * mouth;
            float md = sdSeg(q, float2(-0.9, 0), float2(0.9, 0), hb) - 0.24;
            over(acc, float3(0.42, 0.16, 0.14), cover(md, aa));
        }
    }
    kidHair(acc, p, ch, hr, facing, style, aa, false);

    // Arms on the near side, and the fan
    if (!rFar) { kidSleeve(acc, p, shR, armA, 1.0, L, pal, seed, aa, handR); if (fanR) uchiwa(acc, p, handR, fanAng, pal, aa); }
    if (!lFar) { kidSleeve(acc, p, shL, armB, -1.0, L, pal, seed, aa, handL); if (!fanR) uchiwa(acc, p, handL, fanAng, pal, aa); }
    return acc;
}

// Southern lions: red (Guan Yu), yellow (Liu Bei). Main, fur trim, accent.
constant float3 lionMain[2] = { float3(0.84, 0.12, 0.1), float3(0.97, 0.72, 0.16) };
constant float3 lionFur[2] = { float3(0.98, 0.97, 0.94), float3(0.98, 0.97, 0.94) };
constant float3 lionAcc[2] = { float3(0.98, 0.78, 0.28), float3(0.16, 0.5, 0.36) };

float furEdge(float2 q, float r, float bumps, float amp) {
    float a = atan2(q.y, q.x);
    return length(q) - (r + amp * (0.5 + 0.5 * cos(a * bumps)));
}

void lionLeg(thread float4& acc, float2 p, float2 hip, float swing, float lift, float3 pants, float3 fur, float aa, float dark, float dangle) {
    float2 foot = float2(hip.x + swing, mix(1.3 + lift, hip.y - 7.8, saturate(dangle)));
    float hb;
    float d = sdSeg(p, hip, foot + float2(0, 1.6), hb) - mix(2.7, 2.2, hb);
    float2 n = float2((p.x - hip.x - swing * hb) / 2.6, 0.0);
    over(acc, clayLit(pants * dark, clamp(n, -0.95, 0.95)), cover(d, aa));
    float cuff = furEdge(p - (foot + float2(0, 2.4)), 2.5, 9.0, 0.5);
    over(acc, clayLit(fur * dark, (p - foot - float2(0, 2.4)) / 3.2), cover(cuff, aa));
    float shoe = length((p - foot - float2(0.6, 0.4)) / float2(2.6, 1.3)) - 1.0;
    over(acc, clayLit(float3(0.09, 0.08, 0.09), (p - foot) / 3.0) + 0.02, cover(shoe * 1.3, aa));
}

float4 drawLion(Figure F, float2 p, float aa, float time) {
    float facing = F.f[1].x, sy = F.f[1].y, headDx = F.f[1].w;
    float headDy = F.f[2].x, gait = F.f[2].y, rear = F.f[2].z, blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float side = F.f[3].w;
    int pal = clamp(int(F.f[4].x + 0.5), 0, 1);
    float seed = F.f[5].x, tail = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, hr = F.f[6].y, jaw = saturate(F.f[6].w);
    float3 M = lionMain[pal], FU = lionFur[pal], A = lionAcc[pal];
    float s = side;
    float4 acc = float4(0);
    // Rearing (采青): the front dancer is lifted; the cloth pivots up about the back dancer's hips.
    float L = rear * 15.0;
    float2 pivot = float2(-s * 20.0, 9.0 * sy);
    float th = atan2(L, 22.0) * s;
    float2 hc = float2(headDx - s * L * 0.15, 2.0 * bodyR * sy + hr * 0.72 + headDy + L);
    float2 pb = rot2(p - pivot, -th) + pivot;
    float dangle = rear * 1.6;

    // Legs on the far side
    float sw = sin(gait), sw2 = sin(gait + 3.14159);
    lionLeg(acc, p, float2(s * 2.0 - s * 1.5 - s * L * 0.15, 9.0 * sy + L), sw2 * 2.6, max(sw2, 0.0) * 1.6, M, FU, aa, 0.78, dangle);
    lionLeg(acc, p, float2(-s * 20.0 - s * 1.5, 9.0 * sy), sw * 2.6, max(sw, 0.0) * 1.6, M, FU, aa, 0.78, 0.0);

    // The tail, then the cloth body over the back dancer
    float2 tc = float2(-s * 31.0, 15.0 * sy + tail * 2.5);
    float td = furEdge(rot2(p - tc, tail * 0.6), 3.6, 8.0, 1.0);
    over(acc, clayLit(mix(M, FU, 0.55), (p - tc) / 4.6), cover(td, aa));
    float2 bc = float2(-s * 15.5, 12.5 * sy);
    float2 br = float2(15.5, 8.6 * sy);
    float2 bq = (pb - bc) / br;
    float body = (length(bq) - 1.0) * min(br.x, br.y);
    body = max(body, 2.2 - pb.y);
    if (body < aa * 2.0) {
        float3 col = M;
        // Fish scales in rows
        float2 g = (pb - bc) / float2(3.3, 2.7);
        g.x += fmod(abs(floor(g.y)), 2.0) * 0.5;
        float2 f = fract(g) - float2(0.5, 0.0);
        float arc = abs(length(f) - 0.5);
        col = mix(col, A, (1.0 - smoothstep(0.05, 0.12, arc)) * step(0.0, f.y) * 0.9);
        col = clayLit(col, clamp(bq * float2(0.9, 1.0), -0.95, 0.95));
        // A fringe of fur along the hem
        float hem = abs(pb.y - (bc.y - br.y * sqrt(max(1.0 - bq.x * bq.x, 0.0))));
        col = mix(col, clayLit(FU, float2(bq.x, -0.6)), (1.0 - smoothstep(1.0, 1.8, hem)) * step(pb.y, bc.y));
        over(acc, col, cover(body, aa));
    }
    // A ridge of pompoms along the spine
    for (int i = 0; i < 6; i++) {
        float u = (float(i) + 0.5) / 6.0;
        float xx = mix(-0.85, 0.75, u);
        float2 c = bc + float2(-s * xx * br.x, br.y * sqrt(max(1.0 - xx * xx, 0.0)) + 0.6);
        float pd = length(pb - c) - 1.9;
        over(acc, clayLit(i % 2 == 0 ? FU : A, (pb - c) / 2.0), cover(pd, aa));
    }
    // Near legs
    lionLeg(acc, p, float2(s * 2.0 + s * 1.5 - s * L * 0.15, 9.0 * sy + L), sw * 2.6, max(sw, 0.0) * 1.6, M, FU, aa, 1.0, dangle);
    lionLeg(acc, p, float2(-s * 20.0 + s * 1.5, 9.0 * sy), sw2 * 2.6, max(sw2, 0.0) * 1.6, M, FU, aa, 1.0, 0.0);

    // Head: a halo of fur, the dome, ears
    float mane = furEdge(p - hc, hr * 1.06, 15.0, 1.6);
    over(acc, clayLit(FU, clamp((p - hc) / (hr * 1.15), -0.95, 0.95)), cover(mane, aa));
    for (int e = -1; e <= 1; e += 2) {
        float2 ec = hc + float2(e * hr * 0.84 - facing * hr * 0.1, hr * 0.62);
        float ed = length((p - ec) / float2(3.0, 4.0)) - 1.0;
        over(acc, clayLit(M * 0.95, (p - ec) / 4.0), cover(ed * 3.0, aa));
        over(acc, clayLit(FU, (p - ec) / 3.0), cover((length((p - ec - float2(0, -0.6)) / float2(1.6, 2.4)) - 1.0) * 1.6, aa));
    }
    float headD = length(p - hc) - hr;
    if (headD < aa * 2.0) {
        float2 dh = (p - hc) / hr;
        float3 col = clayLit(M, min(length(dh), 0.999) * normalize(dh + 1e-5));
        // A gold band over the brow
        float band = abs(length(p - hc - float2(facing * hr * 0.2, -hr * 0.55)) - hr * 1.05) - 1.1;
        col = mix(col, clayLit(A, dh * 0.9), cover(band, aa) * step(hc.y + hr * 0.25, p.y));
        // Cheek swirls
        for (int c = -1; c <= 1; c += 2) {
            float2 cc = hc + float2(c * hr * 0.6 + facing * hr * 0.25, -hr * 0.12);
            float sd = abs(length(p - cc) - 2.0) - 0.5;
            col = mix(col, A, cover(sd, aa) * 0.85);
        }
        over(acc, col, cover(headD, aa));
    }
    float2 fc = hc + float2(facing * hr * 0.3, 0);
    // Horn and mirror
    float hb;
    float horn = sdSeg(p, hc + float2(facing * hr * 0.25, hr * 0.85), hc + float2(facing * hr * 0.32, hr * 1.22), hb) - mix(2.0, 0.7, hb);
    over(acc, clayLit(A, float2((p.x - hc.x) / 3.0, 0.3)), cover(horn, aa));
    float2 mc = hc + float2(facing * hr * 0.27, hr * 0.56);
    float mirror = length(p - mc) - 2.3;
    over(acc, clayLit(A, (p - mc) / 2.9), cover(mirror - 0.6, aa));
    over(acc, mix(float3(0.78, 0.86, 0.95), float3(1.0), saturate(0.6 - (p.x - mc.x) * 0.3 + (p.y - mc.y) * 0.3)), cover(mirror, aa));
    // Eyes: big, bulging, with lids that blink and lashes of fur
    float close = max(max(blink, squint * 0.6), 1.0 - smoothstep(0.2, 0.7, wake));
    for (int i = -1; i <= 1; i += 2) {
        bool far = (facing > 0.0 && i < 0) || (facing < 0.0 && i > 0);
        float fa = far ? 1.0 - smoothstep(0.45, 0.85, abs(facing)) : 1.0;
        float2 ec = fc + float2(i * hr * 0.34 * (1.0 - 0.3 * abs(facing)), hr * 0.18);
        float er = 3.3;
        float ball = length(p - ec) - er;
        float4 eacc = float4(0);
        over(eacc, clayLit(float3(0.98, 0.97, 0.94), (p - ec) / er), cover(ball, aa));
        float2 ic = ec + look * 1.1;
        over(eacc, float3(0.07, 0.06, 0.07), cover(length(p - ic) - 1.9, aa));
        over(eacc, float3(1.0), cover(length(p - ic - float2(-0.6, 0.7)) - 0.55, aa));
        // The lid comes down from above
        float lidY = ec.y + er - close * er * 2.1;
        float lid = max(ball, lidY - p.y);
        over(eacc, clayLit(A, (p - ec) / er), cover(lid, aa));
        over(eacc, A * 0.6, cover(max(ball, abs(p.y - lidY) - 0.35), aa) * step(0.05, close));
        over(acc, eacc.a > 0.0 ? eacc.rgb / eacc.a : float3(0), eacc.a * fa);
        float lash = furEdge(p - (ec + float2(0, er * 0.95)), er * 0.95, 7.0, 0.7);
        lash = max(lash, -(p.y - ec.y - er * 0.55));
        over(acc, clayLit(FU, (p - ec) / (er * 1.4)), cover(lash, aa) * fa);
    }
    // Mouth: the lower jaw drops open over a red mouth and a row of teeth
    float2 jc = fc + float2(0, -hr * 0.5);
    float open = jaw * 4.2;
    float2 mq = (p - (jc + float2(0, -open * 0.45))) / float2(hr * 0.5, 0.9 + open * 0.55);
    float mouthD = (length(mq) - 1.0) * (0.9 + open * 0.55);
    over(acc, float3(0.45, 0.03, 0.05), cover(mouthD, aa) * step(0.02, jaw));
    float teeth = max(mouthD, (jc.y - 0.9) - p.y);
    over(acc, float3(0.98, 0.97, 0.92), cover(max(teeth, abs(fract((p.x - jc.x) / 1.6) - 0.5) * 1.6 - 0.62), aa) * step(0.02, jaw));
    float2 lj = jc + float2(0, -open - 2.2);
    float ljD = length((p - lj) / float2(hr * 0.52, 2.4)) - 1.0;
    over(acc, clayLit(M, (p - lj) / float2(hr * 0.6, 3.0)), cover(ljD * 2.4, aa));
    float beard = furEdge((p - (lj + float2(0, -1.6))) / float2(1.0, 0.6), hr * 0.5, 11.0, 1.0);
    beard = max(beard * 0.6, p.y - lj.y);
    over(acc, clayLit(FU, (p - lj) / float2(hr * 0.6, 3.4)), cover(beard, aa));
    // Nose: wide and gold
    float2 nc = fc + float2(0, -hr * 0.16);
    float nose = (length((p - nc) / float2(3.8, 2.3)) - 1.0) * 2.3;
    over(acc, clayLit(A, (p - nc) / float2(4.2, 2.8)), cover(nose, aa));
    for (int i = -1; i <= 1; i += 2) over(acc, float3(0.12, 0.04, 0.04), cover(length((p - nc - float2(i * 1.5, -0.6)) / float2(0.8, 0.5)) - 1.0, aa * 2.0));
    return acc;
}

// Jade rabbits: white, cream, pale grey.
constant float3 rabbitFur[3] = { float3(0.97, 0.96, 0.95), float3(0.98, 0.92, 0.82), float3(0.86, 0.86, 0.88) };

float4 drawRabbit(Figure F, float2 p, float aa, float time) {
    float facing = F.f[1].x, sy = F.f[1].y, headDx = F.f[1].w;
    float headDy = F.f[2].x, earA = F.f[2].y, earB = F.f[2].z, blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float prop = F.f[3].z, side = F.f[3].w;
    int pal = clamp(int(F.f[4].x + 0.5), 0, 2);
    float seed = F.f[5].x, propAng = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, hr = F.f[6].y, nose = F.f[6].w;
    float3 fur = rabbitFur[pal];
    float3 pink = float3(0.98, 0.7, 0.74);
    float s = side;
    float4 acc = float4(0);
    float2 hc = float2(headDx + facing * 1.5, 2.0 * bodyR * sy + hr * 0.72 + headDy);

    // Cotton tail, behind
    float2 tc = float2(-s * bodyR * 1.05, bodyR * 0.75 * sy);
    over(acc, clayLit(fur, (p - tc) / 3.2), cover(furEdge(p - tc, 2.6, 9.0, 0.5), aa));
    // Body: a soft pear, sitting
    float2 bc = float2(-s * 1.2, bodyR * 0.92 * sy);
    float2 br = float2(bodyR * 1.12, bodyR * 0.98 * sy);
    float2 bq = (p - bc) / br;
    float body = (length(bq) - 1.0) * min(br.x, br.y);
    float2 cc = float2(s * 1.5, bodyR * 1.55 * sy);
    float chest = length((p - cc) / float2(bodyR * 0.72, bodyR * 0.7)) - 1.0;
    body = min(body, chest * bodyR * 0.7);
    if (body < aa * 2.0) {
        float3 col = clayLit(fur, clamp(bq, -0.95, 0.95));
        col = mix(col, col * 1.04 + 0.02, saturate(1.0 - length((p - cc) / (bodyR * 0.7))) * 0.6);
        over(acc, col, cover(body, aa));
    }
    // Hind foot
    float2 fc0 = float2(s * 2.4, 1.4);
    over(acc, clayLit(fur * 0.97, (p - fc0) / float2(4.6, 2.0)), cover((length((p - fc0) / float2(4.4, 1.5)) - 1.0) * 1.5, aa));
    // The pestle for pounding: upright in front of the chest, behind the head; prop 2 = held, propAng = lift 0…1
    float px = s * (bodyR * 0.45 + 4.2);
    float gy = bodyR * 0.95 * sy + 1.0 + propAng * 8.0;
    if (prop > 1.5) {
        float hb;
        float st = sdSeg(p, float2(px, gy - 7.0), float2(px, gy + 21.0), hb) - mix(1.35, 0.95, hb);
        st = min(st, length(p - float2(px, gy + 21.0)) - 1.25);
        float3 w = clayLit(float3(0.84, 0.66, 0.46), float2((p.x - px) / 1.3, 0.25));
        over(acc, w, cover(st, aa));
    }
    // Ears: long, a little apart, pink inside; they lean with earA / earB
    for (int e = -1; e <= 1; e += 2) {
        float ang = e > 0 ? earA : earB;
        float2 base = hc + float2(e * hr * 0.32 - facing * hr * 0.12, hr * 0.62);
        float2 dir = float2(sin(ang), cos(ang));
        float2 tip = base + dir * hr * 1.55;
        float hb;
        float d = sdSeg(p, base, tip, hb) - mix(2.0, 2.4, sin(hb * 3.14159));
        float2 n = float2(dot(p - base, float2(-dir.y, dir.x)) / 2.4, 0.2);
        over(acc, clayLit(fur, clamp(n, -0.95, 0.95)), cover(d, aa));
        float inner = sdSeg(p, base + dir * 2.0, tip - dir * 1.2, hb) - mix(0.7, 1.1, sin(hb * 3.14159));
        over(acc, pink * (0.9 + 0.1 * hb), cover(inner, aa) * (1.0 - smoothstep(0.5, 0.95, abs(facing)) * (e * facing < 0.0 ? 1.0 : 0.0)));
    }
    // Head
    float headD = length((p - hc) / float2(1.08, 1.0)) - hr;
    if (headD < aa * 2.0) {
        float2 dh = (p - hc) / (hr * float2(1.08, 1.0));
        float3 col = clayLit(fur, min(length(dh), 0.999) * normalize(dh + 1e-5));
        over(acc, col, cover(headD, aa));
    }
    // Face
    float2 fcn = hc + float2(facing * hr * 0.42, -hr * 0.08) + look * 0.45;
    float sep = hr * 0.36 * (1.0 - 0.35 * abs(facing));
    float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
    for (int i = -1; i <= 1; i += 2) {
        bool far = (facing > 0.0 && i < 0) || (facing < 0.0 && i > 0);
        // The far eye turns away: narrower, and gone only near full profile
        float fs = far ? 1.0 - 0.45 * abs(facing) : 1.0;
        float fa = far ? 1.0 - smoothstep(0.6, 0.7, abs(facing)) : 1.0;
        float2 ec = fcn + float2(i * sep, hr * 0.12);
        float2 ed = (p - ec) / float2(1.05 * fs, max(1.35 * (1.0 - close), 0.25));
        over(acc, float3(0.16, 0.07, 0.09), cover((length(ed) - 1.0) * max(1.0 - close, 0.25), aa) * fa);
        over(acc, float3(1.0), cover(length(p - ec - float2(-0.35, 0.45)) - 0.32, aa) * fa * (1.0 - close));
        float2 bc2 = fcn + float2(i * sep * 1.15, -hr * 0.28);
        over(acc, pink, cover(length((p - bc2) / float2(1.4, 0.8)) - 1.0, aa) * 0.45 * fa);
    }
    float2 nc = fcn + float2(0, -hr * 0.2 + nose * 0.55);
    over(acc, pink * 0.92, cover(length((p - nc) / float2(0.95, 0.65)) - 1.0, aa));
    // ω: a short line down from the nose, two soft curves
    float3 mcol = float3(0.5, 0.32, 0.34);
    float hb2;
    float2 m0 = nc + float2(0, -0.75);
    over(acc, mcol, cover(sdSeg(p, nc, m0, hb2) - 0.17, aa));
    for (int i = -1; i <= 1; i += 2) {
        float2 c0 = m0 + float2(i * 0.62, 0.05);
        float arc = max(abs(length(p - c0) - 0.62) - 0.17, p.y - c0.y);
        over(acc, mcol, cover(arc, aa));
    }
    // Front paws: resting, raised together, spread round a mooncake, or gripping the pestle
    for (int i = -1; i <= 1; i += 2) {
        float2 pc;
        if (prop > 1.5) pc = float2(px - s * 0.2, gy + (i < 0 ? 0.0 : 2.7));
        else if (prop > 1.1) pc = float2(s * (bodyR * 0.45) + i * 3.7, bodyR * 0.75 * sy + 3.6);
        else pc = float2(s * (bodyR * 0.45) + i * 1.3, bodyR * 0.75 * sy + (prop > 0.5 ? 3.2 : 0.0));
        over(acc, clayLit(fur, (p - pc) / 2.0), cover(length((p - pc) / float2(1.5, 1.9)) - 1.0, aa));
    }
    return acc;
}

// Mejiro (Japanese white-eye): olive-green back, yellow throat, a white ring round the eye.
float4 drawMejiro(Figure F, float2 p, float aa, float time) {
    float headDx = F.f[1].w;
    float headDy = F.f[2].x, flap = F.f[2].y, fly = saturate(F.f[2].z), blink = F.f[2].w;
    float peck = F.f[3].z, side = F.f[3].w;
    float tailWag = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, hr = F.f[6].y, beak = F.f[6].w;
    int pal = int(F.f[4].x + 0.5);
    p.x *= side >= 0.0 ? 1.0 : -1.0;     // draw facing +x
    float4 acc = float4(0);
    float3 green = pal == 1 ? float3(0.6, 0.68, 0.22) : float3(0.52, 0.64, 0.2);
    float3 olive = green * 0.74, dark = float3(0.26, 0.3, 0.14);
    float3 yellow = float3(0.99, 0.86, 0.28), belly = float3(0.95, 0.93, 0.86), flank = float3(0.84, 0.78, 0.68);
    float tilt = mix(0.45, 0.1, fly) - peck * 0.4;
    float2 bc = float2(-0.3, mix(2.4, 0.6, fly) + bodyR * 0.82);
    float2 q = rot2(p - bc, -tilt);                  // body frame, +x forward
    // Legs, tucked away in flight
    if (fly < 0.5) {
        float hb;
        for (int i = 0; i < 2; i++) {
            float2 hip = bc + float2(0.7 - i * 1.6, -bodyR * 0.55);
            float2 foot = float2(hip.x + 0.5, 0.35);
            float leg = min(sdSeg(p, hip, foot, hb) - 0.3, sdSeg(p, foot - float2(0.9, 0), foot + float2(1.2, 0), hb) - 0.26);
            over(acc, float3(0.5, 0.42, 0.42) * (i == 0 ? 1.0 : 0.8), cover(leg, aa));
        }
    }
    // Flight feathers: the far wing behind the body
    float2 sh = float2(bodyR * 0.15, bodyR * 0.3);
    float w = 1.15 * sin(flap) + 0.15;
    if (fly > 0.5) {
        float wf = w * 0.85 + 0.12;
        float2 d = float2(-cos(wf), sin(wf));
        float along = dot(q - sh, d), across = dot(q - sh, float2(-d.y, d.x));
        float L = bodyR * 1.7;
        float wing = (length(float2((along - L * 0.5) / (L * 0.5), across / (bodyR * 0.34 * (1.1 - along / L * 0.6)))) - 1.0) * bodyR * 0.3;
        over(acc, dark * 1.15, cover(wing, aa));
    }
    // Tail
    {
        float hb;
        float2 t0 = float2(-bodyR * 0.85, -0.3), t1 = float2(-bodyR * 2.05, -bodyR * 0.42 + tailWag * 1.6);
        float tail = sdSeg(q, t0, t1, hb) - mix(1.25, 0.95, hb);
        over(acc, dark * (0.95 + 0.15 * hb), cover(tail, aa));
    }
    // Body
    float2 bq = q / float2(bodyR * 1.18, bodyR * 0.86);
    float body = (length(bq) - 1.0) * bodyR * 0.86;
    if (body < aa * 2.0) {
        float3 col = green;
        float under = smoothstep(-0.05, -0.55, bq.y);                  // the underside
        col = mix(col, mix(flank, belly, smoothstep(-0.1, 0.5, bq.x)), under);
        float throat = smoothstep(0.25, 0.75, bq.x) * smoothstep(0.35, -0.25, bq.y);
        col = mix(col, yellow, throat);
        col = clayLit(col, clamp(bq * float2(0.8, 1.0), -0.95, 0.95));
        over(acc, col, cover(body, aa));
    }
    // The near wing: folded along the back, or beating
    if (fly < 0.5) {
        float2 wq = rot2(q - float2(-bodyR * 0.3, bodyR * 0.14), 0.18) / float2(bodyR * 0.92, bodyR * 0.47);
        float wing = (length(wq) - 1.0) * bodyR * 0.47;
        float3 wc = mix(olive, dark, smoothstep(-0.2, -0.9, wq.x));
        wc *= 0.92 + 0.12 * saturate(wq.y + 0.4);
        over(acc, wc, cover(wing, aa));
        float hb;
        float edge = sdSeg(q, float2(bodyR * 0.25, bodyR * 0.02), float2(-bodyR * 1.15, -bodyR * 0.18), hb) - 0.22;
        over(acc, dark * 0.9, cover(edge, aa) * 0.5);
    } else {
        float2 d = float2(-cos(w), sin(w));
        float along = dot(q - sh, d), across = dot(q - sh, float2(-d.y, d.x));
        float L = bodyR * 1.85;
        float wing = (length(float2((along - L * 0.5) / (L * 0.5), across / (bodyR * 0.36 * (1.1 - along / L * 0.6)))) - 1.0) * bodyR * 0.32;
        float3 wc = mix(olive, dark, smoothstep(0.4, 0.95, along / L));
        over(acc, wc, cover(wing, aa));
    }
    // Head
    float2 hc = bc + rot2(float2(bodyR * 0.95, bodyR * 0.66), tilt * 0.6) + float2(headDx, headDy) + float2(1.6, -2.3) * peck;
    float hd = length(p - hc) - hr;
    if (hd < aa * 2.0) {
        float2 hq = (p - hc) / hr;
        float3 col = green;
        float thr = smoothstep(-0.05, -0.6, hq.y) * smoothstep(-0.4, 0.3, hq.x);
        col = mix(col, yellow, thr);
        col = clayLit(col, clamp(hq, -0.95, 0.95));
        over(acc, col, cover(hd, aa));
    }
    // Beak: upper and lower mandible, parted when it sings
    {
        float hb;
        float2 b0 = hc + float2(hr * 0.82, -hr * 0.05);
        float up = sdSeg(p, b0, b0 + float2(2.1, -0.25), hb) - mix(0.6, 0.12, hb);
        float lo = sdSeg(p, b0 - float2(0, 0.25), b0 + float2(1.8, -0.6 - beak * 0.9), hb) - mix(0.45, 0.1, hb);
        over(acc, float3(0.22, 0.22, 0.26), cover(min(up, lo), aa));
    }
    // The white eye-ring and the eye
    float2 ec = hc + float2(hr * 0.2, hr * 0.14);
    float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
    over(acc, float3(1.0), cover(abs(length(p - ec) - 1.05) - 0.42, aa));
    float2 ed = (p - ec) / float2(1.0, max(1.0 - close, 0.18));
    over(acc, float3(0.1, 0.08, 0.08), cover((length(ed) - 0.78) * max(1.0 - close, 0.18), aa));
    over(acc, float3(1.0), cover(length(p - ec - float2(0.25, 0.3)) - 0.24, aa) * (1.0 - close));
    return acc;
}

// A Japanese tree frog: bright leaf-green, pale belly, eyes up top, a wide smile, a throat sac.
float4 drawFrog(Figure F, float2 p, float aa, float time) {
    float fx = clamp(F.f[1].x, -0.8, 0.8), sy = F.f[1].y;
    float headDy = F.f[2].x, croak = F.f[2].y, tongue = F.f[2].z, blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float air = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float R = F.f[6].x;
    float2 tgt = F.f[6].zw;
    int pal = int(F.f[4].x + 0.5);
    float3 skin = pal == 1 ? float3(0.56, 0.78, 0.22) : float3(0.4, 0.74, 0.26);
    float3 deep = skin * float3(0.62, 0.7, 0.6);
    float3 belly = float3(0.96, 0.94, 0.8);
    float4 acc = float4(0);
    float cx = fx * R * 0.32;
    // Hind legs: folded at the sides, or kicked out behind in a leap
    for (int i = -1; i <= 1; i += 2) {
        if (air > 0.5) {
            // Kicked out behind the leap
            float bk = -F.f[3].w;
            float hb;
            float2 hip = float2(i * R * 0.55, R * 0.45);
            float2 foot = float2(bk * R * 1.7 + i * R * 0.3, -R * 0.1 + i * R * 0.15);
            float leg = sdSeg(p, hip, foot, hb) - mix(R * 0.3, R * 0.14, hb);
            over(acc, clayLit(deep, float2(i * 0.5, 0.0)), cover(leg, aa));
            float ft = length((p - foot - float2(bk * R * 0.35, 0)) / float2(R * 0.42, R * 0.16)) - 1.0;
            over(acc, deep * 0.95, cover(ft * R * 0.16, aa));
        } else {
            float ft = length((p - float2(i * R * 1.2 + cx * 0.3, 0.75)) / float2(R * 0.46, 0.85)) - 1.0;
            over(acc, deep * 0.95, cover(ft * 0.85, aa));
            float2 tq = (p - float2(i * R * 0.98 + cx * 0.3, R * 0.42 * sy)) / float2(R * 0.5, R * 0.38);
            over(acc, clayLit(skin * 0.9, clamp(tq, -0.95, 0.95)), cover((length(tq) - 1.0) * R * 0.38, aa));
        }
    }
    // Body
    float2 bc = float2(cx * 0.4, R * 0.62 * sy + (air > 0.5 ? R * 0.1 : 0.0));
    float2 br = float2(R * 1.12, R * 0.8 * sy);
    float2 bq = (p - bc) / br;
    float body = max((length(bq) - 1.0) * min(br.x, br.y), 0.3 - p.y);
    if (body < aa * 2.0) {
        float bel = smoothstep(-0.05, -0.55, bq.y) * (1.0 - smoothstep(0.55, 0.95, abs(bq.x - fx * 0.3)));
        float3 col = mix(skin, belly, bel);
        col = clayLit(col, clamp(bq, -0.95, 0.95));
        over(acc, col, cover(body, aa));
    }
    // Throat sac, blown up when it calls
    if (croak > 0.02) {
        float2 tc = float2(cx, R * 0.36 * sy);
        float tr = R * (0.18 + 0.5 * croak);
        float2 tq = (p - tc) / tr;
        float3 tcol = mix(float3(0.98, 0.96, 0.86), float3(0.9, 0.88, 0.72), saturate(length(tq)));
        tcol += 0.18 * (1.0 - smoothstep(0.0, 0.35, length(tq - float2(-0.35, 0.4))));
        over(acc, tcol, cover((length(tq) - 1.0) * tr, aa) * 0.96);
    }
    // Front legs with round toe pads
    for (int i = -1; i <= 1; i += 2) {
        float hb;
        float2 sh = float2(cx + i * R * 0.5, R * 0.5);
        float2 hand = float2(cx + i * R * 0.62, 0.9);
        over(acc, clayLit(skin, float2(i * 0.4, 0.1)), cover(sdSeg(p, sh, hand, hb) - R * 0.15, aa));
        for (int t = -1; t <= 1; t++) over(acc, deep * 1.1, cover(length(p - hand - float2(t * 0.75 + i * 0.3, -0.35)) - 0.42, aa));
    }
    // Eyes on top, in bulges of skin
    float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
    for (int i = -1; i <= 1; i += 2) {
        bool far = (fx > 0.0 && i < 0) || (fx < 0.0 && i > 0);
        float fs = far ? 1.0 - 0.4 * abs(fx) : 1.0;
        float2 ec = float2(cx + i * R * 0.5 * (1.0 - 0.25 * abs(fx)), R * 1.22 * sy + headDy);
        float bulge = length((p - ec) / float2(fs, 1.0)) - R * 0.42;
        over(acc, clayLit(skin, clamp((p - ec) / (R * 0.42), -0.95, 0.95)), cover(bulge, aa));
        float er = R * 0.3;
        float2 eq = (p - ec - float2(0, R * 0.02)) / float2(fs, 1.0);
        float eye = length(eq) - er;
        over(acc, float3(0.82, 0.66, 0.24), cover(eye, aa));
        float2 pc = look * er * 0.22;
        over(acc, float3(0.06, 0.05, 0.05), cover(length((eq - pc) / float2(1.0, 0.86)) - er * 0.8, aa));
        over(acc, float3(1.0), cover(length(eq - pc - float2(-er * 0.3, er * 0.35)) - er * 0.22, aa));
        // The lid comes down from above
        float lid = max(eye, (ec.y + er * (1.0 - 2.1 * close)) - p.y);
        over(acc, clayLit(skin, float2(0.0, 0.6)), cover(lid, aa) * step(0.02, close));
    }
    // A wide smile, nostrils, a touch of blush
    float2 mc = float2(cx, R * 0.98 * sy);
    float mw = R * 0.62;
    float k = (p.x - mc.x) / mw;
    float smile = abs(p.y - (mc.y - 0.12 * R * (1.0 - k * k))) - 0.32;
    smile = max(smile, abs(p.x - mc.x) - mw);
    over(acc, deep * 0.55, cover(smile, aa));
    for (int i = -1; i <= 1; i += 2) {
        over(acc, deep * 0.6, cover(length(p - float2(cx + i * R * 0.12, R * 1.12 * sy)) - 0.3, aa));
        over(acc, float3(0.98, 0.62, 0.6), cover(length((p - float2(cx + i * R * 0.66, R * 0.92 * sy)) / float2(1.4, 0.8)) - R * 0.12, aa) * 0.45);
    }
    // The tongue, flicked out at something
    if (tongue > 0.01) {
        float2 m0 = float2(cx, R * 0.9 * sy);
        float2 tip = mix(m0, tgt, tongue);
        float hb;
        over(acc, float3(0.94, 0.44, 0.5), cover(sdSeg(p, m0, tip, hb) - 0.8, aa));
        over(acc, float3(0.96, 0.5, 0.56), cover(length(p - tip) - 1.5, aa));
    }
    return acc;
}

constant float3 squirrelFur[2] = { float3(0.62, 0.36, 0.19), float3(0.52, 0.42, 0.34) };

float sminK(float a, float b, float k) {
    float h = saturate(0.5 + 0.5 * (b - a) / k);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float4 squirrelEar(float2 p, float2 base, float2 tip, float w, float3 col, float3 tuft, float aa) {
    float4 acc = float4(0);
    float hb;
    float d = sdSeg(p, base, tip, hb) - w * (1.0 - hb * 0.8);
    over(acc, col, cover(d, aa));
    float2 dir = normalize(tip - base);
    float2 tq = p - tip - dir * w * 0.35;
    float2 tq2 = float2(dot(tq, float2(dir.y, -dir.x)), dot(tq, dir));
    over(acc, tuft, cover(length(tq2 / float2(0.7, 1.4)) - w * 0.7, aa) * 0.92);
    return acc;
}

// A Japanese squirrel: chestnut back, cream belly, tufted ears, the great plume of a tail.
// up 0 = on all fours, 1 = sat up on its haunches; stretch = a bound drawn out.
float4 drawSquirrel(Figure F, float2 p, float aa, float time) {
    float sy = F.f[1].y, headDx = F.f[1].w;
    float headDy = F.f[2].x, flick = F.f[2].y, up = saturate(F.f[2].z), blink = F.f[2].w;
    float2 look = F.f[3].xy;
    float stretch = F.f[3].z, s = F.f[3].w;
    int pal = clamp(int(F.f[4].x + 0.5), 0, 1);
    float hat = F.f[4].z;
    float seed = F.f[5].x, cheek = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float R = F.f[6].x, Hr = F.f[6].y, prop = F.f[6].z, nib = F.f[6].w;
    float3 fur = squirrelFur[pal];
    float3 cream = float3(0.97, 0.93, 0.85);
    float4 acc = float4(0);
    float hb;
    float2 hip = mix(float2(-s * 0.55 * R, 0.6 * R), float2(-s * 0.22 * R, 0.6 * R * sy), up);
    float2 tc = mix(float2(s * 0.12 * R, 0.95 * R), float2(s * 0.02 * R, 1.34 * R * sy), up);
    float2 tr = mix(float2(0.95 * R * (1.0 + 0.22 * stretch), 0.56 * R), float2(0.52 * R, 0.84 * R * sy), up);
    float2 hc = mix(float2(s * 1.08 * R, 1.3 * R), float2(s * 0.28 * R, 2.3 * R * sy), up) + float2(headDx, headDy);

    // The tail, behind everything: two bends of a plume, lighter at the hair tips
    float2 b0 = hip + float2(-s * 0.45 * R, -0.1 * R);
    float2 b1 = b0 + mix(float2(-s * 1.3 * R, 0.5 * R), float2(-s * 0.95 * R, 0.55 * R), up);
    float2 b2 = b0 + mix(float2(-s * 1.9 * R, 1.6 * R), float2(-s * 0.3 * R, 2.3 * R), up);
    float2 b3 = b0 + mix(float2(-s * 1.7 * R, 2.6 * R), float2(-s * 0.8 * R, 3.2 * R), up);
    float2 b4 = b0 + mix(float2(-s * 0.95 * R, 2.8 * R), float2(-s * 0.05 * R, 3.4 * R), up);
    float st = saturate(stretch);
    b2 = mix(b2, b0 + float2(-s * 2.3 * R, 0.9 * R), st);
    b3 = mix(b3, b0 + float2(-s * 2.9 * R, 1.6 * R), st);
    b4 = mix(b4, b0 + float2(-s * 2.8 * R, 2.3 * R), st);
    b3.x += s * flick * 0.45 * R;
    b4 += float2(s * flick * 0.85 * R, -abs(flick) * 0.25 * R);
    float td = 1e5;
    for (int i = 0; i <= 16; i++) {
        float t = float(i) / 16.0;
        float u = i <= 8 ? t * 2.0 : t * 2.0 - 1.0;
        float2 c = i <= 8 ? (1.0 - u) * (1.0 - u) * b0 + 2.0 * (1.0 - u) * u * b1 + u * u * b2
                          : (1.0 - u) * (1.0 - u) * b2 + 2.0 * (1.0 - u) * u * b3 + u * u * b4;
        float r = R * (0.2 + 0.46 * sin(min(t * 1.5, 1.0) * 1.5708) - 0.1 * t);
        td = sminK(td, length(p - c) - r, 0.18 * R);
    }
    float fl = (vnoise(p * (2.2 / R) + seed) - 0.5) * 0.32 * R + (vnoise(p * (5.0 / R) + seed * 2.0) - 0.5) * 0.14 * R;
    // Hair tips catch the light at the edge; the plume darkens toward its core
    float edge = smoothstep(-0.32 * R, 0.0, td + fl);
    float3 tcol = clayLit(fur * 0.86, clamp((p - b2) / (2.2 * R), -0.9, 0.9));
    tcol = mix(tcol, fur * 1.12 + 0.04, edge * 0.55);
    over(acc, tcol, cover(td + fl, aa * 1.25) * mix(1.0, 0.72, edge));

    // Far ear (behind the head)
    if (hat < 0.5) {
        float2 eb = hc + float2(s * 0.22 * Hr, 0.68 * Hr);
        float4 e = squirrelEar(p, eb, eb + float2(s * 0.02 * Hr, 0.6 * Hr), 0.26 * Hr, fur * 0.7, fur * 0.45, aa);
        acc = e + acc * (1.0 - e.a);
    }
    // Far front leg
    float2 sh = tc + mix(float2(s * 0.55 * R, -0.05 * R), float2(s * 0.3 * R, 0.45 * R), up);
    float2 paw;
    float ph = nib * 6.2832;
    if (prop > 1.5) paw = float2(tc.x + s * 1.0 * R + sin(ph) * 0.25 * R, 0.12 * R + 0.25 * R * max(sin(ph), 0.0));
    else if (prop > 0.5) paw = hc + float2(s * 0.5 * Hr, -0.85 * Hr + sin(ph) * 0.06 * Hr);
    else paw = mix(float2(tc.x + s * (0.72 + 0.45 * stretch) * R, 0.1 * R), tc + float2(s * 0.5 * R, 0.2 * R), up);
    float2 pawB = prop > 1.5 ? float2(tc.x + s * 1.0 * R - sin(ph) * 0.25 * R, 0.12 * R + 0.25 * R * max(-sin(ph), 0.0)) : paw + float2(-s * 0.18 * R, -0.08 * R);
    over(acc, fur * 0.72, cover(sdSeg(p, sh + float2(-s * 0.1 * R, 0), pawB, hb) - 0.15 * R, aa));
    // Hind foot
    float2 fc = float2(hip.x + s * 0.5 * R, 0.15 * R);
    over(acc, clayLit(fur * 0.88, clamp((p - fc) / float2(0.6 * R, 0.2 * R), -0.9, 0.9)), cover((length((p - fc) / float2(0.58 * R, 0.17 * R)) - 1.0) * 0.17 * R, aa));
    // Body: haunch and torso as one
    float2 hq = (p - hip) / float2(0.64 * R, 0.6 * R);
    float2 tq = (p - tc) / tr;
    float body = sminK((length(hq) - 1.0) * 0.6 * R, (length(tq) - 1.0) * min(tr.x, tr.y), 0.3 * R);
    body = sminK(body, sdSeg(p, tc, hc, hb) - 0.4 * R, 0.2 * R);
    if (body < aa * 2.0) {
        float3 bc = clayLit(fur, clamp((p - tc) / (tr * 1.25), -0.95, 0.95));
        float under = smoothstep(-0.05, -0.6, tq.y);
        float front = smoothstep(0.1, 0.55, tq.x * s) * smoothstep(0.95, -0.1, tq.y);
        float bel = mix(under, front, up);
        bc = mix(bc, clayLit(cream, clamp(tq * 0.8, -0.9, 0.9)), bel * 0.95);
        // the haunch rounds out under the fur
        bc *= 1.0 + 0.06 * (1.0 - smoothstep(0.4, 1.0, length(hq)));
        over(acc, bc, cover(body, aa));
    }
    // Head, snout and cheeks
    float2 hq2 = (p - hc) / Hr;
    float head = (length(hq2 / float2(1.0, 0.92)) - 1.0) * Hr;
    float2 sc = hc + float2(s * 0.52 * Hr, -0.2 * Hr);
    head = sminK(head, (length((p - sc) / float2(0.6 * Hr, 0.44 * Hr)) - 1.0) * 0.44 * Hr, 0.25 * Hr);
    float2 ck = hc + float2(s * 0.22 * Hr, -0.42 * Hr);
    head = sminK(head, length(p - ck) - (0.3 + 0.26 * cheek) * Hr, 0.2 * Hr);
    if (head < aa * 2.0) {
        float3 hcol = clayLit(fur, clamp(hq2 * 0.85, -0.95, 0.95));
        float muz = smoothstep(0.05, -0.55, hq2.y) * smoothstep(-0.3, 0.5, hq2.x * s);
        hcol = mix(hcol, clayLit(cream, clamp(hq2, -0.9, 0.9)), muz * 0.9);
        over(acc, hcol, cover(head, aa));
    }
    float2 nc = hc + float2(s * 1.08 * Hr, -0.14 * Hr);
    over(acc, float3(0.24, 0.14, 0.11), cover(length((p - nc) / float2(1.0, 0.8)) - 0.13 * Hr, aa));
    float2 mc = hc + float2(s * 0.9 * Hr, -0.42 * Hr);
    float open = prop > 0.5 && prop < 1.5 ? max(sin(ph * 2.0), 0.0) : 0.0;
    over(acc, float3(0.3, 0.16, 0.12), cover(length((p - mc) / float2(1.6, 1.0 + open)) - 0.08 * Hr, aa) * 0.8);
    // Eye with its pale ring
    float2 ec = hc + float2(s * 0.4 * Hr, 0.16 * Hr);
    over(acc, cream, cover(length((p - ec) / float2(0.9, 1.0)) - 0.31 * Hr, aa));
    float er = 0.23 * Hr;
    float2 eq = (p - ec) / float2(0.9, 1.0);
    float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
    if (close < 0.55) {
        over(acc, float3(0.07, 0.05, 0.05), cover(length(eq - look * er * 0.12) - er, aa));
        over(acc, float3(1.0), cover(length(eq - look * er * 0.12 - float2(-0.32, 0.36) * er) - er * 0.32, aa));
    } else {
        float arc = abs(length(eq - float2(0, -er * 0.6)) - er * 0.95) - 0.22;
        over(acc, float3(0.15, 0.08, 0.06), cover(max(arc, -(eq.y + er * 0.05)), aa));
    }
    // Near ear, or a witch's hat
    if (hat < 0.5) {
        float2 eb = hc + float2(-s * 0.16 * Hr, 0.7 * Hr);
        float4 e = squirrelEar(p, eb, eb + float2(-s * 0.12 * Hr, 0.72 * Hr), 0.3 * Hr, fur * 0.95, fur * 0.5, aa);
        acc = e + acc * (1.0 - e.a);
    } else {
        float2 h0 = hc + float2(-s * 0.05 * Hr, 0.8 * Hr);
        float brim = (length((p - h0) / float2(1.0, 0.22)) - Hr * 1.0) * 0.22;
        float2 mid = h0 + float2(-s * 0.08 * Hr, 0.85 * Hr);
        float2 apex = mid + float2(-s * 0.6 * Hr, 0.55 * Hr);
        float cone = min(sdSeg(p, h0, mid, hb) - mix(0.55, 0.32, hb) * Hr, sdSeg(p, mid, apex, hb) - mix(0.32, 0.05, hb) * Hr);
        float3 hcol = clayLit(float3(0.2, 0.12, 0.27), clamp((p - mid) / (Hr * 1.2), -0.9, 0.9));
        over(acc, hcol, cover(min(brim, cone), aa));
        float band = max(abs(p.y - h0.y - 0.22 * Hr) - 0.11 * Hr, sdSeg(p, h0, mid, hb) - 0.56 * Hr);
        over(acc, float3(0.98, 0.55, 0.12), cover(band, aa));
    }
    // Near front leg and paw
    over(acc, clayLit(fur * 0.95, float2(s * 0.3, 0.2)), cover(sdSeg(p, sh, paw, hb) - 0.16 * R, aa));
    over(acc, clayLit(fur * 0.9, float2(s * 0.3, 0.3)), cover(length(p - paw) - 0.18 * R, aa));
    return acc;
}

// A magpie: glossy black with a white belly and white shoulders, the wings and the long
// graduated tail shot with blue and green; in flight the primaries flash white.
float4 drawMagpie(Figure F, float2 p, float aa, float time) {
    float headDx = F.f[1].w;
    float headDy = F.f[2].x, flap = F.f[2].y, fly = saturate(F.f[2].z), blink = F.f[2].w;
    float peck = F.f[3].z, side = F.f[3].w;
    float tailWag = F.f[5].y, squint = F.f[5].z, wake = F.f[5].w;
    float bodyR = F.f[6].x, hr = F.f[6].y, beak = F.f[6].w;
    p.x *= side >= 0.0 ? 1.0 : -1.0;
    float4 acc = float4(0);
    float3 ink = float3(0.07, 0.07, 0.09);
    float3 blue = float3(0.16, 0.34, 0.56), green = float3(0.16, 0.4, 0.34), violet = float3(0.32, 0.2, 0.46);
    float3 white = float3(0.97, 0.97, 0.96);
    float tilt = mix(0.34, 0.04, fly) - peck * 0.45;
    float2 bc = float2(-0.4, mix(4.4, 0.4, fly) + bodyR * 0.8);
    float2 q = rot2(p - bc, -tilt);
    float hb;
    // Legs
    if (fly < 0.5) {
        for (int i = 0; i < 2; i++) {
            float2 hip = bc + float2(0.6 - i * 1.5, -bodyR * 0.55);
            float2 foot = float2(hip.x + 0.4, 0.35);
            float leg = min(sdSeg(p, hip, foot, hb) - 0.42, sdSeg(p, foot - float2(1.2, 0), foot + float2(1.5, 0), hb) - 0.3);
            over(acc, ink * (i == 0 ? 1.6 : 1.2), cover(leg, aa));
        }
    }
    float2 sh = float2(bodyR * 0.2, bodyR * 0.32);
    float w = 1.15 * sin(flap) + 0.15;
    // Far wing in flight
    if (fly > 0.5) {
        float wf = w * 0.85 + 0.12;
        float2 d = float2(-cos(wf), sin(wf));
        float along = dot(q - sh, d), across = dot(q - sh, float2(-d.y, d.x));
        float L = bodyR * 2.2;
        float wing = (length(float2((along - L * 0.5) / (L * 0.5), across / (bodyR * 0.42 * (1.1 - along / L * 0.5)))) - 1.0) * bodyR * 0.36;
        float t = along / L;
        float3 wc = mix(ink + blue * 0.2, white * 0.72, smoothstep(0.52, 0.64, t) * (1.0 - smoothstep(0.84, 0.93, t)) * smoothstep(-0.7, 0.1, across / bodyR));
        over(acc, wc, cover(wing, aa));
    }
    // The long tail, widest two-thirds of the way out
    {
        float2 t0 = float2(-bodyR * 0.85, -bodyR * 0.05);
        // Held clear of the perch when standing
        float2 t1 = float2(-bodyR * 3.4, mix(bodyR * 0.2, -bodyR * 0.05, fly) + tailWag * 3.5);
        float tail = sdSeg(q, t0, t1, hb) - bodyR * (0.19 + 0.16 * sin(min(hb * 1.25, 1.0) * 3.14159 * 0.85));
        float2 td = normalize(t1 - t0);
        float across = dot(q - t0, float2(-td.y, td.x)) / (bodyR * 0.3);
        float3 sheen = mix(green, mix(blue, violet, 0.4), hb);
        float3 tc = mix(ink, sheen, 0.18 + 0.3 * saturate(across + 0.4));
        tc = mix(tc, sheen * 1.6 + 0.05, smoothstep(0.35, 0.0, abs(across - 0.45)) * 0.35);
        over(acc, tc, cover(tail, aa));
    }
    // Body
    float2 bq = q / float2(bodyR * 1.2, bodyR * 0.82);
    float body = (length(bq) - 1.0) * bodyR * 0.82;
    if (body < aa * 2.0) {
        float bel = smoothstep(0.2, -0.2, bq.y) * smoothstep(-0.9, -0.55, bq.x) * smoothstep(0.62, 0.3, bq.x);
        float3 col = mix(ink, white, bel);
        col = clayLit(col, clamp(bq * float2(0.8, 1.0), -0.95, 0.95));
        over(acc, col, cover(body, aa));
    }
    // Near wing: folded with the white shoulder patch, or beating with white primaries
    if (fly < 0.5) {
        float2 wq = rot2(q - float2(-bodyR * 0.35, bodyR * 0.16), 0.16) / float2(bodyR * 1.0, bodyR * 0.48);
        float wing = (length(wq) - 1.0) * bodyR * 0.48;
        float3 wc = mix(ink, blue * 0.85, 0.4 + 0.4 * saturate(-wq.x));
        float scap = smoothstep(0.05, 0.2, wq.y) * smoothstep(-0.3, -0.05, wq.x) * smoothstep(0.85, 0.6, wq.x);
        wc = mix(wc, white, scap);
        wc *= 0.9 + 0.14 * saturate(wq.y + 0.4);
        over(acc, wc, cover(wing, aa));
    } else {
        float2 d = float2(-cos(w), sin(w));
        float along = dot(q - sh, d), across = dot(q - sh, float2(-d.y, d.x));
        float L = bodyR * 2.35;
        float wing = (length(float2((along - L * 0.5) / (L * 0.5), across / (bodyR * 0.44 * (1.1 - along / L * 0.5)))) - 1.0) * bodyR * 0.38;
        float t = along / L;
        float3 wc = mix(ink + blue * 0.22, white, smoothstep(0.52, 0.64, t) * (1.0 - smoothstep(0.84, 0.93, t)) * smoothstep(-0.7, 0.1, across / bodyR));
        wc *= 0.85 + 0.25 * saturate(across / (bodyR * 0.4) + 0.5);
        over(acc, wc, cover(wing, aa));
    }
    // Head and neck
    float2 hc = bc + rot2(float2(bodyR * 1.05, bodyR * 0.62), tilt * 0.6) + float2(headDx, headDy) + float2(1.8, -2.6) * peck;
    float hd = sminK(length(p - hc) - hr, sdSeg(p, hc, bc + float2(bodyR * 0.6, bodyR * 0.2), hb) - hr * 0.7, hr * 0.4);
    if (hd < aa * 2.0) {
        float3 col = clayLit(ink, clamp((p - hc) / hr, -0.95, 0.95));
        col += blue * 0.12 * saturate(1.0 - length(p - hc - float2(-hr * 0.3, hr * 0.4)) / hr);
        over(acc, col, cover(hd, aa));
    }
    // Stout black bill
    {
        float2 b0 = hc + float2(hr * 0.8, -hr * 0.08);
        float up = sdSeg(p, b0, b0 + float2(hr * 0.85, -hr * 0.12), hb) - mix(hr * 0.24, 0.12, hb);
        float lo = sdSeg(p, b0 - float2(0, hr * 0.12), b0 + float2(hr * 0.7, -hr * 0.3 - beak * hr * 0.45), hb) - mix(hr * 0.17, 0.1, hb);
        over(acc, float3(0.1, 0.1, 0.12), cover(min(up, lo), aa));
    }
    // Eye: dark, with a catch of light so it reads on the black head
    float2 ec = hc + float2(hr * 0.32, hr * 0.16);
    float close = max(max(blink, squint), 1.0 - smoothstep(0.2, 0.7, wake));
    if (close < 0.55) {
        over(acc, float3(0.2, 0.13, 0.1), cover(length(p - ec) - hr * 0.24, aa));
        over(acc, float3(0.02), cover(length(p - ec) - hr * 0.15, aa));
        over(acc, float3(1.0), cover(length(p - ec - float2(-hr * 0.08, hr * 0.09)) - hr * 0.08, aa));
    } else {
        over(acc, float3(0.25), cover(abs(p.y - ec.y) - 0.25, aa) * step(abs(p.x - ec.x), hr * 0.24));
    }
    return acc;
}

float4 drawResident(Figure F, int species, float2 p, float aa, float time) {
    float4 c = float4(0);
    if (species == 1) c = drawKid(F, p, aa, time);
    else if (species == 2) c = drawLion(F, p, aa, time);
    else if (species == 3) c = drawRabbit(F, p, aa, time);
    else if (species == 4) c = drawMejiro(F, p, aa, time);
    else if (species == 5) c = drawFrog(F, p, aa, time);
    else if (species == 6) c = drawSquirrel(F, p, aa, time);
    else if (species == 7) c = drawMagpie(F, p, aa, time);
    // Burst light: what faces the sky takes the colour of the shell.
    float3 L = F.f[7].rgb;
    c.rgb = c.rgb * (1.0 + L * 0.9) + L * 0.06 * c.a;
    return c;
}
"""#
