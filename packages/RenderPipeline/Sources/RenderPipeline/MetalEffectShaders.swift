import Foundation

/// Compute kernels for frame effects. Every kernel reads a 32BGRA texture and
/// writes a 32BGRA texture; `EffectParams` mirrors the Swift struct of the same
/// layout (8 floats = 32 bytes).
let metalEffectShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct EffectParams {
        float a;
        float b;
        float c;
        float d;
        float e;
        float f;
        float g;
        float h;
    };

    constexpr sampler fxSampler(address::clamp_to_edge, filter::linear);

    float3 fx_luma(float3 c) {
        return float3(dot(c, float3(0.2126, 0.7152, 0.0722)));
    }

    float fx_hash(float2 p, float seed) {
        return fract(sin(dot(p + float2(seed, seed * 0.37), float2(12.9898, 78.233))) * 43758.5453);
    }

    float2 fx_uv(uint2 gid, texture2d<float, access::write> dst) {
        return (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    }

    kernel void fx_copy(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        dst.write(src.sample(fxSampler, fx_uv(gid, dst)), gid);
    }

    // Separable Gaussian. a = radius, b = sigma, c/d = pixel step direction.
    kernel void fx_blur(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float radius = p.a;
        float sigma = max(p.b, 0.001);
        int r = int(ceil(radius));
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 origin = float2(gid) + 0.5;
        float4 sum = float4(0.0);
        float weightSum = 0.0;
        for (int i = -r; i <= r; i++) {
            float fi = float(i);
            if (abs(fi) > radius + 0.5) { continue; }
            float weight = exp(-0.5 * fi * fi / (sigma * sigma));
            float2 at = origin + float2(p.c, p.d) * fi;
            sum += src.sample(fxSampler, at / size) * weight;
            weightSum += weight;
        }
        dst.write(sum / max(weightSum, 0.0001), gid);
    }

    kernel void fx_sharpen(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 uv = fx_uv(gid, dst);
        float2 px = 1.0 / size;
        float4 center = src.sample(fxSampler, uv);
        float3 neighbors = src.sample(fxSampler, uv + float2(px.x, 0.0)).rgb
            + src.sample(fxSampler, uv - float2(px.x, 0.0)).rgb
            + src.sample(fxSampler, uv + float2(0.0, px.y)).rgb
            + src.sample(fxSampler, uv - float2(0.0, px.y)).rgb;
        float3 blurred = neighbors * 0.25;
        float3 sharpened = center.rgb + (center.rgb - blurred) * p.a;
        dst.write(float4(saturate(sharpened), center.a), gid);
    }

    // Screen-blends a blurred copy back over the source for a soft bloom.
    kernel void fx_glow(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::sample> blurred [[texture(2)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float2 uv = fx_uv(gid, dst);
        float4 base = src.sample(fxSampler, uv);
        float3 bloom = saturate(blurred.sample(fxSampler, uv).rgb * p.a);
        float3 result = 1.0 - (1.0 - base.rgb) * (1.0 - bloom);
        dst.write(float4(result, base.a), gid);
    }

    kernel void fx_vignette(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 uv = fx_uv(gid, dst);
        float aspect = size.x / max(size.y, 1.0);
        float2 centered = (uv - 0.5) * float2(aspect, 1.0);
        float dist = length(centered) / length(float2(aspect, 1.0) * 0.5);
        float falloff = smoothstep(0.35, 1.0, dist);
        float factor = 1.0 - p.a * falloff;
        float4 color = src.sample(fxSampler, uv);
        dst.write(float4(color.rgb * factor, color.a), gid);
    }

    kernel void fx_grain(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float4 color = src.sample(fxSampler, fx_uv(gid, dst));
        float noise = fx_hash(float2(gid), p.b) - 0.5;
        float3 result = saturate(color.rgb + noise * p.a);
        dst.write(float4(result, color.a), gid);
    }

    kernel void fx_pixelate(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        uint block = max(uint(p.a), 1u);
        uint2 blockOrigin = (gid / block) * block;
        float2 size = float2(dst.get_width(), dst.get_height());
        // Sample at the centre of a texel; sampling exactly on an integer
        // texel boundary would blend two neighboring blocks.
        float2 center = float2(blockOrigin) + float2(block) * 0.5 + 0.5;
        dst.write(src.sample(fxSampler, center / size), gid);
    }

    // Rotated dot screen. a = cell size, b = angle in radians, c = scale.
    kernel void fx_halftone(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float cell = max(p.a, 2.0);
        float angle = p.b;
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 origin = float2(gid) + 0.5 - size * 0.5;
        float cs = cos(angle);
        float sn = sin(angle);
        float2 rotated = float2(origin.x * cs + origin.y * sn,
                                -origin.x * sn + origin.y * cs);
        float2 cellCenter = (floor(rotated / cell) + 0.5) * cell;
        float2 sourceOffset = float2(cellCenter.x * cs - cellCenter.y * sn,
                                     cellCenter.x * sn + cellCenter.y * cs);
        float2 sourceUv = (origin + sourceOffset + size * 0.5) / size;
        float4 sampled = src.sample(fxSampler, clamp(sourceUv, 0.0, 1.0));
        float luma = dot(sampled.rgb, float3(0.2126, 0.7152, 0.0722));
        float radius = sqrt(saturate(luma)) * cell * 0.72;
        float distance = length(rotated - cellCenter);
        float inside = 1.0 - smoothstep(radius - 0.8, radius + 0.8, distance);
        float3 ink = sampled.rgb * inside;
        dst.write(float4(ink, sampled.a), gid);
    }

    // Sobel edge magnitude blended over the source. a = strength.
    kernel void fx_edge(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 uv = fx_uv(gid, dst);
        float2 px = 1.0 / size;
        float tl = dot(src.sample(fxSampler, uv + float2(-px.x, -px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float tc = dot(src.sample(fxSampler, uv + float2(0.0, -px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float tr = dot(src.sample(fxSampler, uv + float2(px.x, -px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float ml = dot(src.sample(fxSampler, uv + float2(-px.x, 0.0)).rgb, float3(0.2126, 0.7152, 0.0722));
        float mr = dot(src.sample(fxSampler, uv + float2(px.x, 0.0)).rgb, float3(0.2126, 0.7152, 0.0722));
        float bl = dot(src.sample(fxSampler, uv + float2(-px.x, px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float bc = dot(src.sample(fxSampler, uv + float2(0.0, px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float br = dot(src.sample(fxSampler, uv + float2(px.x, px.y)).rgb, float3(0.2126, 0.7152, 0.0722));
        float gx = -tl - 2.0 * ml - bl + tr + 2.0 * mr + br;
        float gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;
        float edge = saturate(sqrt(gx * gx + gy * gy) * 1.5);
        float4 base = src.sample(fxSampler, uv);
        float3 result = mix(base.rgb, float3(edge), p.a);
        dst.write(float4(result, base.a), gid);
    }

    // Samples red outward and blue inward from the frame center. a = pixels.
    kernel void fx_chromatic(
        texture2d<float, access::sample> src [[texture(0)]],
        texture2d<float, access::write> dst [[texture(1)]],
        constant EffectParams &p [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }
        float2 size = float2(dst.get_width(), dst.get_height());
        float2 uv = fx_uv(gid, dst);
        float2 delta = (uv - 0.5) * 2.0;
        float distance = length(delta);
        float2 direction = distance > 0.0001 ? delta / distance : float2(0.0);
        float2 shift = direction * p.a / size;
        float red = src.sample(fxSampler, clamp(uv + shift, 0.0, 1.0)).r;
        float green = src.sample(fxSampler, uv).g;
        float blue = src.sample(fxSampler, clamp(uv - shift, 0.0, 1.0)).b;
        float alpha = src.sample(fxSampler, uv).a;
        dst.write(float4(red, green, blue, alpha), gid);
    }
    """
