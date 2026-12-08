#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - CIE 1976 L*a*b* (D65) & Full Sharma-Wu-Dalal (2005) CIEDE2000

static inline float patinaSrgbToLinear(float c) {
    float v = clamp(c, 0.0f, 1.0f);
    if (v <= 0.04045f) {
        return v / 12.92f;
    }
    return pow(max((v + 0.055f) / 1.055f, 0.0f), 2.4f);
}

static inline float patinaLabPivot(float t) {
    const float epsilon = 216.0f / 24389.0f; // 0.0088564517f
    const float kappa = 24389.0f / 27.0f;    // 903.2962963f
    if (t > epsilon) {
        return pow(max(t, 0.0f), 1.0f / 3.0f);
    }
    return (kappa * t + 16.0f) / 116.0f;
}

static inline float3 patinaSrgbToLabD65(float3 srgb) {
    float r = patinaSrgbToLinear(srgb.x);
    float g = patinaSrgbToLinear(srgb.y);
    float b = patinaSrgbToLinear(srgb.z);

    // Linear sRGB -> CIE XYZ (D65 reference white: Xn=0.95047, Yn=1.00000, Zn=1.08883)
    float x = (0.4124564f * r + 0.3575761f * g + 0.1804375f * b) / 0.95047f;
    float y = (0.2126729f * r + 0.7151522f * g + 0.0721750f * b) / 1.00000f;
    float z = (0.0193339f * r + 0.1191920f * g + 0.9503041f * b) / 1.08883f;

    float fx = patinaLabPivot(x);
    float fy = patinaLabPivot(y);
    float fz = patinaLabPivot(z);

    float L = 116.0f * fy - 16.0f;
    float a = 500.0f * (fx - fy);
    float bStar = 200.0f * (fy - fz);
    return float3(L, a, bStar);
}

static inline float patinaSafeHueDeg(float bVal, float aPrime) {
    if (abs(bVal) < 1e-6f && abs(aPrime) < 1e-6f) {
        return 0.0f;
    }
    float deg = atan2(bVal, aPrime) * (180.0f / 3.14159265f);
    return (deg < 0.0f) ? (deg + 360.0f) : deg;
}

