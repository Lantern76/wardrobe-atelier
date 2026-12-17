#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Procedural Honed Stone & Brushed Champagne Gold Helpers (ALU-only, <2% GPU @ 120Hz)

static inline float marbleHash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float marbleNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);

    float a = marbleHash21(i + float2(0.0f, 0.0f));
    float b = marbleHash21(i + float2(1.0f, 0.0f));
    float c = marbleHash21(i + float2(0.0f, 1.0f));
    float d = marbleHash21(i + float2(1.0f, 1.0f));

    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float marbleFbm4(float2 p) {
    float value = 0.0f;
    float amplitude = 0.5f;
    float2x2 rot = float2x2(float2(0.84f, 0.54f), float2(-0.54f, 0.84f));
    for (int i = 0; i < 4; ++i) {
        value += amplitude * marbleNoise(p);
        p = (rot * p) * 2.04f + float2(13.7f, 29.3f);
        amplitude *= 0.5f;
    }
    return value;
}

/// Stitchable honed Carrara (Light) & Pietra Grey (Dark) architectural stone surface shader.
/// Renders ultra-subtle wide-scale mineral calcite veining (<= 3.5% contrast) and honed stone micro-grain.
[[ stitchable ]] half4 honedMarblePlinth(
    float2 position,
    half4 color,
    float2 viewSize,
    float isDark,
    float veinSubtlety
) {
    if (color.a <= 0.001h) {
        return color;
    }

    float2 safeSize = max(viewSize, float2(64.0f, 64.0f));
    float2 uv = position / max(safeSize.x, safeSize.y);

    // Wide architectural slab domain warp for natural Italian marble calcite veins
    float2 q = float2(
        marbleFbm4(uv * 2.15f + float2(1.7f, 4.2f)),
        marbleFbm4(uv * 2.15f + float2(6.4f, 2.9f))
    );
    float warp = marbleFbm4(uv * 3.10f + 1.45f * q);

    // Crisp calcite vein filaments (ridge function)
    float veinLine = sin((uv.x * 3.6f + uv.y * 2.2f + warp * 3.8f) * 3.14159265f);
    float filament = pow(clamp(1.0f - abs(veinLine), 0.0f, 1.0f), 7.5f);
    float secondaryCloud = (warp - 0.5f);

    // Honed mineral micro-grain (sub-1% matte stone grit)
    float microGrain = (marbleHash21(floor(position * 0.85f)) - 0.5f) * 0.008f;

    float strength = clamp(veinSubtlety, 0.0f, 1.0f);
    float3 rgb = float3(color.rgb);

    if (isDark > 0.5f) {
        // Pietra Grey Honed Marble: cool charcoal stone with faint warm chalk-calcite veins
        float3 calciteVein = float3(0.84f, 0.81f, 0.75f);
        rgb = mix(rgb, calciteVein, filament * 0.034f * strength);
        rgb += secondaryCloud * 0.014f * strength + microGrain;
    } else {
        // Honed Carrara Marble: warm mineral chalk with dove-slate veins
        float3 doveVein = float3(0.56f, 0.58f, 0.62f);
        rgb = mix(rgb, doveVein, filament * 0.036f * strength);
        rgb += secondaryCloud * 0.012f * strength + microGrain * 0.75f;
    }

    rgb = clamp(rgb, 0.0f, 1.0f);
    return half4(half3(rgb), color.a);
}

/// Stitchable anisotropic brushed 24k Champagne / Dore Gold metallic foil shader
/// for archival seals, registration hardware, and transit highlights.
[[ stitchable ]] half4 brushedChampagneGold(
    float2 position,
    half4 color,
    float2 viewSize,
    float2 lightVec
) {
    if (color.a <= 0.001h) {
        return color;
    }

    float2 safeSize = max(viewSize, float2(16.0f, 16.0f));
    float2 uv = position / safeSize;

    // Fine horizontal brushed-brass lathe striations
    float brush = marbleNoise(float2(position.x * 0.14f, position.y * 1.85f));
    float striation = (brush - 0.5f) * 0.055f;

    // Anisotropic diagonal specular sweep driven by cursor/ambient light vector
    float2 lightCenter = float2(0.5f + lightVec.x * 0.35f, 0.5f + lightVec.y * 0.35f);
    float diagDist = abs((uv.x - lightCenter.x) * 0.72f + (uv.y - lightCenter.y) * 0.69f);
    float sheenBand = exp(-diagDist * 6.5f) * 0.16f;

    float3 goldHighlight = float3(0.98f, 0.91f, 0.73f);
    float3 rgb = float3(color.rgb) + striation;
    rgb = mix(rgb, goldHighlight, clamp(sheenBand, 0.0f, 0.35f));

    return half4(half3(clamp(rgb, 0.0f, 1.0f)), color.a);
}

/// Optical depth-of-field atmospheric pushback tint for Z-axis Spatial Dossier Chapter II / III.
[[ stitchable ]] half4 dossierDepthAtmosphere(
    float2 position,
    half4 color,
    float2 viewSize,
    float depthFactor,
    float isDark
) {
    if (color.a <= 0.001h) {
        return color;
    }
    float d = clamp(depthFactor, 0.0f, 1.0f);
    float2 safeSize = max(viewSize, float2(64.0f, 64.0f));
    float2 centered = (position / safeSize) - float2(0.5f, 0.5f);
    float vignette = clamp(dot(centered, centered) * 0.85f, 0.0f, 0.35f);

    float3 haze = isDark > 0.5f
        ? float3(0.086f, 0.090f, 0.098f)
        : float3(0.955f, 0.951f, 0.943f);

    float3 rgb = mix(float3(color.rgb), haze, d * (0.28f + vignette * 0.35f));
    return half4(half3(clamp(rgb, 0.0f, 1.0f)), color.a);
}
