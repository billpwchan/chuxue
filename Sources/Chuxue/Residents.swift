import Foundation

/// Who lives on the Dock. Every species walks, hops, gets picked up and flung the same way;
/// they differ in how they look and in what they do when left alone.
enum Species: Int {
    case snowman = 0, yukata = 1
}

extension SceneID {
    var species: Species? {
        switch self {
        case .snow, .countdown: return .snowman
        case .fireworks: return .yukata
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

float4 drawResident(Figure F, int species, float2 p, float aa, float time) {
    float4 c = float4(0);
    if (species == 1) c = drawKid(F, p, aa, time);
    // Burst light: what faces the sky takes the colour of the shell.
    float3 L = F.f[7].rgb;
    c.rgb = c.rgb * (1.0 + L * 0.9) + L * 0.06 * c.a;
    return c;
}
"""#
