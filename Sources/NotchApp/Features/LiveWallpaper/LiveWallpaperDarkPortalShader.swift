import SpriteKit

/// Grimdark cinematic GLSL/Metal shaders for «Тёмный Портал» (The Dark Portal — Outland):
/// 1. `makeVortexShader()` — smoky, desaturated abyssal jade-emerald Fel vortex with dark cavity depth
///    and glowing sulfur-emerald veins swirling into a dark dimensional throat.
/// 2. `makeFelFireShader(seed:)` — smoky, grounded dark-emerald Fel fire roaring from rusted iron braziers.
/// Neither shader uses early `return;` to remain compatible with SpriteKit's Metal transpiler.
@MainActor
enum LiveWallpaperDarkPortalShader {
    static let energyName = "u_energy"
    static let surgeName = "u_surge"
    static let phaseName = "u_phase"
    static let cursorName = "u_cursor"
    static let cursorStrengthName = "u_cursor_strength"
    static let windName = "u_wind"
    static let flareName = "u_flare"
    static let seedName = "u_seed"

    static func makeVortexShader() -> SKShader {
        let shader = SKShader(source: vortexSource)
        shader.uniforms = [
            SKUniform(name: energyName, float: 0.25),
            SKUniform(name: surgeName, float: 0),
            SKUniform(name: phaseName, float: 0),
            SKUniform(name: cursorName, vectorFloat2: SIMD2(0.5, 0.5)),
            SKUniform(name: cursorStrengthName, float: 0)
        ]
        return shader
    }

    static func makeFelFireShader(seed: Float) -> SKShader {
        let shader = SKShader(source: fireSource)
        shader.uniforms = [
            SKUniform(name: phaseName, float: seed * 5.0),
            SKUniform(name: windName, float: 0),
            SKUniform(name: flareName, float: 0),
            SKUniform(name: seedName, float: seed)
        ]
        return shader
    }

    private static let vortexSource = """
    float hash(vec2 p) {
        return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
    }

    float noise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        vec2 u = f * f * (3.0 - 2.0 * f);
        float a = hash(i);
        float b = hash(i + vec2(1.0, 0.0));
        float c = hash(i + vec2(0.0, 1.0));
        float d = hash(i + vec2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float fbm(vec2 p) {
        float v = 0.0;
        float amp = 0.52;
        mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
        for (int i = 0; i < 5; i++) {
            v += amp * noise(p);
            p = rot * p * 2.04 + vec2(1.9, 3.3);
            amp *= 0.5;
        }
        return v;
    }

    void main() {
        vec2 uv = v_tex_coord;
        // Aspect-corrected polar space centered inside the monolithic stone arch
        vec2 p = (uv - vec2(0.5, 0.49)) * vec2(1.0, 1.98);

        // Cursor gravitational pull bends the swirling Fel currents
        vec2 cPos = (u_cursor - vec2(0.5, 0.49)) * vec2(1.0, 1.98);
        vec2 toCursor = cPos - p;
        float cDist = length(toCursor);
        float pull = u_cursor_strength * exp(-cDist * 1.9) * 0.22;
        p -= toCursor * pull;

        float r = length(p);
        float angle = atan(p.y, p.x);
        float t = u_phase;

        // Layer 1: Heavy smoky dimensional void mist
        float twist1 = angle + log(r + 0.16) * 3.2 - t * 0.78;
        vec2 q1 = vec2(cos(twist1), sin(twist1)) * (r * 2.5) + vec2(t * 0.16, -t * 0.12);
        float n1 = fbm(q1);

        // Layer 2: Domain-warped sinister Fel clouds
        float twist2 = angle - log(r + 0.22) * 2.0 + t * 0.42;
        vec2 q2 = vec2(cos(twist2), sin(twist2)) * (r * 3.6) + vec2(n1 * 2.3, -n1 * 1.7);
        float n2 = fbm(q2);

        // Layer 3: Sharp luminous Fel veins spiraling into the abyss
        float spiralWave = 0.5 + 0.5 * sin(angle * 3.0 + log(r + 0.08) * 6.6 - t * 1.75 + n1 * 3.8);
        float ribbons = pow(clamp(spiralWave * n2 * 1.38, 0.0, 1.0), 2.35);

        // Dark hypnotic dimensional throat framed by glowing inner turbulence
        float eyeDarkness = smoothstep(0.02, 0.24, r);
        float innerHalo = exp(-pow((r - 0.24) * 4.4, 2.0)) * (0.48 + 0.52 * n2);
        float outerVeil = exp(-r * 1.45) * n1;

        float field = outerVeil * 0.58 + n2 * 0.36 + ribbons * 0.68 + innerHalo * 0.50;
        field *= mix(0.32, 1.0, eyeDarkness);
        field *= 0.76 + u_energy * 0.20 + u_surge * 0.48;
        field += u_cursor_strength * exp(-cDist * 4.0) * 0.28;

        // Deep stone-arch occlusion shadow so the portal sits recessed inside heavy wet basalt
        float sideDepth = smoothstep(0.50, 0.28, abs(uv.x - 0.5));
        float topDepth = smoothstep(1.0, 0.70, uv.y);
        float bottomDepth = smoothstep(0.0, 0.10, uv.y);
        float cavityShadow = mix(0.18, 1.0, sideDepth * topDepth) * mix(0.36, 1.0, bottomDepth);

        // Desaturated grimdark cinematic Fel palette (obsidian-jade -> smoky toxic green -> restrained sulfur-lime core)
        vec3 voidCol   = vec3(0.005, 0.018, 0.010);
        vec3 deepJade  = vec3(0.022, 0.16, 0.068);
        vec3 toxicMid  = vec3(0.095, 0.48, 0.165);
        vec3 sulfurFel = vec3(0.36, 0.80, 0.24);
        vec3 hotVein   = vec3(0.76, 0.94, 0.62);

        vec3 col = mix(voidCol, deepJade, smoothstep(0.10, 0.38, field));
        col = mix(col, toxicMid, smoothstep(0.36, 0.68, field));
        col = mix(col, sulfurFel, smoothstep(0.66, 0.98, field));
        col = mix(col, hotVein, smoothstep(0.96, 1.38, field));

        // Subtle smoky mist creeping over the cracked stone threshold
        float thresholdMist = exp(-uv.y * 14.0) * (0.22 + 0.18 * n2);
        col = col * cavityShadow + vec3(0.10, 0.42, 0.16) * thresholdMist * sideDepth;

        gl_FragColor = vec4(col, 1.0);
    }
    """

