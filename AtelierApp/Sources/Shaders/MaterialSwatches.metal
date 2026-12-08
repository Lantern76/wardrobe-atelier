#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Procedural Noise & Microfacet Helpers (ALU-only, <5% GPU @ 120Hz)

static inline float swatchHash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float2 swatchHash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.xx + p3.yz) * p3.zy);
}

static inline float swatchValueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);

    float a = swatchHash21(i + float2(0.0f, 0.0f));
    float b = swatchHash21(i + float2(1.0f, 0.0f));
    float c = swatchHash21(i + float2(0.0f, 1.0f));
    float d = swatchHash21(i + float2(1.0f, 1.0f));

    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float swatchFbm3(float2 p) {
    float sum = 0.0f;
    float amp = 0.5f;
    float2x2 rot = float2x2(float2(0.80f, 0.60f), float2(-0.60f, 0.80f));
    for (int octave = 0; octave < 3; ++octave) {
        sum += amp * swatchValueNoise(p);
        p = (rot * p) * 2.03f + float2(17.1f, 31.7f);
        amp *= 0.5f;
    }
    return sum;
}

static inline float3 swatchSafeNormalize(float3 v) {
    float lenSq = dot(v, v);
    if (lenSq < 1e-8f) {
        return float3(0.0f, 0.0f, 1.0f);
    }
    return v * rsqrt(lenSq);
}

static inline float swatchDistributionGGX(float nDotH, float alpha) {
    float a2 = alpha * alpha;
    float denom = (nDotH * nDotH) * (a2 - 1.0f) + 1.0f;
    return a2 / max(3.14159265f * denom * denom, 1e-4f);
}

static inline float swatchGeometrySmithGGX(float nDotV, float nDotL, float alpha) {
    float k = ((alpha + 1.0f) * (alpha + 1.0f)) * 0.125f;
    float gv = nDotV / max(nDotV * (1.0f - k) + k, 1e-4f);
    float gl = nDotL / max(nDotL * (1.0f - k) + k, 1e-4f);
    return gv * gl;
}

static inline float swatchFresnelSchlick(float cosTheta, float f0) {
    float m = clamp(1.0f - cosTheta, 0.0f, 1.0f);
    float m2 = m * m;
    return f0 + (1.0f - f0) * (m2 * m2 * m);
}

// MARK: - 1. Pebble-Grain Calfskin, Box Calf, Shell Cordovan & Waxed Cotton