/// Exact perceptual CIEDE2000 color difference (kL = kC = kH = 1) with full G chroma compression,
/// 4-harmonic hue-angle T weighting, and blue-region RT chroma-hue rotation term.
static inline float patinaComputeDeltaE2000(float3 lab1, float3 lab2) {
    const float deg2rad = 3.14159265f / 180.0f;

    float L1 = lab1.x, a1 = lab1.y, b1 = lab1.z;
    float L2 = lab2.x, a2 = lab2.y, b2 = lab2.z;

    float c1Ab = sqrt(a1 * a1 + b1 * b1);
    float c2Ab = sqrt(a2 * a2 + b2 * b2);
    float cBarAb = 0.5f * (c1Ab + c2Ab);

    // Overflow-immune ratio (cBar / 25)^7 identical to cBar^7 / (cBar^7 + 25^7)
    float cBarRatio7 = pow(max(cBarAb / 25.0f, 0.0f), 7.0f);
    float G = 0.5f * (1.0f - sqrt(cBarRatio7 / (cBarRatio7 + 1.0f)));

    float a1Prime = (1.0f + G) * a1;
    float a2Prime = (1.0f + G) * a2;

    float c1Prime = sqrt(a1Prime * a1Prime + b1 * b1);
    float c2Prime = sqrt(a2Prime * a2Prime + b2 * b2);

    float h1Prime = patinaSafeHueDeg(b1, a1Prime);
    float h2Prime = patinaSafeHueDeg(b2, a2Prime);

    float deltaLPrime = L2 - L1;
    float deltaCPrime = c2Prime - c1Prime;

    float cProd = c1Prime * c2Prime;
    float deltahPrime = 0.0f;
    if (cProd > 1e-8f) {
        float hDiff = h2Prime - h1Prime;
        if (abs(hDiff) <= 180.0f) {
            deltahPrime = hDiff;
        } else if (hDiff > 180.0f) {
            deltahPrime = hDiff - 360.0f;
        } else {
            deltahPrime = hDiff + 360.0f;
        }
    }

    float deltaHPrime = 2.0f * sqrt(max(cProd, 0.0f)) * sin(0.5f * deltahPrime * deg2rad);

    float lBarPrime = 0.5f * (L1 + L2);
    float cBarPrime = 0.5f * (c1Prime + c2Prime);

    float hBarPrime = h1Prime + h2Prime;
    if (cProd > 1e-8f) {
        if (abs(h1Prime - h2Prime) <= 180.0f) {
            hBarPrime = 0.5f * (h1Prime + h2Prime);
        } else if ((h1Prime + h2Prime) < 360.0f) {
            hBarPrime = 0.5f * (h1Prime + h2Prime + 360.0f);
        } else {
            hBarPrime = 0.5f * (h1Prime + h2Prime - 360.0f);
        }
    }

    float T = 1.0f
        - 0.17f * cos((hBarPrime - 30.0f) * deg2rad)
        + 0.24f * cos((2.0f * hBarPrime) * deg2rad)
        + 0.32f * cos((3.0f * hBarPrime + 6.0f) * deg2rad)
        - 0.20f * cos((4.0f * hBarPrime - 63.0f) * deg2rad);

    float hOffset = (hBarPrime - 275.0f) / 25.0f;
    float deltaThetaDeg = 30.0f * exp(-(hOffset * hOffset));

    float cPrimeRatio7 = pow(max(cBarPrime / 25.0f, 0.0f), 7.0f);
    float Rc = 2.0f * sqrt(cPrimeRatio7 / (cPrimeRatio7 + 1.0f));

    float lMinus50Sq = (lBarPrime - 50.0f) * (lBarPrime - 50.0f);
    float Sl = 1.0f + (0.015f * lMinus50Sq) / sqrt(20.0f + lMinus50Sq);
    float Sc = 1.0f + 0.045f * cBarPrime;
    float Sh = 1.0f + 0.015f * cBarPrime * T;

    float Rt = -sin(2.0f * deltaThetaDeg * deg2rad) * Rc;

    // Parametric weighting factors kL = kC = kH = 1.0
    float termL = deltaLPrime / Sl;
    float termC = deltaCPrime / Sc;
    float termH = deltaHPrime / Sh;

    float dE2 = termL * termL + termC * termC + termH * termH + Rt * termC * termH;
    return sqrt(max(dE2, 0.0f));
}

/// Museum archival thermal colormap:
/// Deep Obsidian (0 ΔE) -> Burnished Amber (7 ΔE) -> Warm Brass (15 ΔE) -> Bright Ivory Gold (24+ ΔE).
static inline float3 patinaArchivalThermalRamp(float deltaE) {
    const float3 deepObsidian    = float3(0.078f, 0.067f, 0.063f); // #141110
    const float3 burnishedAmber  = float3(0.494f, 0.247f, 0.094f); // #7E3F18
    const float3 warmBrass       = float3(0.796f, 0.592f, 0.243f); // #CB973E
    const float3 brightIvoryGold = float3(0.980f, 0.918f, 0.714f); // #FAEABA

    float t = clamp(deltaE / 24.0f, 0.0f, 1.0f);
    if (t < 0.30f) {
        float u = smoothstep(0.0f, 0.30f, t);
        return mix(deepObsidian, burnishedAmber, u);
    } else if (t < 0.65f) {
        float u = smoothstep(0.30f, 0.65f, t);
        return mix(burnishedAmber, warmBrass, u);
    } else {
        float u = smoothstep(0.65f, 1.0f, t);
        return mix(warmBrass, brightIvoryGold, u);
    }
}

// MARK: - SwiftUI Stitchable CIELAB ΔE2000 Overlay Shader

