/// 霓虹雨窗。远景固定，玻璃上的水珠、残留水痕和远处车灯分层运动。
enum DriveWallpaper {
  static let source = """
    float rainBell(float x) { return exp2(-x*x); }

    // 雨滴局部坐标、边缘遮罩和滑过后暂时清晰的玻璃。
    struct RainLens { float2 normal; float mask; float cleared; };

    void rainBead(thread RainLens &lens, float2 q, float edge) {
        float mask = 1.0 - smoothstep(1.0-edge,1.0+edge,dot(q,q));
        lens.normal = mix(lens.normal,q,mask);
        lens.mask = max(lens.mask,mask);
    }

    // 每条水路都有独立的停滞时间、加速度和侧向偏移。尾部残珠固定在玻璃上。
    void rainSlide(thread RainLens &lens, float2 p, float t, float seed, float pixel) {
        float lane = floor(5.6*p.x);
        float h = hash21(float2(lane,seed));
        float j = hash21(float2(lane,seed+8.1));
        float k = t*(0.116+0.151*j) + 11.1*h;
        float fall = k + 0.085*sin(k*6.283 + h*11.0) + 0.023*sin(13.0*k+j*7.0);
        float cells = p.y*0.82 - fall;
        float row = floor(cells+0.48);
        float r = hash21(float2(lane+seed,row));
        float w = 0.010 + 0.017*r;
        float y = (cells-row)/0.82;
        float x = (fract(p.x*5.6) - 0.23-0.54*h)/5.6;
        x += 0.0072*sin(17.0*p.y + j*11.0) + 0.0026*sin(39.0*p.y + 8.5*h);
        x += 0.0014*sin(86.0*p.y+seed);
        float wake = smoothstep(-0.53,-0.077,y)*(1.0-smoothstep(0.0,0.018,y));
        lens.cleared = max(lens.cleared,wake*rainBell(x/(w*0.98)));
        float2 local = float2(x,y)/w;
        local.y /= 1.20+0.31*cos(k*6.283+h*11.0);
        local.x *= 1.0+min(0.54,max(-0.35,-0.35*local.y));
        rainBead(lens,local,0.83*pixel/w);
        float segment = 22.0*p.y + j*8.1;
        float m = hash21(float2(lane+seed,floor(segment)));
        float size = w*(0.10+0.36*m)*wake;
        if (size>0.32*pixel && m>0.16) {
            rainBead(lens,float2(x+0.005*(m-0.5),(fract(segment)-0.5)/22.0)/size,pixel/size);
        }
    }

    void rainStill(thread RainLens &lens, float2 p, float t, float scale, float pixel) {
        float2 cells = p*scale;
        float2 id = floor(cells);
        float h = hash21(id+17.2);
        float2 jitter = float2(hash21(id-12.28),hash21(id+45.6));
        float age = fract(7.2*h + t*(0.045+0.10*jitter.y));
        float birth = smoothstep(0.0,0.021,age)*(1.0-smoothstep(0.76,1.0,age));
        float size = (0.051+0.135*h*h)*birth*(1.0-lens.cleared);
        if (size<0.30*pixel*scale || jitter.x<0.31) return;
        float2 q = (fract(cells)-0.23-0.54*jitter)/size;
        q.y *= 0.84+0.16*jitter.y;
        rainBead(lens,q,0.86*pixel*scale/size);
    }

    // 景深虚化保留远景中明亮窗灯的色彩，避免灯光随镜头整体移动。
    float3 rainCity(texture2d<float> image, float2 uv, float aperture) {
        float3 sum = float3(0.0);
        for (int i=0; i<28; ++i) {
            float a = float(i)*2.399963;
            float2 v = float2(cos(a)*0.567,sin(a))*sqrt((float(i)+0.33)/28.0);
            float3 c = sampleMaterial(image,uv+aperture*v);
            sum += c*c;
        }
        return sqrt(sum/28.0);
    }

    float3 rainTraffic(float2 p, float t) {
        float3 c = float3(0.);
        for (int i=0;i<2;i++) {
            float k = float(i);
            float x = p.x + (i==0 ? -0.158 : 0.215)*t;
            float lane = floor(x*1.5+0.32*k);
            float h = hash21(float2(lane,4.86*k));
            float2 v = float2((fract(x*1.5+0.32*k)-0.26-h*0.44)/1.5,
                              p.y-(0.79+0.061*k)-0.041*h);
            float r = length(v);
            float3 tint = i==0 ? float3(0.17,0.52,0.74) : float3(0.93,0.235,0.115);
            float b = 0.020+0.022*h;
            c+=tint*(0.18+0.50*h)*(0.48*rainBell(r/(2.6*b))+0.66*(1.-smoothstep(0.73*b,1.26*b,r)));
        }
        return c;
    }

    float3 driveScene(texture2d<float> image, float2 uv, float aspect, float t) {
        float2 p = (uv-0.5)*float2(aspect,1.0)+float2(4.22,0.5);
        float2 scale = min(float2(1.0),float2(aspect/1.765,1.765/aspect));
        float2 at = (uv-0.5)*scale + 0.5 + (1.0-scale)*float2(0.29,0.15);
        float pixel = max(fwidth(p.y),0.00012);
        RainLens lens = {float2(0.),0.,0.};
        rainSlide(lens,p,t,8.0,pixel);
        rainSlide(lens,p*1.43+6.4,t*1.23,18.7,pixel*1.43);
        rainStill(lens,p,t,11.7,pixel);
        rainStill(lens,p+0.83,t,23.,pixel);
        float3 city = rainCity(image,at,mix(0.0135,0.0025,lens.cleared));
        float3 traffic = rainTraffic(p,t);
        float3 col = city*float3(0.95,1.02,1.11) + traffic*0.55;
        col += float3(0.016,0.036,0.054)*(1.0-lens.cleared);
        if (lens.mask>0.001) {
            float2 n = lens.normal;
            float r2 = dot(n,n);
            float2 bend = n * float2(0.105,0.185) * (0.60+0.58*r2);
            float2 src = at - bend + float2(0.,0.05);
            float3 glass = (sampleMaterial(image,src+float2(0.003,0.005)) +
                            sampleMaterial(image,src-float2(0.003,0.005)) +
                            sampleMaterial(image,src+float2(-0.003,0.005)) +
                            sampleMaterial(image,src+float2(0.003,-0.005))) * 0.25;
            float3 reflectLight = mix(float3(0.26,0.73,0.98),float3(0.99,0.37,0.67),smoothstep(0.23,0.80,uv.x));
            float rim = rainBell((r2-0.68)*4.5);
            float glint = rainBell(length(n+float2(0.33,0.52))*5.1);
            float base = rainBell(length((n-float2(0.08,0.54))*float2(1.9,4.9)));
            float3 drop = glass*(0.91-0.48*n.y) + traffic*0.25;
            drop += reflectLight*(0.086*rim*(1.0-n.y)+0.18*base);
            drop += float3(0.46,0.66,0.82)*glint;
            drop *= 0.66+0.56*saturate(luminance(col)*2.0);
            col = mix(col,drop,lens.mask*(0.92-0.20*smoothstep(0.56,1.0,r2)));
        }
        return saturate(col);
    }
    """
}
