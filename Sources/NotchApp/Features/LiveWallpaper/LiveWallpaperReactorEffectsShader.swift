extension LiveWallpaperReactorShader {
    static let effectsSource = #"""
    float2 project(float3 world, float3x3 basis) {
        float3 local = transpose(basis)*world - float3(0,0,2.6);
        return local.xy * (-1.9/local.z);
    }
    float3 prominencePoint(float s, float phase, float angle, float growth, float t) {
        float3 radial = float3(cos(angle),sin(angle),0);
        float3 tangent = float3(-sin(angle),cos(angle),0);
        float arch = sin(s * tau*0.5);
        float separation = 0.055 + growth*0.017;
        // Footpoints remain anchored; the loop rises outward and toward the camera in actual XYZ space.
        float3 point = radial*(0.292+arch*growth*0.168) + tangent*(cos(s*tau*0.5)*separation);
        point.z = 0.025 + arch*(0.035+growth*0.18);
        point += tangent * sin(s*tau*2.0+t*0.9)*arch*growth*0.006;
        return point;
    }
    vertex FlareVertex prominenceVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                         constant Uniforms& u [[buffer(0)]]) {
        float rate = instance == 0 ? 0.36 : 0.24;
        float offset = instance == 0 ? 0.67 : 0.34;
        float cycle = u.time*rate/tau + offset;
        float phase = fract(cycle);
        if (phase >= 0.23) { return {float4(3,3,0,1),0,0,0}; }
        float progress = phase/0.23;
        float life = smoothstep(0.0,0.18,progress)*(1.0-smoothstep(0.66,1.0,progress));
        float growth = smoothstep(0.0,0.62,progress);
        float angle = (instance == 0 ? 0.79 : 3.95) + hash(floor(cycle)+float(instance)*71.0)*1.1;
        uint segment = id/6;
        uint corner = id%6;
        bool end = corner == 1 || corner == 2 || corner == 4;
        float side = corner == 0 || corner == 1 || corner == 3 ? -1.0 : 1.0;
        float s0 = float(segment)/32.0, s1 = float(segment+1)/32.0;
        float3x3 basis = cameraBasis(u);
        float2 a = project(prominencePoint(s0,phase,angle,growth,u.time),basis);
        float2 b = project(prominencePoint(s1,phase,angle,growth,u.time),basis);
        float2 direction = normalize(b-a);
        float2 normal = float2(-direction.y,direction.x);
        float halfWidth = 0.009;
        float2 p = (end ? b : a) + normal*side*halfWidth;
        float2 ndc = p*float2(2.0*u.resolution.y/u.resolution.x,2.0);
        float strength = life*(0.84+u.energy*0.16);
        return {float4(ndc,0,1),side*halfWidth,strength,end ? s1 : s0};
    }
    fragment float4 prominenceFragment(FlareVertex in [[stage_in]]) {
        float d = abs(in.across);
        float filament = exp(-d*d/0.00000072)*0.88;
        float halo = exp(-d*d/0.000012)*0.27 + exp(-d*d/0.000045)*0.075;
        float taper = 0.48 + 0.52*sin(in.progress*tau*0.5);
        return float4(cyan * (filament+halo) * in.strength * taper,0);
    }

    // The sphere's rails are instanced 3D circles in five differently inclined planes.
    // Only their narrow ribbons shade pixels; there are no sphere/particle loops in the fullscreen pass.
    struct OrbitalVertex { float4 position [[position]]; float across; float visibility; float phase; float radius; };
    constant float inclinations[5] = {0.64,1.10,-0.93,0.30,-1.35};
    constant float orbitalYaws[5] = {0.18,1.27,2.11,-0.64,0.83};
    float3 orbitPoint(float angle, uint instance, float time) {
        float tilt = inclinations[instance];
        float yaw = orbitalYaws[instance] + time*(instance%2 == 0 ? 0.005 : -0.007);
        float r = 0.485+float(instance)*0.004;
        float3 p = float3(cos(angle)*r,sin(angle)*r,0);
        p = float3(p.x,p.y*cos(tilt),p.y*sin(tilt));
        return float3(p.x*cos(yaw)+p.z*sin(yaw),p.y,-p.x*sin(yaw)+p.z*cos(yaw));
    }
    vertex OrbitalVertex orbitalVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                       constant Uniforms& u [[buffer(0)]]) {
        uint segment = id/6, corner = id%6;
        bool end = corner == 1 || corner == 2 || corner == 4;
        float side = corner == 0 || corner == 1 || corner == 3 ? -1.0 : 1.0;
        float phase0 = float(segment)/96.0, phase1 = float(segment+1)/96.0;
        float turn = u.time*(0.011+float(instance)*0.002);
        float3 a3 = orbitPoint(phase0*tau+turn,instance,u.time);
        float3 b3 = orbitPoint(phase1*tau+turn,instance,u.time);
        float3x3 basis = cameraBasis(u);
        float2 a = project(a3,basis), b = project(b3,basis);
        float2 direction = (b-a)/max(length(b-a),0.00001);
        float2 normal = float2(-direction.y,direction.x);
        float halfWidth = 0.005;
        float2 p = (end ? b : a)+normal*side*halfWidth;
        float3 world = end ? b3 : a3;
        float visibility = mix(0.036,0.16,smoothstep(-0.25,0.38,world.z));
        return {float4(p*float2(2.0*u.resolution.y/u.resolution.x,2),0,1),
                side*halfWidth,visibility,end ? phase1 : phase0,length(p)};
    }
    fragment float4 orbitalFragment(OrbitalVertex in [[stage_in]]) {
        float d = abs(in.across);
        float sharp = exp(-d*d/0.00000032);
        float halo = exp(-d*d/0.000005)*0.23;
        float dash = 0.68+0.32*ticks(in.phase*tau,64,0.23);
        // Leave the dark central aperture unobstructed; near and far hemispheres differ in brightness.
        float aperture = smoothstep(0.132,0.162,in.radius);
        return float4(cyan*(sharp+halo)*in.visibility*dash*aperture,0);
    }

    struct ParticleVertex { float4 position [[position]]; float2 uv; float strength [[flat]]; float radius; };
    constant float2 corners[6] = {float2(-1,-1),float2(1,-1),float2(1,1),
                                  float2(-1,-1),float2(1,1),float2(-1,1)};
    float2 quadCorner(uint id) {
        return corners[id];
    }
    float3 streamPoint(float phase, float angle, float seed, bool burst) {
        float r = burst ? mix(0.205,0.89,phase) : mix(0.72,0.183,phase);
        float turn = angle+(burst ? -0.12 : 0.25)*phase;
        return float3(cos(turn)*r,sin(turn)*r,(seed-0.5)*0.24+sin(phase*tau*0.5)*0.08);
    }
    vertex ParticleVertex particleVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                         constant Uniforms& u [[buffer(0)]]) {
        float seed = hash(float(instance)+83.0);
        bool burst = instance >= 72;
        float phase, strength;
        if (burst) {
            float wave = fract(u.time*0.28/tau);
            phase = (wave-0.018)/0.23;
            if (phase <= 0.0 || phase >= 1.0) { return {float4(3,3,0,1),0,0,0}; }
            strength = sin(phase*tau*0.5)*(0.18+seed*0.30);
        } else {
            float rate = 0.27+floor(hash(float(instance)+2.0)*8.0)*0.02;
            phase = fract(u.time*rate/tau+seed);
            strength = pow(max(0.0,sin(phase*tau*0.5)),1.5)*(0.10+seed*0.26);
        }
        float angle = seed*tau + u.time*(burst ? 0.003 : -0.005);
        float3x3 basis = cameraBasis(u);
        float2 p = project(streamPoint(phase,angle,seed,burst),basis);
        float2 previous = project(streamPoint(max(0.0,phase-0.028),angle,seed,burst),basis);
        float2 direction = (p-previous)/max(length(p-previous),0.00001);
        float2 normal = float2(-direction.y,direction.x);
        float2 uv = quadCorner(id);
        float halfLength = burst ? 0.009 : 0.006;
        float2 position = p+direction*uv.y*halfLength+normal*uv.x*0.0032;
        return {float4(position*float2(2.0*u.resolution.y/u.resolution.x,2),0,1),
                uv,strength,length(p)};
    }
    fragment float4 particleFragment(ParticleVertex in [[stage_in]]) {
        float glow = exp(-in.uv.x*in.uv.x*4.5-in.uv.y*in.uv.y*1.9);
        float halo = exp(-dot(in.uv,in.uv)*2.0)*0.19;
        float edge = (1.0-smoothstep(0.72,1.0,abs(in.uv.x)))*(1.0-smoothstep(0.72,1.0,abs(in.uv.y)));
        float aperture = smoothstep(0.131,0.158,in.radius);
        return float4(cyan*(glow+halo)*in.strength*edge*aperture,0);
    }

    struct RadarVertex { float4 position [[position]]; float2 local; float time [[flat]]; float side [[flat]]; };
    vertex RadarVertex radarVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                  constant Uniforms& u [[buffer(0)]]) {
        float aspect = u.resolution.x/u.resolution.y;
        float side = instance == 0 ? -1.0 : 1.0;
        float radius = min(0.070,aspect*0.048);
        float2 local = quadCorner(id)*1.08;
        float2 center = float2(side*aspect*0.30,0.30);
        float2 p = center+local*radius;
        return {float4(p*float2(2.0/aspect,2),0,1),local,u.time,side};
    }
    fragment float4 radarFragment(RadarVertex in [[stage_in]]) {
        float r = length(in.local);
        if (r > 1.07) { return float4(0); }
        float a = atan2(in.local.y,in.local.x);
        float sweep = in.time*(in.side < 0 ? 0.18 : -0.13)+in.side*0.7;
        float age = fract((sweep-a)/tau);
        float disc = 1.0-smoothstep(0.97,1.02,r);
        float light = exp(-pow((r-0.98)*110.0,2.0))*0.35;
        light += (exp(-pow((r-0.66)*130.0,2.0))+exp(-pow((r-0.33)*130.0,2.0)))*0.10;
        light += exp(-pow((r-0.92)*85.0,2.0))*ticks(a,60,0.18)*0.24;
        light += (exp(-in.local.x*in.local.x*18000.0)+exp(-in.local.y*in.local.y*18000.0))*0.07*disc;
        light += exp(-age*24.0)*0.085*disc;
        float line = abs(sin(a-sweep))*r;
        light += exp(-line*line/0.000085)*step(0.0,cos(a-sweep))*0.42*disc;
        // Five local return targets. Their motion and brightness follow the scanner, never the OS/network.
        for (int i=0; i<5; ++i) {
            float seed = hash(float(i)+in.side*17.0);
            float angle = seed*tau+in.time*(0.009+float(i)*0.002)*in.side;
            float radius = 0.20+hash(float(i)+11.0)*0.56+0.025*sin(in.time*0.021+seed*tau);
            float2 target = float2(cos(angle),sin(angle))*radius;
            float d = distance(in.local,target);
            float returnAge = fract((sweep-angle)/tau);
            float gain = 0.18+0.65*exp(-returnAge*5.5);
            light += (exp(-d*d/0.00042)+exp(-d*d/0.0036)*0.18)*gain;
        }
        return float4(cyan*light,0);
    }
    """#
}
