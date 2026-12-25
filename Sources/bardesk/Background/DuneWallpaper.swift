/// 月泉古城。沿用旧版动态选择标识，城景和窗灯按同一个视口取景。
enum DuneWallpaper {
  static let source = """
    // 一轮 72 秒。所有风、水、星光均使用整倍频，昼夜交界不重置画面。
    struct OasisTime {
        float a, day, night, evening, height;
        float2 sun, moon;
    };
    float oasisStar(float2 p, float a, float amount) {
        float2 id = floor(p);
        float h = hash21(id);
        float2 offset = float2(hash21(id+98.1), hash21(id-6.2));
        float d = length(fract(p) - (0.14+0.72*offset));
        float twinkle = 0.77 + 0.23*cos(a*(5.+floor(h*9.))+offset.y*24.);
        return smoothstep(1.-amount,1.,h)*exp2(-d*d*88.)*twinkle;
    }
    // 月面用球面法线、明暗交界和低频月海形成层次。
    float3 oasisMoon(float2 m) {
        float z = sqrt(max(0.,1.-dot(m,m)));
        float3 normal = float3(m,z);
        float maria = fbm(4.9*m + 1.7*z+15.2);
        float terrain = 0.77 + 0.23*smoothstep(.30,.65,maria) + 0.05*noise2(m*22.);
        float shade = smoothstep(-.03,.15,dot(normal,normalize(float3(-.48,-.21,.87))));
        return mix(float3(.18,.24,.37),float3(1.02,1.05,1.09)*terrain,shade);
    }
    // 高层的薄云和低层积云共享风向与昼夜周期，夜里也由这片云遮挡月光。
    float2 oasisClouds(float2 p, float a) {
        float2 drift = float2(.75*cos(a),.34*sin(a));
        float2 q = p*float2(3.24,9.05);
        float veil = fbm(q*.57 + drift);
        float2 ridge = q + drift*1.65 + .73*veil;
        float cover = fbm(ridge + .52*fbm(ridge*1.85+drift));
        float2 shear = float2(.25*sin(a),.46*cos(a));
        float curl = fbm(ridge*3.4+shear+.74*fbm(ridge*3.9-drift));
        curl = .5+.46*tanh((curl-.47)*3.8);
        return float2(smoothstep(.22,.81,cover*.67+veil*.33), curl);
    }

    float3 oasisSky(float2 uv, float aspect, float px, OasisTime o) {
        float2 p = uv*float2(aspect,1.);
        float2 s = p-o.sun*float2(aspect,1.);
        float2 m = p-o.moon*float2(aspect,1.);
        float sd = length(s), md = length(m);
        float high = saturate(.04+.82*uv.y/o.height);
        float dawn = 1.-o.day-o.night;
        float2 cloud = oasisClouds(p,o.a);
        float cover = saturate(.15+.75*cloud.x+.20*(cloud.y-.5));
        float veil = smoothstep(.04,.91,cover);
        float3 zenith = float3(.047,.111,.205)*o.day + float3(.015,.030,.078)*o.night
                      + mix(float3(.088,.145,.244),float3(.134,.098,.201),o.evening)*dawn;
        float3 horizon = float3(.328,.466,.582)*o.day + float3(.108,.178,.292)*o.night
                       + mix(float3(.741,.456,.281),float3(.723,.345,.231),o.evening)*dawn;
        float3 sky = mix(zenith,horizon,smoothstep(.03,1.04,high));
        // 阴云底部保留暖色的侧光。太阳周围的漫射光随云厚衰减。
        float lit = (1.-veil)*.74+.26;
        float edge = (.32+.68*cloud.y)*lit;
        float3 light = mix(float3(1.,.565,.275),float3(.88,.93,1.),o.day);
        float3 moonlight = float3(.55,.74,1.);
        float3 overhead = mix(float3(.142,.190,.270),float3(.043,.073,.148),o.night);
        overhead += (.060+.13*high)*(cloud.y-.5)*(1.-.54*o.night);
        overhead += .19*high*high*horizon;
        sky = mix(sky,overhead,.63*veil);
        sky += (1.-o.night)*light*edge*(.124+.30*exp(-sd*3.));
        sky += o.night*moonlight*edge*(.048+.26*exp(-md*2.9));
        if (o.night>0.) {
            float2 star = p+float2(.058*cos(o.a),.022*sin(o.a));
            float stars = oasisStar(star*39.,o.a,.15)+.47*oasisStar(star*62.+3.,o.a,.17);
            sky += o.night*(1.-high*.77)*lit*lit*stars*float3(.38,.49,.62);
        }
        float sunR = mix(.031,.052,smoothstep(.68,2.5,aspect));
        float moonR = sunR*.91;
        float sunBlur = px+sunR*(.055+.23*veil);
        float moonBlur = px+moonR*(.055+.215*veil);
        float solarDisc = (1.-smoothstep(sunR-sunBlur,sunR+sunBlur,sd))*smoothstep(-.26,-.11,sin(o.a));
        float lunarDisc = 1.-smoothstep(moonR-moonBlur,moonR+moonBlur,md);
        float3 corona = (1.-o.night)*light*exp(-9.*sd) + o.night*moonlight*exp(-11.*md);
        float halo = .07+.17*lit+.14*(cloud.y-.5);
        sky += halo*corona;
        float rim = (.5-cloud.y)*(.44+.56*lit);
        sky += rim*(light*(1.-o.night)*exp(-sd*3.6)+moonlight*o.night*exp(-md*4.7))*.36;
        float3 disk = mix(float3(.97,.684,.383),float3(.682,.694,.687),o.day);
        sky = mix(sky,disk,solarDisc*(.39+.41*lit));
        if (lunarDisc>.001) {
            float3 moon = mix(moonlight,oasisMoon(m/moonR),.42);
            sky = mix(sky,moon,lunarDisc*(.29+.41*lit));
        }
        return sky*(.82+.18*smoothstep(0.,.22,uv.y));
    }

    // 在泉水所在区域计算短波的表面斜率，用同一个法线采样倒影和光斑。
    float3 oasisWater(float2 at, float a) {
        float2 p = float2(at.x*3.,at.y);
        float3 wave = float3(0.);
        for (int i=0; i<6; ++i) {
            float k = float(i);
            float2 dir = normalize(float2(.24*cos(3.47*k),1.));
            float freq = 146.+64.*k*k;
            float angle = freq*dot(p,dir) + 6.283*hash21(dir) - a*(15.+k*6.);
            float c;
            float s = sincos(angle,c);
            wave += float3(s*220./freq, c*dir)*(.46-.034*k);
        }
        return wave;
    }

    float3 duneScene(texture2d<float> city, texture2d<float> lamps, float2 uv, float aspect, float t) {
        // 长条屏和竖屏分别取景。窄屏向塔楼靠拢，为月亮在上方补出星空。
        float wide = smoothstep(1.4,4.,aspect);
        float portrait = 1.-smoothstep(.55,1.65,aspect);
        // 超长屏按原比例收窄纵向取景，同时维持地平线高度和灯光坐标。
        float baseH = mix(724.+220.*portrait,543.,wide);
        float h = min(baseH,2172./aspect);
        float w = aspect*h;
        float origin = (2172.-w)*mix(.65,.51,wide);
        float horizon = 1.-(347.+6.*wide)/baseH;
        float top = 724.-baseH-27.*wide+(baseH-h)*horizon;
        float2 at = float2(origin+uv.x*w,top+uv.y*h)/float2(2172.,724.);
        float px = max(fwidth(uv.y),.0003);
        float3 base = sampleMaterial(city,at);
        float skyMask = 1.-smoothstep(282.,310.,724.*at.y);
        skyMask = max(skyMask,(1.-smoothstep(380.,394.,at.y*724.))*
            smoothstep(.91,.987,base.b)*smoothstep(.052,.135,base.g-base.r));

        OasisTime o;
        o.a = fract(t/72.)*6.28318530718;
        float altitude = sin(o.a), az = cos(o.a);
        o.evening = .5-.5*az;
        o.height = horizon;
        float reach = mix(.32,.34,wide)*(.91*az+.09*cos(3.*o.a));
        float arc = altitude*(.83+.17*altitude*altitude);
        o.sun = float2(.5-reach, o.height-arc*(o.height-.104)+.013*az);
        o.moon = float2(.5+reach, o.height+(arc+.23)*(o.height-.062)-.012*az);
        o.day = smoothstep(.02,.64,altitude);
        o.night = 1.-smoothstep(-.56,.12,altitude);
        float dusk = 1.-o.night-o.day;
        float3 sky = float3(0.);
        if (skyMask>.001) sky = oasisSky(uv,aspect,px,o);
        if (skyMask>.999) return sky;

        float water = smoothstep(.014,.085,base.g-base.r)*smoothstep(.00,.066,base.b-base.r)*
                      smoothstep(.660,.696,at.y);
        float3 wave = float3(0.);
        if (water>.001) {
            wave = oasisWater(at,o.a);
            float2 refr = float2(wave.y*.003,wave.x*.0017);
            base = mix(base,sampleMaterial(city,at+refr),water*.68);
        }
        float sand = smoothstep(.13,.34,base.r-base.b)*smoothstep(.38,.70,base.r);
        float lum = luminance(base);
        float sunX = abs((uv.x-o.sun.x)*aspect);
        float moonX = abs((uv.x-o.moon.x)*aspect);
        float haze = (1.-smoothstep(.48,.80,at.y))*(.23+.77*exp(-sunX*1.66));
        // 阴天以天空散射光为主，沙坡、瓦面和近岸收住高光。
        float3 day = mix(base, float3(lum), .21)*float3(.438,.480,.521);
        day += float3(.015,.037,.068);
        day += sand*float3(.064,.007,-.032);
        float duneFace = smoothstep(.46,.84,base.r)-.58;
        float direction = mix(1.,-1.,o.evening);
        // 太阳落山时背光面由暖灰转入暮色，塔楼边缘仍留余晖。
        float brightness = .66 + .26*duneFace*direction + .27*haze;
        float3 amber = mix(float3(1.15,.784,.638),float3(1.19,.72,.52),o.evening);
        float3 evening = mix(base,lum*float3(1.,.97,1.),.37)*amber*brightness;
        evening += float3(.029,.024,.068)+haze*float3(.18,.071,.016);
        evening += float3(.089,.04,.01)*sand*direction*duneFace;
        float3 night = (.024+.85*lum)*float3(.202,.311,.49)+base*float3(.011,.023,.067);
        night *= .74+.35*exp(-moonX*1.33);
        night += float3(.0,.009,.035);
        // 云影沿沙丘移动。曙光先照亮远端沙脊，最后才照到近岸。
        float2 drift = float2(.75*cos(o.a),.43*sin(o.a));
        float cover = smoothstep(.36,.83,noise2(float2(at.x*5.4,at.y*8.8)+drift));
        day *= .98-.154*cover*(.55+.45*sand);
        // 用城上薄雾降低瓦片与窗框的局部反差，保留剪影。
        float mist = smoothstep(.35,.61,at.y)*(1.-smoothstep(.675,.84,at.y));
        day = mix(day,float3(.174,.233,.271),.29*mist);
        evening = mix(evening*float3(.739,.776,.819),float3(.242,.184,.198),.19*mist);
        night *= .94+.08*(1.-cover);
        float firstLight = smoothstep(-.23,.35,altitude-.24*(at.y-.53));
        evening *= mix(.56,1.,firstLight);
        float3 col = day*o.day + evening*dusk + night*o.night;

        float warmup = .088*(hash21(float2(floor(at.x*46.),2.8))-.5);
        float lit = 1.-smoothstep(-.23+warmup,.105+warmup,altitude);
        if (lit>.001) {
            float3 windows = sampleMaterial(lamps,at);
            col += (1.57-.12*cos(3.*o.a+110.*at.x))*windows*lit;
        }
        if (water>.001) {
            float2 ripple = float2(wave.y*.025, wave.x*.017 + wave.z*.007);
            float shore = .743+.021*sin(6.*at.x-2.5);
            float2 mirror = float2(at.x,shore-(at.y-shore)*1.25)+ripple;
            float3 reflection = sampleMaterial(lamps,mirror);
            reflection += sampleMaterial(lamps,mirror+float2(.001,.006));
            float roughness = smoothstep(-.48,1.35,wave.z+.33*wave.x);
            float stripe = exp(-abs(sunX+.15*wave.y)*13.);
            float glitter = .076+.10*roughness+.31*pow(roughness,5.);
            float3 light = mix(float3(1.08,.59,.18),float3(.76,.75,.60),o.day);
            float3 spec = (1.-o.night)*(.87-.36*o.day)*light*stripe*glitter;
            spec += o.night*exp(-abs(moonX+.17*wave.y)*16.)*float3(.55,.78,.96)*glitter*.78;
            spec += reflection*lit*(.40+.55*roughness);
            col += water*(spec+(.009*wave.z+.012*wave.x)*float3(.65,.81,.98));
        }
        float bank = smoothstep(.74,1.,uv.y);
        col *= 1.-bank*(.25-.16*o.night);
        return mix(col,sky,skyMask);
    }
    """
}
