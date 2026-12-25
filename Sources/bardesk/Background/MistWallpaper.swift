/// 云岫。山骨与松林固定，谷雾分层流动，鹤群的翼根、翼尖与身体有各自的相位。
enum MistWallpaper {
  static let source = """
    float mistBell(float x) { return exp(-x*x); }

    // 水墨峰峦用不等高的山脊叠出纵深，保留谷口的留白。
    float mistCrest(float x, float seed) {
        float h = fbm(float2(x * 2.6, seed));
        return 0.84 * h + 0.14 * noise2(float2(x * 39.0,seed))
             + 0.043 * noise2(float2(x * 130.0,seed));
    }
    float3 mistRidge(float3 under, float2 p, float edge, float seed, float3 stone, float3 haze) {
        float d = p.y - edge;
        if (d < -0.003) return under;
        float2 xy = float2(19.0*p.x + 1.9*p.y, 3.4*p.y + seed);
        float grain = fbm(xy + float2(1.1*noise2(xy * 0.45),0.0));
        float brush = 0.60 + 0.42*grain + 0.13*noise2(xy*float2(4.0,1.6));
        float3 ink = stone * brush + haze * (0.10 * exp(-16.0 * max(0.0,d)) * grain);
        return mix(under,ink,smoothstep(-0.0025,0.0025,d));
    }

    // 谷底的水汽沿山脚起伏，近处的雾丝移动得更快。
    float mistCloud(float2 p, float t, float seed) {
        float2 q = float2(1.65*p.x - 0.21*t + seed, 6.0*p.y);
        float drift = fbm(q + float2(0.32*t,seed + 0.10*t));
        return fbm(q + float2(drift,1.6*drift - 0.18*t)) + 0.28*drift;
    }

    // 树根沿山脊逐棵定位，竖屏陡坡上保持树干直立。
    float mistFront(float x, float span) {
        return 1.18-0.23*mistCrest(x,1.4)-0.50*smoothstep(0.90,2.18,abs(x*4.0/span-0.02));
    }
    float mistRoot(float x, float span, float spacing, float seed) {
        float center = (floor(x/spacing+seed)-seed+0.50)*spacing;
        return mistFront(center,span);
    }
    float mistPine(float2 p, float base, float spacing, float seed) {
        float x = p.x/spacing + seed;
        float id = floor(x);
        float r = hash21(float2(id,seed));
        float h = spacing * (0.63 + 1.96*r*r);
        float y = (base - p.y)/h;
        float axis = (fract(x)-0.50 + (r-0.5)*0.15*y*y) * spacing;
        float bough = fract(y * (6.0+2.0*r) + 2.7*abs(axis)/h);
        float crown = h*(0.025 + 0.24*(1.0-y))*(0.43 + 0.57*bough);
        crown *= 0.65 + 0.56*noise2(p*380.0);
        if (y<0.0) crown = 0.05*h;
        float d = max(abs(axis) - max(h*0.020,crown),h*max(y-1.0,-y-0.44));
        return 1.0-smoothstep(-0.0016,0.0016,d);
    }

    // 横向展翅的长颈鹤。翼尖比肘部稍晚，振翅间穿插滑翔。
    float mistCrane(float2 pt, float phase) {
        float x = pt.x;
        float y = pt.y;
        float body = abs(y+0.014) - 0.105*sqrt(saturate(1.0-x*x*4.0));
        body = max(body,abs(x)-0.50);
        float neck = abs(y + 0.045 + 0.075*smoothstep(0.29,0.89,x)) - 0.035;
        neck = max(neck,abs(x-0.72)-0.50);
        float leg = max(abs(y - 0.04 + 0.088*(x+0.42))-0.027,abs(x+0.71)-0.52);
        float shape = min(body,min(leg,neck));
        float glide = smoothstep(-0.75,0.36,sin(0.29*phase));
        for(int i=0;i<2;i++) {
            float side = i==0 ? 1.0 : -1.0;
            float flap = mix(-0.20,0.79*sin(phase),glide);
            float tip = mix(-0.06,0.61*sin(phase-0.82),glide);
            float2 elbow = float2(side*0.50 + 0.04,flap*0.7-0.16+side*0.055);
            float2 end = float2(side*(1.05-0.16*abs(flap))-0.12,elbow.y+tip*1.06+side*0.039);
            float2 b = pt-elbow;
            float2 u = end-elbow;
            float f = saturate(dot(pt,elbow)/dot(elbow,elbow));
            float g = saturate(dot(b,u)/dot(u,u));
            shape = min(shape,length(pt-f*elbow)-(0.119-0.022*f));
            shape = min(shape,length(b-g*u)-(0.099-0.09*g));
        }
        return 1.0-smoothstep(-0.044,0.067,shape);
    }

    float3 mistScene(float2 uv, float aspect, float t) {
        float span = max(0.001,aspect);
        float2 p = float2((uv.x-0.5)*span,uv.y);
        float x = p.x;
        float edgeX = (uv.x-0.5)*4.0;
        float2 light = float2(-0.245*min(span,4.0),0.235);
        float r = length(p-light) / min(1.,span*3.2);
        float3 jade = float3(0.39,0.72,0.69);
        float3 sky = mix(float3(0.057,0.205,0.271),jade,smoothstep(-0.28,0.78,p.y));
        float streak = fbm(p*float2(2.3,14.0)-float2(t*0.087,0.0));
        sky += (streak-0.45)*float3(0.125,0.14,0.115);
        sky += float3(0.45,0.25,0.112)*exp(-2.12*r);
        sky += float3(0.20,0.11,0.04)*exp(-7.8*r);
        sky = mix(sky,float3(1.00,0.82,0.56),1.0-smoothstep(0.065,0.069,r));
        float3 color = sky;
        float d = mistCrest(x,20.1);
        float shoulder = smoothstep(0.6,2.3,span);
        float farEdge = 0.616-0.46*d-0.14*mistBell((edgeX-0.93)*mix(1.18,2.32,shoulder));
        color = mistRidge(color,p,farEdge,19.2,float3(0.212,0.441,0.448),jade);
        float silk = mistCloud(p,t,3.4);
        color = mix(color,jade,0.86*smoothstep(0.26,0.70,p.y+0.41*(silk-0.48)));
        float mid = 0.848-0.50*mistCrest(x,7.8) -mix(0.29,0.42,shoulder)*mistBell((edgeX-1.22)*mix(1.25,2.72,shoulder))
                  - 0.18*mistBell((edgeX+1.56)*3.01) -0.16*mistBell((edgeX-0.34)*3.86);
        color = mistRidge(color,p,mid,9.3,float3(0.101,0.297,0.338),jade);
        float plume = mistCloud(p,1.32*t,8.6);
        float lake = smoothstep(0.33,0.89,p.y+0.54*(plume-0.48));
        color = mix(color,jade*0.92,0.84*lake);
        float nearEdge = 1.045 - 0.46*mistCrest(x,4.9) -mix(0.29,0.46,shoulder)*mistBell((edgeX+1.35)*mix(1.14,1.8,shoulder))
                         - 0.29*mistBell((edgeX-1.63)*1.63) -0.13*mistBell((edgeX+0.31)*4.02);
        color = mistRidge(color,p,nearEdge,2.9,float3(0.044,0.168,0.200),jade);
        float shore = span < 1.35 ? 0.0 : mistPine(p,nearEdge+0.013,0.024,3.25);
        color = mix(color,float3(0.035,0.125,0.142),0.81*shore);
        float vapor = mistCloud(p,1.84*t,12.3);
        color = mix(color,float3(0.28,0.61,0.57),0.83*smoothstep(0.59,1.014,p.y+0.46*(vapor-0.50)));
        if (p.y > 0.16) {
            float front = mistFront(x,span);
            float stand = mistPine(p,mistRoot(x,span,0.058,3.1)+0.02,0.058,3.1);
            float pines = mistPine(p,mistRoot(x,span,0.135,6.86)+0.065,0.135,6.86);
            color = mix(color,float3(0.010,0.073,0.087),stand);
            color = mix(color,float3(0.007,0.043,0.055),max(pines,smoothstep(-0.002,0.002,p.y-front)));
        }

        float flight = span + 1.06;
        float lead = fract(0.36+0.123*t/flight) * flight - 0.5*span - 0.10;
        for(int i=0;i<5;i++) {
            float j = float(i);
            float phase = t*(4.92 + 0.063*j)+j*3.71;
            float dx = 0.13*j;
            float dy = (i%2==0 ? 1.0 : -1.0)*0.022*j;
            float2 bird = p - float2(lead-dx,0.183 + dy + 0.018*sin(1.12*t-1.3*dx)+0.005*sin(phase));
            if(abs(bird.x)<0.064 && abs(bird.y)<0.064) {
                float mask = mistCrane(bird/(0.039-0.0038*j),phase);
                color = mix(color,float3(0.019,0.086,0.102),mask*(0.93-0.064*j));
            }
        }
        return saturate(color + 0.014*(hash21(floor(p*490.0))-0.5));
    }
    """
}
