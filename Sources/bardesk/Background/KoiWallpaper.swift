/// 锦池。用鱼身自身的坐标固定斑纹和鳞片，水纹折射与叶影各自独立运动。
enum KoiWallpaper {
  static let source = """
    float koiSoft(float d, float blur) {
        return 1.0 - smoothstep(-blur, blur, d);
    }

    // 两段直游和两次回身组成闭环。短边为一，竖屏时沿长边游动。
    float2 koiTrack(float s, float span) {
        float turn = 0.754;
        float lap = 2.0 * (span + turn);
        float m = fract(s / lap) * lap;
        float signX = m < span + turn ? 1.0 : -1.0;
        m -= signX < 0.0 ? span + turn : 0.0;
        float angle = max(m - span, 0.0) * (M_PI_F / turn);
        float2 pt = float2(min(m,span) - span * 0.5 + 0.24 * sin(angle), -0.24 * cos(angle));
        pt *= signX;
        // 波动叠加在整个闭环上，回身越过半圈接缝时仍保持位置与切线连续。
        pt.y += 0.042 * cos(6.0 * M_PI_F * s / lap - 0.84);
        // 让鱼群优先穿过表盘中段，避开顶部标题和下方主读数。
        pt.y *= 0.78;
        return pt;
    }

    float3 koiFish(float3 pool, float2 pos, float extent, float t, float id) {
        float span = max(0.02, extent - 1.21);
        float size = mix(0.45, 0.83, smoothstep(1.0, 3.0, extent)) * (1.0 - 0.095 * id);
        float speed = mix(0.095, 0.195, smoothstep(1.0, 3.0, extent));
        float s = (span + 0.754) * (0.164 + id) + speed * t + 0.014 * sin(t * 1.7 + id);
        s += id * size * (0.43 * sin(t * 0.32 + 0.19) - 0.31);
        float2 pivot = koiTrack(s, span);
        if (distance(pos, pivot) > size * 0.82) return pool;
        float2 dir = normalize(koiTrack(s + size * 0.19, span) - koiTrack(s - size * 0.31, span));
        float2 side = float2(-dir.y, dir.x);
        float2 local = (pos - pivot) / size;
        float beat = 4.55 * t + 2.1 * id + 0.4 * sin(t * 1.43);
        float bend = dot(koiTrack(s + size * 0.20,span) + koiTrack(s - size * 0.20,span)
                         - 2.0 * pivot, side) / size;
        // 入弯时收短在切线上的投影，保持头尾之间的弧长。
        float axial = dot(local,dir);
        float x = 0.38 - axial * (1.0 + min(1.12, 36.0 * bend * bend) * axial * axial);
        float aft = smoothstep(0.13, 0.99, x);
        float y = dot(local,side) - 2.8 * bend * (x - 0.38) * (x - 0.38)
                 - (0.009 + 0.124 * aft * aft) * sin(beat - 6.8 * x)
                 - 0.016 * sin(beat - 4.6 * x) * aft;
        float a = abs(y);
        float aa = 0.0028 / size;
        float u = saturate(x / 0.805);
        float w = 0.118 * sqrt(max(0.0, sin(M_PI_F * pow(u, 0.77)))) * (1.0 - 0.70 * u * u);
        w += 0.017 * smoothstep(0.59, 0.79, x);
        float d = max(a - w, max(x - 0.805, -x));
        pool *= 1.0 - 0.49 * koiSoft(d - 0.018, 0.075);

        // 半透明胸鳍、腹鳍和分叉的尾鳍，鳍条从根部向外展开。
        float finBeat = sin(beat * 0.65 + y);
        float2 fin = float2(x - 0.285 - (0.63 + 0.24 * finBeat) * (a - 0.090), a - 0.131);
        float finD = (length(fin / float2(0.058, 0.072)) - 1.0) * 0.06;
        float2 vent = float2(x - 0.56 - 0.74 * (a - 0.068), a - 0.092);
        finD = min(finD, (length(vent / float2(0.030, 0.044)) - 1.0) * 0.036);
        float fork = saturate((x - 0.725) * 4.0);
        float tailD = max(a - 0.015 - 0.085 * fork, max(x - 0.892 - 1.28 * a, 0.73 - x));
        tailD = max(tailD, x - 0.973 - 0.025 * sin(38.0 * a - 1.95));
        finD = min(finD, tailD);
        float ray = x > 0.72 ? y / max(0.040,x - 0.70) : fin.x / max(0.045,a - 0.05);
        float rays = 0.5 + 0.5 * cos(44.0 * ray);
        float3 silk = mix(float3(0.45,0.63,0.60),float3(0.98,0.90,0.75),0.48 + 0.23 * rays);
        silk += float3(0.13,0.12,0.09) * koiSoft(-finD - 0.006, 0.005);
        pool = mix(pool, silk, koiSoft(finD,aa) * (0.42 + 0.21 * rays));
        if (d > aa) return pool;

        float across = y / max(0.0001,w);
        float arc = sqrt(max(0.0,1.0 - across * across));
        float2 skin = float2(x,y);
        float mottle = noise2(skin * 21.0 + 4.0) + 0.42 * noise2(skin * 54.0);
        float patches = noise2(skin * float2(8.1,7.3) + id * 7.0) + 0.20 * (mottle - 0.7);
        float cap = length((skin - float2(0.115,0.0)) / float2(0.096,0.071));
        float red = smoothstep(0.47 + id * 0.129,0.55 + id * 0.129,patches);
        red *= 1.0 - id * (1.0 - smoothstep(0.20, 0.28, x));
        red = max(red, koiSoft(cap - 0.92 + 0.18 * mottle,0.06));
        float3 shell = mix(float3(0.72,0.84,0.80),float3(1.0,0.94,0.84),arc);
        float3 vermilion = mix(float3(0.77,0.084,0.019),float3(1.0,0.42,0.052),mottle * 0.77 - id * 0.15);
        float3 color = mix(shell,vermilion,red);
        float2 grid = float2(x * 43.0, y * 52.0);
        grid.x += 0.50 * floor(grid.y);
        float scaleLine = length(fract(grid) - float2(0.12,0.5));
        color *= 0.55 + 0.43 * arc + 0.067 * (mottle - 0.50);
        color *= 1.0 - 0.086 * smoothstep(0.22,0.28,x) * koiSoft(abs(scaleLine - 0.69) - 0.08,0.10);
        float rim = exp(-pow(abs(across + 0.36) * 3.0,2.0));
        color += float3(0.104,0.117,0.104) * rim;
        color *= 1.0 - 0.16 * koiSoft(abs(length((skin - float2(0.12,0)) * float2(1,0.79)) - 0.11) - 0.003,0.003)
                 * smoothstep(0.05,0.085,a);
        float eye = length(float2(x - 0.107, a - 0.070));
        color = mix(color,float3(0.98,0.64,0.19),koiSoft(eye - 0.014,aa));
        color = mix(color,float3(0.047,0.075,0.062),koiSoft(eye - 0.010,aa * 0.68));
        color += float3(0.66) * koiSoft(length(float2(x - 0.104,a - 0.066)) - 0.003,aa * 0.65);
        float dorsal = abs(y - 0.008 * sin(beat - 8.2 * x));
        color += float3(0.18,0.16,0.12) * koiSoft(dorsal - 0.005,0.005)
                 * smoothstep(0.30,0.38,x) * (1.0 - smoothstep(0.55,0.67,x));
        return mix(pool, color * 0.90 + float3(0.0,0.045,0.055), koiSoft(d,aa));
    }

    float3 koiLeaf(float3 bg, float2 v, float r, float rot) {
        float2 p = v / r;
        float rho = length(p);
        if (rho > 1.4) return bg;
        float a = atan2(p.y,p.x) + rot;
        float edge = 0.96 + 0.042 * sin(5.0 * a + rot) + 0.012 * sin(19.0 * a);
        float slit = (cos(a) - 0.990) * rho * 23.0 - 0.08 * (1.0 - smoothstep(0.0,0.15,rho));
        float d = max(rho - edge,slit - 0.010);
        float veins = 0.5 + 0.5 * cos(18.0 * a + rho * 0.65);
        float shade = saturate(0.36 - 0.27 * p.y + 0.16 * p.x + 0.18 * sin(rot));
        float3 leaf = mix(float3(0.018,0.115,0.11),float3(0.29,0.48,0.20),shade);
        leaf += float3(0.092,0.11,0.058) * pow(veins,12.0) * (1.0 - rho * 0.78);
        leaf += float3(0.14,0.19,0.13) * koiSoft(-d - 0.023,0.023) * (1.0 - p.y) * 0.5;
        leaf *= 0.88 + 0.18 * noise2(p * 5.3);
        bg *= 1.0 - 0.57 * koiSoft(d - 0.026,0.24);
        return mix(bg,leaf,koiSoft(d,0.0025 / r));
    }

    float3 koiBlossom(float3 col,float2 p) {
        float r = length(p);
        if (r > 1.3) return col;
        float a = atan2(p.y,p.x);
        col *= 1.0 - 0.65 * koiSoft(r - 0.88,0.24);
        for (int i = 0; i < 3; i++) {
            float k = float(i);
            float u = cos((a + 1.5 * k) * (9.0 - k));
            float v = r * (1.0 + 0.38 * k);
            float d = v - 0.78 - 0.21 * u;
            float3 petal = mix(float3(0.50,0.21,0.27), float3(1.0,0.86,0.75), saturate(v + 0.09 * u));
            col = mix(col,petal * (0.89 + 0.1 * sin(a * (9.0 - k) + 1.5)),koiSoft(d,0.04));
        }
        return mix(col,float3(1.0,0.65,0.16),koiSoft(r - 0.175 - 0.02 * sin(19.0 * a),0.037));
    }

    float koiRipple(float2 p,float t) {
        float d = length(p) - t * 0.55;
        float wave = exp(-d * d * 860.0) * (0.55 * cos(174.0 * d) + 0.45);
        return wave * smoothstep(0.0,0.055,t) * (1.0 - smoothstep(0.12,0.88,t));
    }

    float3 koiScene(float2 uv, float aspect, float t) {
        float extent = max(aspect, 1.0 / aspect);
        float2 p = (aspect >= 1.0 ? uv : float2(uv.y,1.0 - uv.x)) - 0.5;
        p.x *= extent;
        float2 drift = float2(0.051, -0.028) * t;
        float2 water = float2(noise2(p * 7.4 + drift * 3.9),noise2(p * 10.1 - drift * 3.8));
        float density = fbm(p * 2.7 + 0.67 * water - drift);
        float depth = saturate(0.19 + 0.57 * density - 0.37 * p.y + 0.23 * sin(p.x * 3.0 + 0.72));
        float3 col = mix(float3(0.007,0.042,0.088),float3(0.032,0.35,0.315),depth);
        // 水面倒映的光斑随波纹细碎变化。
        float sun = noise2(p * 3.1 - drift + water * 0.42);
        float shimmer = noise2(p * 24.0 - drift * 3.4 + water);
        col += float3(0.14,0.23,0.16) * smoothstep(0.40,0.87,sun) * shimmer * depth;
        col += float3(0.18,0.20,0.12) * smoothstep(0.80,0.97,shimmer) * sun * sun;
        float ridge = abs(noise2(p * 9.0 + water * 0.8 + drift * 2.0) - 0.5);
        float glint = exp(-ridge * 23.0) * pow(density,2.0);
        float ripple = koiRipple(p + float2(0.27 * extent,0.065),fract(t * 0.245 + 0.36))
                     + koiRipple(p - float2(0.29 * extent,0.13),fract(t * 0.191 + 0.01));
        float2 pos = p + 0.008 * (water - 0.5) + 0.002 * ripple;
        col = koiFish(col,pos,extent,t,0.0);
        col = koiFish(col,pos,extent,t,1.0);
        col += float3(0.24,0.34,0.28) * (glint * 0.85 + 0.63 * ripple);
        col += float3(0.018,0.041,0.037) * water.x * water.y;
        for (int j = 0; j < 2; j++) {
            float k = float(j);
            float2 q = (1.0 - 2.0 * k) * p + float2(0.50 * extent,0.5);
            if (q.x > 0.94 || q.y > 0.65) continue;
            q += 0.008 * float2(sin(t * 0.67 + k),cos(t * 0.81 + k));
            q /= mix(0.52,1.0,smoothstep(1.0,2.25,extent)) * (1.0 - k * 0.19);
            q.x -= 0.08 * k;
            col = koiLeaf(col,q - float2(0.14,0.16),0.219,3.80 + k);
            col = koiLeaf(col,q - float2(0.48,0.043),0.161,4.30 - k);
            col = koiLeaf(col,q - float2(0.036,0.411),0.111,0.86 + k);
            col = koiLeaf(col,q - float2(0.384,0.289),0.104,2.51 + k);
            col = koiLeaf(col,q - float2(0.734,0.037),0.078,3.7 - k);
            col = koiBlossom(col,(q - float2(0.303,0.132 + 0.05 * k)) / (0.111 - 0.025 * k));
        }
        float textBand = smoothstep(0.165,0.306,abs(uv.y - 0.465));
        float pearl = smoothstep(0.42,0.86,dot(col,float3(0.2126,0.7152,0.0722)));
        return saturate(col) * (1.0 - pearl*(0.105+0.29*textBand));
    }
    """
}