[[ stitchable ]] half4 pebbleGrainCalfskin(
    float2 position,
    half4 currentColor,
    float2 size,
    float2 lightVec,
    float roughness,
    float sheen
) {
    if (currentColor.a <= 0.0001h) {
        return currentColor;
    }

    float alpha = float(currentColor.a);
    float3 baseAlbedo = clamp(float3(currentColor.rgb) / max(alpha, 1e-4f), 0.0f, 1.0f);

    float2 safeSize = max(size, float2(16.0f, 16.0f));
    float2 uv = clamp(position / safeSize, 0.0f, 1.0f);

    float clampedRough = clamp(roughness, 0.08f, 0.96f);
    float clampedSheen = clamp(sheen, 0.0f, 1.0f);

    // Adaptive grain density: fine pores on small pills, rich Scotch-grain pebbles on cards
    float minDim = min(safeSize.x, safeSize.y);
    float cellScale = (minDim < 36.0f) ? 0.36f : 0.19f;
    float2 gp = position * cellScale;

    // 2D Cellular Voronoi (F1 nearest seed, F2 second-nearest seed for pore crevices)
    float2 cellId = floor(gp);
    float2 cellUv = fract(gp);

    float f1 = 8.0f;
    float f2 = 8.0f;
    float2 nearestDelta = float2(0.0f);

    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            float2 neighbor = float2(float(i), float(j));
            float2 jitter = 0.16f + 0.68f * swatchHash22(cellId + neighbor);
            float2 diff = neighbor + jitter - cellUv;
            float dist = length(diff);
            if (dist < f1) {
                f2 = f1;
                f1 = dist;
                nearestDelta = diff;
            } else if (dist < f2) {
                f2 = dist;
            }
        }
    }

    // Crevice edge metric & convex pebble cushion profile
    float poreEdge = clamp(f2 - f1, 0.0f, 1.0f);
    float pebbleDome = smoothstep(0.04f, 0.42f, poreEdge);

    // 3-octave fBm micro-creases (hide flex lines & oil-tanned ripple)
    float creaseBase = swatchFbm3(position * 0.045f);
    float creaseDx = swatchFbm3((position + float2(1.25f, 0.0f)) * 0.045f) - creaseBase;
    float creaseDy = swatchFbm3((position + float2(0.0f, 1.25f)) * 0.045f) - creaseBase;

    // Smooth box-calf / shell-cordovan attenuates pebble depth while preserving hide ripple
    float grainRelief = mix(0.14f, 0.62f, smoothstep(0.15f, 0.72f, clampedRough));
    float2 domeSlope = -nearestDelta * (grainRelief * (0.45f + 0.55f * pebbleDome));
    float2 creaseSlope = float2(creaseDx, creaseDy) * (0.42f + 0.35f * clampedRough);

    float3 N = swatchSafeNormalize(float3(domeSlope + creaseSlope, 1.0f));
    float2 clampedLight = clamp(lightVec, float2(-1.25f), float2(1.25f));
    float3 L = swatchSafeNormalize(float3(-clampedLight.x * 0.78f, -clampedLight.y * 0.78f, 0.82f));
    float3 V = swatchSafeNormalize(float3((0.5f - uv.x) * 0.32f, (0.5f - uv.y) * 0.32f, 1.0f));
    float3 H = swatchSafeNormalize(L + V);

    float nDotL = max(dot(N, L), 0.0f);
    float nDotV = max(dot(N, V), 0.05f);
    float nDotH = max(dot(N, H), 0.0f);
    float vDotH = max(dot(V, H), 0.0f);

    // GGX microfacet specular lobe + secondary broad cordovan wax coat lobe
    float ggxAlpha = max(0.06f, clampedRough * clampedRough * 0.78f);
    float D = swatchDistributionGGX(nDotH, ggxAlpha);
    float G = swatchGeometrySmithGGX(nDotV, nDotL, ggxAlpha);
    float F = swatchFresnelSchlick(vDotH, 0.045f + 0.055f * clampedSheen);
    float specPrimary = (D * G * F) / max(4.0f * nDotV * max(nDotL, 0.12f), 0.08f);

    // Broad wax/oil topcoat Blinn-Phong sheen
    float waxPower = mix(42.0f, 10.0f, clampedRough);
    float specCoat = pow(nDotH, waxPower) * (0.12f + 0.30f * clampedSheen);

    // Pore ambient occlusion & subtle warm oil-pullup lift on pebble crowns
    float poreOcclusion = mix(0.83f, 1.05f, pebbleDome);
    float diffuseWrap = mix(0.84f, 1.12f, nDotL * 0.7f + 0.3f);

    float3 pullupTint = mix(baseAlbedo, min(baseAlbedo * 1.18f + float3(0.03f, 0.02f, 0.01f), float3(1.0f)), pebbleDome * 0.25f);
    float3 specTint = mix(float3(1.0f, 0.98f, 0.94f), min(baseAlbedo + float3(0.65f), float3(1.0f)), 0.25f);
    float specStrength = clamp(specPrimary * (0.14f + 0.38f * clampedSheen) + specCoat * nDotL, 0.0f, 0.55f);

    float3 shaded = pullupTint * (poreOcclusion * diffuseWrap) + specTint * specStrength;
    shaded = clamp(shaded, 0.0f, 1.0f);

    return half4(half3(shaded * alpha), currentColor.a);
}

// MARK: - 2. Reverse-Calf Suede, Carded Wool Flannel & Cashmere Nap