[[ stitchable ]] half4 patinaDeltaE2000Overlay(
    float2 position,
    half4 currentColor,
    half4 refSummaryColor,
    float intensity
) {
    if (currentColor.a <= 0.0001h) {
        return currentColor;
    }

    float alpha = float(currentColor.a);
    float3 curRgb = clamp(float3(currentColor.rgb) / max(alpha, 1e-4f), 0.0f, 1.0f);

    float refAlpha = max(float(refSummaryColor.a), 1e-4f);
    float3 refRgb = clamp(float3(refSummaryColor.rgb) / refAlpha, 0.0f, 1.0f);

    float3 labRef = patinaSrgbToLabD65(refRgb);
    float3 labCur = patinaSrgbToLabD65(curRgb);
    float deltaE = patinaComputeDeltaE2000(labRef, labCur);

    // Subtle archival contour isolines every 4.0 ΔE00 units for museum inspection clarity
    float contourPhase = fract(deltaE * 0.25f);
    float contourLine = smoothstep(0.94f, 0.99f, contourPhase) * 0.08f;
    float3 thermal = clamp(patinaArchivalThermalRamp(deltaE) + float3(contourLine), 0.0f, 1.0f);

    // Preserve underlying garment luminance relief slightly so seams & grain remain legible
    float luma = dot(curRgb, float3(0.2126f, 0.7152f, 0.0722f));
    float3 reliefThermal = clamp(thermal * mix(0.84f, 1.14f, luma), 0.0f, 1.0f);

    float blendWeight = clamp(intensity, 0.0f, 1.0f);
    float3 outRgb = mix(curRgb, reliefThermal, blendWeight);
    return half4(half3(outRgb * alpha), currentColor.a);
}

// MARK: - Paired Metal Compute Kernel for Pixel-Pair Aligned Photo A vs Photo B ΔE2000

struct PatinaAlignmentUniforms {
    float homographyDx;
    float homographyDy;
    float homographyRotationRad;
    float blendIntensity;
};

kernel void computePatinaDeltaE2000Heatmap(
    texture2d<float, access::read> baselineTex [[texture(0)]],
    texture2d<float, access::sample> patinaTex [[texture(1)]],
    texture2d<float, access::write> heatmapOut [[texture(2)]],
    constant PatinaAlignmentUniforms &uniforms [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint width = heatmapOut.get_width();
    uint height = heatmapOut.get_height();
    if (gid.x >= width || gid.y >= height) {
        return;
    }

    float4 baseSample = baselineTex.read(gid);
    float2 uv = (float2(float(gid.x) + 0.5f, float(gid.y) + 0.5f)) / float2(float(width), float(height));

    // Apply inverse homography (rotation around center + normalized translation)
    float2 centered = uv - float2(0.5f, 0.5f);
    float cosR = cos(-uniforms.homographyRotationRad);
    float sinR = sin(-uniforms.homographyRotationRad);
    float2 rotated = float2(centered.x * cosR - centered.y * sinR,
                            centered.x * sinR + centered.y * cosR);
    float2 warpedUv = clamp(
        rotated + float2(0.5f, 0.5f) - float2(uniforms.homographyDx, uniforms.homographyDy),
        float2(0.0f),
        float2(1.0f)
    );

    constexpr sampler bilinearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float4 patSample = patinaTex.sample(bilinearSampler, warpedUv);

    float3 baseRgb = clamp(baseSample.rgb, 0.0f, 1.0f);
    float3 patRgb = clamp(patSample.rgb, 0.0f, 1.0f);

    float3 labA = patinaSrgbToLabD65(baseRgb);
    float3 labB = patinaSrgbToLabD65(patRgb);
    float deltaE = patinaComputeDeltaE2000(labA, labB);

    float luma = dot(patRgb, float3(0.2126f, 0.7152f, 0.0722f));
    float3 thermal = clamp(patinaArchivalThermalRamp(deltaE) * mix(0.85f, 1.13f, luma), 0.0f, 1.0f);
    float3 mixed = mix(patRgb, thermal, clamp(uniforms.blendIntensity, 0.0f, 1.0f));
    float outAlpha = max(baseSample.a, patSample.a);

    heatmapOut.write(float4(mixed, outAlpha), gid);
}
