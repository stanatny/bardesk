/// 入夜后的灯塔。海面碎光随波峰移动，旋转光束在远处的薄雾中显形。
enum BeaconWallpaper {
  static let source = """
    float beaconGlow(float x) { return exp2(-x*x); }
    float beaconSpan(float v,float a,float b) {
        return smoothstep(a-0.0016,a,v)*(1.0-smoothstep(b,b+0.0016,v));
    }
    float3 beaconScene(float2 uv, float aspect, float t) {
        float2 p = float2(uv.x*aspect,uv.y);
        float2 lamp = float2(mix(0.665,0.808,smoothstep(0.35,0.85,aspect))*aspect,0.318);
        float2 moon = float2(mix(0.226,0.17,smoothstep(1.0,3.4,aspect))*aspect,0.201);
        float2 m = p - moon;
        float2 v = p - lamp;
        float r = length(m) / min(1.,aspect*2.75);
        float sun = exp(-1.53*abs(m.x));
        float y = p.y;
        float e = 0.616;
        float3 sky = mix(float3(0.016,0.033,0.119),float3(0.178,0.323,0.53),smoothstep(-0.04,0.64,y));
        sky += float3(0.142,0.178,0.23)*exp(-4.1*r);
        sky += float3(0.22,0.123,0.125)*exp(-abs(y-e)*9.)*(0.25+sun);
        float2 s = p*44.;
        float h = hash21(floor(s));
        float stars = beaconGlow(length(fract(s)-0.21-0.58*fract(h*float2(27.3,13.8)))*10.);
        sky += float3(0.51,0.67,0.92)*stars*smoothstep(0.90,0.999,h)*(0.68+0.32*sin(t*1.6+h*239.0))*(1.-smoothstep(0.13,0.42,y));
        float crescent=(1.-smoothstep(0.065,0.067,r))*smoothstep(0.064,0.066,length(m-float2(0.030,-0.022)));
        sky+=float3(0.70,0.70,0.61)*crescent + float3(0.077,0.125,0.166)*exp(-r*11.);
        float2 cloudUV = float2(1.85*p.x-0.110*t,12.*y);
        float cl = fbm(cloudUV + 0.64*noise2(cloudUV*1.1+0.051*t));
        float cloud = smoothstep(0.425,0.76,cl);
        sky = mix(sky, float3(0.095,0.151,0.276)+0.106*sun,cloud*(0.23+0.68*smoothstep(0.052,0.55,y)));
        sky += float3(0.16,0.219,0.25)*beaconGlow((cl-0.47)*13.)*exp(-1.6*r);
        float coast=0.609 - 0.108*fbm(float2(p.x*3.2,12.7)) - 0.065*cos(p.x*2.75);
        sky=mix(sky,float3(0.061,0.097,0.181)+0.088*sun,0.82*smoothstep(coast,coast+0.003,y));
        // 镜面转向远近两侧，光柱宽度随视角收放，掠过正面时灯芯短暂变亮。
        float phase = t*0.69+2.32;
        float axis = cos(phase);
        float front=pow(max(sin(phase),0.),16.);
        float beamY = v.y-0.083*abs(v.x)*sin(phase);
        float width = 0.008 + 0.074*abs(v.x);
        float beam = beaconGlow(beamY/width)*exp(-abs(v.x)/(0.08+1.95*abs(axis)));
        beam *= smoothstep(-0.01,0.04,v.x*axis)*(0.69+0.42*cl);
        float3 light = float3(1.0,0.803,0.49);
        sky += light * beam * (0.50+0.14*beaconGlow(beamY/width*3.));
        float3 col = sky;
        if (y>e) {
            float z = y-e;
            float depth = 1./(z+0.11);
            float2 sea = float2((p.x+0.57)*depth*1.9,depth*6.5);
            float swell = noise2(sea - float2(t*1.6,t*1.85));
            float wave = noise2(sea*float2(2.,6.) + 3.5*swell + float2(0.55*t,-3.4*t));
            float cap = smoothstep(0.51,0.8,wave*0.73+swell*0.27);
            float3 water = mix(float3(0.082,0.19,0.335),float3(0.011,0.025,0.085),smoothstep(0.0,0.38,z));
            water *= 0.625+0.61*wave;
            float path = beaconGlow((m.x+0.09*(swell-0.5))/(0.087+z*0.38));
            float golden = beaconGlow((v.x+0.16*(swell-.5))/(0.056+z*.33));
            water += float3(0.40,0.655,0.91)*(0.12+0.88*cap)*(path+0.10+0.09*sun);
            water += light*golden*(0.16+0.84*cap)*(0.36+0.46*front);
            col=mix(sky,water,smoothstep(0.,0.003,z));
        }
        float3 rock=float3(0.012,0.019,0.055);
        float ragged = fbm(float2(p.x*25.5,p.y*8.1));
        float island = 0.534 + 0.27*smoothstep(0.05,0.68,abs(v.x)) + 0.052*(ragged-0.5);
        float cliff = min(island-0.19*smoothstep(lamp.x+0.12,lamp.x+0.91,p.x),
                           0.615+0.30*smoothstep(0.,0.5,p.x)+0.049*(ragged-0.48));
        if (y<0.75) {
            col=mix(col,rock+float3(0.028,0.046,0.081)*ragged, smoothstep(cliff,cliff+0.004,y)*(1.-smoothstep(0.667,0.676+0.049*ragged,y)));
        }
        // 锥形塔身、护栏、顶尖和守塔人小屋。
        float X=abs(v.x), Y=v.y;
        float wall = beaconSpan(Y,0.038,0.223) * (1.-smoothstep(0.023+0.088*Y,0.026+0.088*Y,X));
        float lit = 1.-smoothstep(-0.036,0.009,v.x);
        float3 stone = mix(float3(0.059,0.070,0.116),float3(0.623,0.669,0.75),lit*0.76);
        stone*=1.-0.50*beaconSpan(Y,0.102,0.14);
        stone+=light*beaconSpan(X,0.,0.004)*beaconSpan(Y,0.074,0.09)*0.65;
        col=mix(col,stone,wall);
        float roof = beaconSpan(Y,-0.058+0.69*X,-0.029)*step(X,0.042);
        float rail = beaconSpan(Y,0.023,0.039)*step(X,0.043)+beaconSpan(Y,0.008,0.011)*step(X,0.045);
        rail += beaconSpan(Y,-0.092,-0.052)*step(X,0.0019)+beaconSpan(Y,-0.027,0.027)*step(X,0.029);
        col=mix(col,rock,saturate(roof+rail));
        float cottage = abs(v.x-0.095);
        col=mix(col,rock,beaconSpan(Y,0.159+0.48*cottage,0.223)*step(cottage,0.058));
        col+=light*(0.45*beaconSpan(Y,0.195,0.209)*step(abs(cottage-0.029),0.006));
        col+=light*(beaconSpan(Y,-0.022,0.019)*beaconSpan(X,0.,0.021)*0.96
               + (0.62+front)*exp(-length(v)*24.)+0.10*front*exp(-length(v)*5.));
        return col;
    }
    """
}
