enum LiveWallpaperReactorShader {
    static let source = coreSource + "\n\n" + effectsSource

    private static let coreSource = #"""
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float2 resolution; float2 cursor; float time; float energy; float parallax; float cursorStrength; };
    constant float tau = 6.28318530718;
    constant float3 cyan = float3(0.025, 0.77, 1.0);
    struct Vertex { float4 position [[position]]; float2 p; float3 ray; float3 camera [[flat]]; };
    struct FlareVertex { float4 position [[position]]; float across; float strength [[flat]]; float progress; };

    // One perspective camera is shared by the intersected HUD planes and the true 3D flare ribbons.
    float3x3 cameraBasis(constant Uniforms& u) {
        float yaw = 0.10 + 0.08 * sin(u.time * 0.047) + u.cursor.x * u.parallax * u.cursorStrength * 0.30;
        float pitch = 0.38 + 0.045 * sin(u.time * 0.031) + u.cursor.y * u.parallax * u.cursorStrength * 0.24;
        float sx = sin(pitch), cx = cos(pitch), sy = sin(yaw), cy = cos(yaw);
        return float3x3(float3(cy,0,-sy), float3(sy*sx,cx,cy*sx), float3(sy*cx,-sx,cy*cx));
    }
    vertex Vertex reactorVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
        float2 ndc = id == 0 ? float2(-1,-1) : (id == 1 ? float2(3,-1) : float2(-1,3));
        float2 p = ndc * float2(u.resolution.x / u.resolution.y,1) * 0.5;
        float3x3 basis = cameraBasis(u);
        return { float4(ndc,0,1), p, basis * float3(p,-1.9), basis * float3(0,0,2.6) };
    }
    float hash(float n) { return fract(sin(n * 91.345 + 7.18) * 47453.5453); }
    float arc(float angle, float start, float extent) {
        float x = fract((angle - start) / tau);
        return smoothstep(0.0,0.003,x) * (1.0-smoothstep(extent-0.003,extent,x));
    }
    float ticks(float angle, float count, float duty) {
        float x = fract(angle / tau * count);
        return smoothstep(0.0,0.075,x) * (1.0-smoothstep(duty-0.075,duty,x));
    }
    float emission(float distance, float width, float aa) {
        float d = abs(distance);
        float sharp = 1.0-smoothstep(width,width+aa,d);
        float halo = exp(-d*d/0.000027) * 0.23 + exp(-d*d/0.00022) * 0.048;
        return sharp + halo;
    }
    constant float radii[12] = {0.173,0.187,0.210,0.233,0.248,0.272,0.295,0.317,0.343,0.368,0.391,0.418};
    constant float depths[12] = {0.065,-0.025,0.095,-0.055,0.035,-0.080,0.08,-0.035,0.075,-0.095,0.025,-0.02};
    constant float speeds[12] = {0.052,-0.029,0.041,-0.013,0.018,-0.037,0.027,-0.015,0.011,-0.021,0.014,0.019};
    float3 environment(float2 p, constant Uniforms& u) {
        float t = u.time;
        float r = length(p);
        float2 drift = p + u.cursor*u.parallax*0.014;
        // Broad, moving ion clouds span even ultrawide displays; no texture upload or noise simulation.
        float cloud = sin(drift.x*2.3 + sin(drift.y*3.1+t*0.021)*1.4 + t*0.013);
        cloud += 0.5*sin(drift.x*4.8-drift.y*2.7-t*0.017);
        float fog = smoothstep(-1.2,1.4,cloud);
        float ribbon = exp(-pow((drift.y-0.18*sin(drift.x*1.9+t*0.023))*4.1,2.0));
        float3 color = float3(0.003,0.012,0.025);
        color += float3(0.005,0.035,0.060)*fog*(0.35+0.65*ribbon);
        color += float3(0.003,0.014,0.033)*exp(-abs(drift.y+0.24)*3.0);
        // Two translucent plasma veils at different spatial scales add depth to the broad fog.
        float2 warp = float2(sin(drift.y*2.7+t*0.011),cos(drift.x*1.8-t*0.009))*0.28;
        float veil = sin((drift.x+warp.x)*3.4+t*0.015)*sin((drift.y+warp.y)*3.1-t*0.007);
        veil += 0.34*sin(drift.x*6.7+drift.y*4.3+t*0.019);
        float plasma = pow(smoothstep(-0.65,1.05,veil),2.0);
        float layered = exp(-abs(drift.y-0.14*sin(drift.x*2.2-t*0.017))*1.8);
        color += float3(0.003,0.018,0.052)*plasma*layered;
        float wisps = exp(-pow((veil-0.31)*6.8,2.0));
        color += float3(0.001,0.008,0.021)*wisps*layered;

        // A gently deforming neural lattice: analytic cells keep work bounded at every resolution.
        float2 field = drift*8.0 + float2(sin(t*0.006),cos(t*0.004)-1.0);
        field += float2(sin(drift.y*3.0+t*0.027),sin(drift.x*2.1-t*0.019))*0.18;
        float2 cell = floor(field);
        float2 f = fract(field);
        float2 edge = min(f,1.0-f);
        float aa = 10.0/u.resolution.y;
        float lattice = (1.0-smoothstep(0.002,0.002+aa,min(edge.x,edge.y)))*0.018;
        float diagonal = abs(f.x-f.y)*0.7071;
        float seed = hash(dot(cell,float2(17,83)));
        lattice += (1.0-smoothstep(0.002,0.002+aa,diagonal))*step(0.64,seed)*0.027;
        float2 nearest = floor(field+0.5);
        float nodeSeed = hash(dot(nearest,float2(17,83)));
        float nodeDistance = length(field-nearest);
        float pulse = 0.5+0.5*sin(t*(0.17+floor(nodeSeed*11.0)*0.01)+nodeSeed*tau);
        float nodes = exp(-nodeDistance*nodeDistance/0.0007)*(0.10+0.17*pulse);
        nodes += exp(-nodeDistance*nodeDistance/0.012)*0.025*pulse;
        float outer = smoothstep(0.23,0.43,r);
        color += cyan*(lattice+nodes)*outer;

        // A soft energy wave travels from the reactor across the surrounding field and fades before wrapping.
        float phase = fract(t*0.28/tau);
        float envelope = smoothstep(0.0,0.12,phase)*(1.0-smoothstep(0.72,1.0,phase));
        float waveDistance = r-(0.30+phase*2.5);
        float wave = exp(-waveDistance*waveDistance/0.003)*0.026;
        wave += exp(-waveDistance*waveDistance/0.000025)*0.035;
        color += cyan*wave*envelope*outer;
        // The central aperture stays deep and quiet; telemetry at the sides retains contrast.
        return color*mix(0.24,1.0,smoothstep(0.09,0.19,r));
    }
    fragment float4 reactorFragment(Vertex in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float rScreen = length(in.p);
        float3 color = environment(in.p,u);
        // Only a small central region pays for perspective ring-plane intersections.
        if (rScreen > 0.43) { return float4(color,1); }
        float3 ray = normalize(in.ray);
        float aa = 1.6 / u.resolution.y;
        float breath = 0.94 + 0.06 * sin(u.time*1.35);
        float3 light = 0;
        for (int i=0; i<12; ++i) {
            float fi = float(i);
            // Independent plane normals and genuine depth produce differential perspective/parallax.
            float3 normal = normalize(float3((hash(fi+3)-0.5)*0.11,(hash(fi+8)-0.5)*0.12,1));
            float3 right = normalize(cross(float3(0,1,0),normal));
            float3 up = cross(normal,right);
            float3 origin = float3(0,0,depths[i]);
            float hitTime = dot(origin-in.camera,normal)/dot(ray,normal);
            float3 hit = in.camera + ray*hitTime - origin;
            float2 local = float2(dot(hit,right),dot(hit,up));
            float r = length(local), distance = r-radii[i];
            if (abs(distance) > 0.024) { continue; }
            float a = atan2(local.y,local.x) + u.time*speeds[i];
            float seed = hash(fi+2)*tau;
            float longArc = arc(a,seed,0.37+hash(fi+15)*0.40);
            float shortArc = arc(a,seed+4.8,0.08+hash(fi+20)*0.09);
            float mask = max(longArc,shortArc);
            float width = 0.00055, gain = 0.32;
            if (i == 0) { mask = max(arc(a,0.1,0.80),arc(a,5.6,0.10)); width = 0.0018; gain = 0.94*breath; }
            else if (i == 1) { mask *= ticks(a,95,0.28); width = 0.0022; gain = 0.37; }
            else if (i == 2) {
                // Tiny outlined status cells follow only a partial circumference.
                float cellX = (fract(a/tau*44.0)-0.5)*radii[i]*tau/44.0;
                float2 d = abs(float2(cellX,distance))-float2(0.0051,0.0054);
                float box = length(max(d,0.0)) + min(max(d.x,d.y),0.0);
                light += cyan * emission(box,0.00045,aa) * mask * 0.42;
                continue;
            }
            else if (i == 4) { mask *= ticks(a,128,0.20); width = 0.0025; gain = 0.41; }
            else if (i == 6) { width = 0.0015; gain = 0.73; }
            else if (i == 7) { mask *= ticks(a,55,0.55); width = 0.0018; gain = 0.46; }
            else if (i == 9) { mask *= ticks(a,27,0.58); width = 0.003; gain = 0.60; }
            else if (i == 11) { width = 0.0011; gain = 0.79; }
            float facing = 0.79 + 0.21*clamp(dot(normal,normalize(in.camera)),0.0,1.0);
            float sweep = 0.84 + 0.16*cos(a+fi*1.9);
            light += cyan * emission(distance,width,aa) * mask * gain * facing * sweep;
            // Faint ghost edge reveals a second surface on selected holographic rails.
            if (i == 6 || i == 11) {
                light += cyan * emission(distance+0.004,0.00025,aa) * mask * 0.105;
            }
        }
        // The aperture stays dark and round. Its rim supplies the glow, rather than filling its center.
        color += light * (0.96 + u.energy*0.08);
        color += cyan * exp(-pow((rScreen-0.128)*35.0,2.0))*0.010;
        return float4(clamp(color,0.0,1.0),1);
    }
    """#
}