    private static let fireSource = """
    float hash(vec2 p) {
        return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
    }

    float noise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        vec2 u = f * f * (3.0 - 2.0 * f);
        return mix(
            mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
            mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
            u.y
        );
    }

    float fbm(vec2 p) {
        float v = 0.0;
        float a = 0.55;
        for (int i = 0; i < 4; i++) {
            v += a * noise(p);
            p = p * 2.08 + vec2(1.3, 2.7);
            a *= 0.5;
        }
        return v;
    }

    void main() {
        vec2 uv = v_tex_coord;
        float t = u_phase + u_seed * 17.3;

        float sway = u_wind * uv.y * uv.y * 0.16 + sin(t * 1.4 + uv.y * 4.2) * 0.038 * uv.y;
        float x = (uv.x - 0.5) - sway;
        float y = uv.y;

        vec2 flowA = vec2(x * 3.9, y * 3.1 - t * 1.15);
        float n1 = fbm(flowA);
        vec2 flowB = vec2(x * 7.4 + (n1 - 0.5) * 1.9, y * 5.8 - t * 1.95);
        float n2 = fbm(flowB);

        float halfWidth = mix(0.40, 0.05, pow(clamp(y, 0.0, 1.0), 0.78));
        float radial = 1.0 - smoothstep(0.0, halfWidth, abs(x + (n1 - 0.5) * 0.24 * y));
        float heightFade = smoothstep(1.0, 0.12 + u_flare * 0.05, y + (0.54 - n2) * 0.58);
        float baseMask = smoothstep(0.0, 0.11, y);

        float shape = radial * heightFade * baseMask;
        float flame = clamp(shape * (0.78 + n2 * 1.05) * (1.0 + u_flare * 0.24), 0.0, 1.35);

        // Grounded grimdark Fel flame: dark smoky jade outer wisps -> muted toxic emerald -> warm sulfur-lime heart
        vec3 smokeEdge = vec3(0.025, 0.24, 0.085);
        vec3 felMid    = vec3(0.14, 0.62, 0.18);
        vec3 felHeart  = vec3(0.68, 0.88, 0.48);

        vec3 col = mix(smokeEdge, felMid, smoothstep(0.18, 0.60, flame));
        col = mix(col, felHeart, smoothstep(0.62, 1.08, flame));

        float alpha = smoothstep(0.14, 0.52, flame) * 0.88;
        gl_FragColor = vec4(col * alpha, alpha);
    }
    """
}