[[ stitchable ]] half4 suedeAndFlannelNap(
    float2 position,
    half4 currentColor,
    float2 size,
    float2 lightVec,
    float roughness,
    float sheen
) {
    if (currentColor.a <= 0.0001h) {
        return currentColor;
    }

    float alpha = float(currentColor.a);
    float3 baseAlbedo = clamp(float3(currentColor.rgb) / max(alpha, 1e-4f), 0.0f, 1.0f);

    float2 safeSize = max(size, float2(16.0f, 16.0f));
    float2 uv = clamp(position / safeSize, 0.0f, 1.0f);

    float clampedRough = clamp(roughness, 0.20f, 1.0f);
    float clampedSheen = clamp(sheen, 0.0f, 1.0f);

    // Brushed nap orientation + subtle finger-sweep lie variation across the swatch
    float napLieWave = swatchFbm3(position * 0.018f) * 2.0f - 1.0f;
    float brushAngle = 0.38f + napLieWave * 0.42f;
    float2 brushDir = float2(cos(brushAngle), sin(brushAngle));
    float2 brushOrtho = float2(-brushDir.y, brushDir.x);

    // Anisotropic brushed micro-fiber stipple (elongated along brush direction)
    float2 fiberCoord = float2(dot(position, brushDir) * 0.34f, dot(position, brushOrtho) * 1.15f);
    float coarseNap = swatchFbm3(fiberCoord * 0.42f);
    float microTip = swatchValueNoise(fiberCoord * 2.10f);
    float fineStipple = swatchHash21(floor(position * 1.35f));

    float fiberHeight = coarseNap * 0.55f + microTip * 0.33f + fineStipple * 0.12f;
    float2 napNormalXY = brushDir * ((microTip - 0.5f) * 0.52f) + brushOrtho * ((coarseNap - 0.5f) * 0.44f);
    napNormalXY *= (0.55f + 0.45f * clampedRough);

    float3 N = swatchSafeNormalize(float3(napNormalXY, 1.0f));
    float2 clampedLight = clamp(lightVec, float2(-1.25f), float2(1.25f));
    float3 L = swatchSafeNormalize(float3(-clampedLight.x * 0.80f, -clampedLight.y * 0.80f, 0.78f));
    float3 V = swatchSafeNormalize(float3((0.5f - uv.x) * 0.48f, (0.5f - uv.y) * 0.48f, 0.92f));
    float3 H = swatchSafeNormalize(L + V);

    float nDotL = max(dot(N, L), 0.0f);
    float nDotV = clamp(dot(N, V), 0.04f, 1.0f);
    float nDotH = clamp(dot(N, H), 0.0f, 0.9999f);

    // Estevez-Kulla "Charlie" velvet/cloth retroreflective microfiber distribution
    float charlieAlpha = mix(0.24f, 0.68f, clampedRough);
    float invAlpha = 1.0f / charlieAlpha;
    float sinThetaSq = max(1.0f - nDotH * nDotH, 0.0f);
    float charlieD = (2.0f + invAlpha) * pow(sinThetaSq, 0.5f * invAlpha) / (2.0f * 3.14159265f);
    float charlieSpec = charlieD / (4.0f * (nDotL + nDotV - nDotL * nDotV + 0.15f));

    // Grazing Fresnel velvet rim-lighting & chalky suede fiber bloom
    float grazingRim = pow(clamp(1.0f - nDotV, 0.0f, 1.0f), 2.4f);
    float rimLight = grazingRim * (0.35f + 0.65f * nDotL);

    // Soft wrap diffuse characteristic of carded flannel & napped suede
    float wrapDiffuse = (dot(N, L) + 0.55f) / 1.55f;
    float napShade = mix(0.86f, 1.09f, fiberHeight) * mix(0.88f, 1.08f, clamp(wrapDiffuse, 0.0f, 1.0f));
    float lieContrast = 1.0f + napLieWave * 0.045f;

    float3 velvetSheenColor = mix(min(baseAlbedo + float3(0.32f), float3(1.0f)), float3(0.98f, 0.96f, 0.93f), 0.35f);
    float velvetGain = clamp(charlieSpec * (0.12f + 0.26f * clampedSheen) + rimLight * (0.14f + 0.24f * clampedSheen), 0.0f, 0.42f);

    float3 shaded = baseAlbedo * (napShade * lieContrast) + velvetSheenColor * velvetGain;
    shaded = clamp(shaded, 0.0f, 1.0f);

    return half4(half3(shaded * alpha), currentColor.a);
}

// MARK: - 3. 45-Degree Micro-Twill Weave & Anisotropic Ward / Kajiya-Kay Ribbon Sheen

