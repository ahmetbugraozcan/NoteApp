#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float2 viewportSize;
    float time;
    float brushTextureMix;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

struct BrushPoint {
    float2 position;
    float normalizedForce;
    float azimuthAngle;
    float altitudeAngle;
    uint phase;
    uint padding0;
    uint padding1;
};

struct Particle {
    float2 position;
    float2 velocity;
    float lifetime;
    float seed;
};

struct PointOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float normalizedForce;
};

vertex VertexOut canvasVertexMain(uint vertexID [[vertex_id]],
                                  constant FrameUniforms& frame [[buffer(0)]]) {
    constexpr float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };

    constexpr float2 uvs[3] = {
        float2(0.0, 0.0),
        float2(2.0, 0.0),
        float2(0.0, 2.0)
    };

    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.uv = uvs[vertexID];
    return out;
}

fragment half4 canvasFragmentMain(VertexOut in [[stage_in]],
                                  constant FrameUniforms& frame [[buffer(0)]]) {
    (void)frame;
    float2 uv = in.uv * 0.5;
    float centerGlow = max(0.0, 1.0 - distance(uv, float2(0.5, 0.45)) * 1.9);
    float3 base = mix(float3(0.11, 0.14, 0.19), float3(0.17, 0.24, 0.35), uv.y);
    base += 0.05 * centerGlow * float3(0.35, 0.4, 0.45);
    return half4(half3(base), 1.0h);
}

vertex PointOut pencilPointVertexMain(uint vertexID [[vertex_id]],
                                      constant FrameUniforms& frame [[buffer(0)]],
                                      const device BrushPoint* points [[buffer(1)]]) {
    (void)frame;
    BrushPoint p = points[vertexID];
    float size = clamp(4.0 + p.normalizedForce * 22.0, 4.0, 28.0);

    PointOut out;
    out.position = float4(p.position, 0.0, 1.0);
    out.pointSize = size;
    out.normalizedForce = p.normalizedForce;
    return out;
}

fragment half4 pencilPointFragmentMain(PointOut in [[stage_in]],
                                       float2 pointCoord [[point_coord]]) {
    float2 centered = pointCoord * 2.0 - 1.0;
    float radial = length(centered);
    float alpha = smoothstep(1.0, 0.2, radial);
    float3 color = mix(float3(1.0, 0.75, 0.2), float3(1.0, 0.95, 0.6), in.normalizedForce);
    return half4(half3(color), half(alpha));
}

// Placeholder fragment for charcoal/watercolor-like textured brushes.
fragment half4 texturedBrushFragment(VertexOut in [[stage_in]],
                                     texture2d<float> brushTexture [[texture(0)]],
                                     texture2d<float> paperTexture [[texture(1)]],
                                     sampler brushSampler [[sampler(0)]]) {
    float4 brush = brushTexture.sample(brushSampler, in.uv);
    float4 paper = paperTexture.sample(brushSampler, in.uv);
    float3 blended = mix(brush.rgb, brush.rgb * paper.rgb, 0.35);
    return half4(half3(blended), half(brush.a));
}

// Placeholder compute kernel for future particle-based pigment simulation.
kernel void integrateBrushParticles(device Particle* particles [[buffer(0)]],
                                    uint id [[thread_position_in_grid]]) {
    Particle p = particles[id];
    if (p.lifetime <= 0.0) {
        particles[id] = p;
        return;
    }

    p.position += p.velocity;
    p.lifetime -= 0.016;
    particles[id] = p;
}
