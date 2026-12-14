/// 曲面的边界、反射角和色散同步变化，细亮边沿折面滑行。
enum PrismWallpaper {
  static let source = """
    float prismBell(float v) { return exp2(-v*v); }

    float3 prismScene(float2 uv, float aspect, float t) {
        float2 p = (uv - 0.5) * float2(aspect, 1.0);
        // 窄屏将曲面斜向铺开，避免只看到中央一小段平行色带。
        float portrait = 1.0-smoothstep(0.65,1.7,aspect);
        float x = mix(p.x,p.x*1.64 + 1.26*p.y,portrait);
        float y = p.y - portrait*p.x*0.42;
        float phase = t * 0.46;
        float3 col = mix(float3(0.014,0.021,0.088), float3(0.078,0.046,0.226),
                         0.45 + 0.4*sin(x*2.4+phase-y*3.3));
        col += float3(0.015,0.132,0.214)*prismBell((x+0.76+0.4*sin(phase))*1.6)*prismBell((y+0.31)*4.);
        for (int layer = 0; layer < 5; ++layer) {
            float k = float(layer);
            float s = sin(1.45*x + phase + k*0.55);
            float a = 2.27*x - phase*1.32 + k*0.80 + 0.80*s;
            float b = 3.24*x + 0.83*phase - k*0.42;
            float curve = -0.345 + 0.138*k + (0.175+0.065*s)*sin(a) + 0.053*sin(b) + 0.064*s;
            float slope = (0.175+0.065*s)*cos(a)*(2.27 + 1.16*cos(1.45*x+phase+k*0.55))
                        + 0.17*cos(b) + (0.093+0.094*sin(a))*cos(1.45*x+phase+k*0.55);
            float d = (y - curve) * rsqrt(1.0+slope*slope);
            float incidence = 1.65*x - 2.3*d + 0.44*k + phase + slope;
            float sheen = 0.5+0.5*sin(incidence*2.1);
            float3 edge = mix(float3(0.10,0.79,1.0),float3(0.47,0.16,1.0),smoothstep(-0.64,0.54,sin(incidence)));
            edge = mix(edge,float3(1.0,0.26,0.53),smoothstep(0.35,0.99,sin(incidence+0.82))*0.91);
            float z = max(d,0.0);
            float curl = 0.35 + 0.65*sheen;
            float f = 0.45 + 0.4*sin(incidence-0.5) + 0.15*cos(incidence*3.0-0.4);
            float3 body = float3(0.015,0.019,0.083) + float3(0.08,0.045,0.29) * f;
            body += edge * (0.25*prismBell((z-0.105*curl)/(0.095*curl)) + 0.16*exp(-z*18.0)) * (0.32+0.65*sheen);
            body += mix(float3(0.045,0.11,0.44),edge,0.34) * prismBell((z-0.16-0.13*f)*9.5)*curl;
            float spec = prismBell((cos(incidence*1.31 + 5.0*z)-0.26)*3.5);
            body += edge * 0.30*spec*prismBell(z*8.0);
            col *= 1.0-0.28*prismBell(d*13.0);
            col = mix(col,body, smoothstep(-0.002,0.002,d)*(0.74+0.20*sheen));
            col += edge * (0.36*prismBell(d*96.0) + 0.15*prismBell(d*32.0))*(0.27+0.65*sheen);
            col += float3(0.87,0.96,1.) * (0.23+0.60*spec)*prismBell(d*385.0)*curl;
            col += mix(float3(0.03,0.13,0.42),edge,0.54) * 0.47*prismBell((d-0.018*curl-0.006)*320.0)*sheen;
        }
        return col*0.96;
    }
    """
}