[[ stitchable ]] half4 anisotropicTwillSheen(
    float2 position,
    half4 currentColor,
    float2 size,
    float2 lightVec,
    float roughness,
    float sheen
) {
    if (currentColor.a <= 0.0001h) {
        return currentColor;
    }

    float alpha = float(currentColor.a);
    float3 baseAlbedo = clamp(float3(currentColor.rgb) / max(alpha, 1e-4f), 0.0f, 1.0f);

    float2 safeSize = max(size, float2(16.0f, 16.0f));
    float2 uv = clamp(position / safeSize, 0.0f, 1.0f);

    float clampedRough = clamp(roughness, 0.08f, 0.95f);
    float clampedSheen = clamp(sheen, 0.0f, 1.0f);

    // 45-degree Savile Row 2/2 diagonal twill coordinate basis
    const float invSqrt2 = 0.70710678f;
    float2 waleBasis = float2(invSqrt2, invSqrt2);      // +45 deg twill ridge tangent
    float2 crossBasis = float2(-invSqrt2, invSqrt2);    // -45 deg cross-wale bitangent

    float waleCoord = dot(position, waleBasis);
    float crossCoord = dot(position, crossBasis);

    // Fine yarn spacing + natural linen/denim slub modulation driven by roughness
    float slubNoise = swatchFbm3(float2(position.x * 0.06f, position.y * 0.22f));
    float slubAmount = smoothstep(0.42f, 0.88f, clampedRough) * (slubNoise - 0.5f) * 0.14f;

    float twillPhase = crossCoord * 1.65f;
    float twillRidge = sin(twillPhase);
    float twillSlope = cos(twillPhase);

    // Warp/weft micro-interlacing along the wale
    float yarnInterlace = sin(waleCoord * 2.20f + crossCoord * 0.75f);
    float weaveDepth = mix(0.08f, 0.26f, clampedRough);

    float2 normalOffset = crossBasis * (twillSlope * weaveDepth) + waleBasis * (yarnInterlace * weaveDepth * 0.35f);
    float3 N = swatchSafeNormalize(float3(normalOffset, 1.0f));

    // Dual orthonormal yarn tangents (primary twill wale T1 & cross-yarn weft T2)
    float3 T1 = swatchSafeNormalize(float3(waleBasis.x, waleBasis.y, -twillSlope * weaveDepth * 0.5f));
    float3 T2 = swatchSafeNormalize(cross(N, T1));

    float2 clampedLight = clamp(lightVec, float2(-1.25f), float2(1.25f));
    float3 L = swatchSafeNormalize(float3(-clampedLight.x * 0.85f, -clampedLight.y * 0.85f, 0.76f));
    float3 V = swatchSafeNormalize(float3((0.5f - uv.x) * 0.42f, (0.5f - uv.y) * 0.42f, 0.94f));
    float3 H = swatchSafeNormalize(L + V);

    float nDotL = max(dot(N, L), 0.0f);
    float nDotV = max(dot(N, V), 0.06f);
    float nDotH = max(dot(N, H), 0.08f);

    float t1DotH = dot(T1, H);
    float t2DotH = dot(T2, H);

    // Anisotropic Ward elliptical specular lobe (tight across twill ridge, elongated along yarn)
    float alphaAlong = mix(0.28f, 0.62f, clampedRough);
    float alphaAcross = mix(0.075f, 0.24f, clampedRough);
    float wardExponent = -((t1DotH * t1DotH) / (alphaAlong * alphaAlong) +
                           (t2DotH * t2DotH) / (alphaAcross * alphaAcross)) / (nDotH * nDotH);
    float wardSpec = exp(max(wardExponent, -20.0f)) /
                     max(4.0f * 3.14159265f * alphaAlong * alphaAcross * sqrt(max(nDotL * nDotV, 0.02f)), 0.12f);

    // Kajiya-Kay dual-tangent silk/worsted luster ribbon
    float sinT1H = sqrt(max(1.0f - t1DotH * t1DotH, 0.0f));
    float sinT2H = sqrt(max(1.0f - t2DotH * t2DotH, 0.0f));
    float kkPower = mix(36.0f, 11.0f, clampedRough);
    float kajiyaRibbon = 0.68f * pow(sinT1H, kkPower) + 0.32f * pow(sinT2H, kkPower * 0.75f);

    float weaveOcclusion = 1.0f + twillRidge * (0.035f + 0.045f * clampedRough) + slubAmount;
    float diffuseTerm = mix(0.87f, 1.10f, nDotL * 0.72f + 0.28f);

    // Iridescent-subtle silk/worsted highlight tint preserving dark-navy & charcoal fidelity
    float3 ribbonTint = mix(min(baseAlbedo * 1.35f + float3(0.45f), float3(1.0f)), float3(1.0f, 0.99f, 0.96f), 0.45f);
    float anisoStrength = clamp(
        (wardSpec * 0.085f + kajiyaRibbon * 0.22f) * (0.20f + 0.85f * clampedSheen) * (0.35f + 0.65f * nDotL),
        0.0f,
        0.48f
    );

    float3 shaded = baseAlbedo * (weaveOcclusion * diffuseTerm) + ribbonTint * anisoStrength;
    shaded = clamp(shaded, 0.0f, 1.0f);

    return half4(half3(shaded * alpha), currentColor.a);
}
