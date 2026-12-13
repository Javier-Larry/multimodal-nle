import Metal
import TimelineCore

struct ShaderFunctions {
    let vertex: MTLFunction
    let fragment: MTLFunction
    let transition: MTLFunction
}

enum MetalShaderLibrary {
    static func makeFunctions(
        device: MTLDevice
    ) throws -> ShaderFunctions {
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: metalShaderSource, options: nil)
        } catch {
            throw MetalRenderError.shaderCompilationFailed
        }
        guard
            let vertex = library.makeFunction(name: "vertex_main"),
            let fragment = library.makeFunction(name: "fragment_main"),
            let transition = library.makeFunction(name: "transition_fragment_main")
        else {
            throw MetalRenderError.shaderCompilationFailed
        }
        return ShaderFunctions(
            vertex: vertex,
            fragment: fragment,
            transition: transition
        )
    }

    static func configureBlend(
        _ attachment: MTLRenderPipelineColorAttachmentDescriptor,
        mode: ClipBlendMode
    ) {
        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        switch mode {
        case .normal:
            attachment.sourceRGBBlendFactor = .sourceAlpha
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        case .add:
            attachment.sourceRGBBlendFactor = .sourceAlpha
            attachment.destinationRGBBlendFactor = .one
        case .multiply:
            attachment.sourceRGBBlendFactor = .destinationColor
            attachment.destinationRGBBlendFactor = .zero
        case .screen:
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceColor
        }
    }
}

private let metalShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Quad {
        float2 corner0;
        float2 corner1;
        float2 corner2;
        float2 corner3;
        float2 uv0;
        float2 uv1;
        float2 uv2;
        float2 uv3;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut vertex_main(
        uint vertexID [[vertex_id]],
        constant Quad &quad [[buffer(0)]]
    ) {
        float2 uv[4] = { quad.uv0, quad.uv1, quad.uv2, quad.uv3 };
        float2 corners[4] = {
            quad.corner0,
            quad.corner1,
            quad.corner2,
            quad.corner3
        };
        VertexOut out;
        out.position = float4(corners[vertexID], 0.0, 1.0);
        out.uv = uv[vertexID];
        return out;
    }

    struct FragmentUniforms {
        float opacity;
        float wipeProgress;
        int hasWipe;
        float hasMask;
    };

    struct ColorUniforms {
        float exposure;
        float contrast;
        float saturation;
        float temperature;
        float tint;
        float lutStrength;
        float hasLUT;
        float reserved;
        float keyRed;
        float keyGreen;
        float keyBlue;
        float keyTolerance;
        float keySoftness;
        float keySpill;
        float hasKey;
        float keyReserved;
        float4 lift;
        float4 gamma;
        float4 gain;
    };

    // Cb/Cr isolates hue from brightness, so a shadowed green screen still
    // keys like a lit one.
    float2 chroma_plane(float3 color) {
        float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
        return float2(color.b - luma, color.r - luma);
    }

    // Returns RGB with the key matte folded into alpha and spill suppressed.
    float4 apply_chroma_key(float4 color, ColorUniforms uniforms) {
        if (uniforms.hasKey < 0.5) {
            return color;
        }
        float2 key = chroma_plane(
            float3(uniforms.keyRed, uniforms.keyGreen, uniforms.keyBlue)
        );
        float distance = length(chroma_plane(color.rgb) - key);
        float upper = uniforms.keyTolerance + max(uniforms.keySoftness, 0.001);
        float alpha = smoothstep(uniforms.keyTolerance, upper, distance);
        float spill = uniforms.keySpill * (1.0 - alpha);
        if (spill > 0.0) {
            if (uniforms.keyGreen >= uniforms.keyRed
                && uniforms.keyGreen >= uniforms.keyBlue) {
                float limit = max(color.r, color.b);
                color.g = mix(color.g, min(color.g, limit), spill);
            } else if (uniforms.keyBlue >= uniforms.keyRed) {
                float limit = max(color.r, color.g);
                color.b = mix(color.b, min(color.b, limit), spill);
            } else {
                float limit = max(color.g, color.b);
                color.r = mix(color.r, min(color.r, limit), spill);
            }
        }
        color.a *= alpha;
        return color;
    }

    // A mask is a single-channel coverage map in clip (source uv) space.
    float mask_alpha(
        texture2d<float> mask,
        sampler samp,
        float2 uv,
        float hasMask
    ) {
        if (hasMask < 0.5) {
            return 1.0;
        }
        return mask.sample(samp, uv).r;
    }

    float3 applied_lut(
        texture3d<float> lut,
        sampler samp,
        float3 color,
        ColorUniforms uniforms
    ) {
        if (uniforms.hasLUT < 0.5) {
            return color;
        }
        float3 graded = lut.sample(samp, clamp(color, 0.0, 1.0)).rgb;
        return mix(color, graded, uniforms.lutStrength);
    }

    float3 graded_color(
        texture3d<float> lut,
        sampler samp,
        float3 color,
        ColorUniforms uniforms
    ) {
        float3 c = color;
        c *= exp2(uniforms.exposure);
        c = (c - 0.5) * (1.0 + uniforms.contrast) + 0.5;
        float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
        c = mix(float3(luma), c, uniforms.saturation);
        c.r *= 1.0 + 0.25 * uniforms.temperature;
        c.b *= 1.0 - 0.25 * uniforms.temperature;
        c.g *= 1.0 - 0.25 * uniforms.tint;
        c += uniforms.lift.xyz;
        c = pow(max(c, 0.0), 1.0 / max(uniforms.gamma.xyz, 0.001));
        c *= uniforms.gain.xyz;
        c = clamp(c, 0.0, 1.0);
        return applied_lut(lut, samp, c, uniforms);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant FragmentUniforms &uniforms [[buffer(0)]],
        constant ColorUniforms &colorUniforms [[buffer(1)]],
        texture2d<float> tex [[texture(0)]],
        texture3d<float> lut [[texture(1)]],
        texture2d<float> mask [[texture(2)]],
        sampler samp [[sampler(0)]]
    ) {
        if (uniforms.hasWipe != 0 && in.uv.x < uniforms.wipeProgress) {
            discard_fragment();
        }
        float4 color = tex.sample(samp, in.uv);
        color = apply_chroma_key(color, colorUniforms);
        color.rgb = graded_color(
            lut,
            samp,
            color.rgb,
            colorUniforms
        );
        color.a *= uniforms.opacity;
        color.a *= mask_alpha(mask, samp, in.uv, uniforms.hasMask);
        return color;
    }

    struct TransitionUniforms {
        float progress;
        int kind;
        float2 fromScale;
        float2 fromOffset;
        float2 toScale;
        float2 toOffset;
        float hasFromMask;
        float hasToMask;
    };

    struct TransitionColorUniforms {
        ColorUniforms fromColor;
        ColorUniforms toColor;
    };

    float4 sample_clamped(
        texture2d<float> tex,
        sampler samp,
        float2 uv
    ) {
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
            return float4(0.0);
        }
        return tex.sample(samp, uv);
    }

    fragment float4 transition_fragment_main(
        VertexOut in [[stage_in]],
        constant TransitionUniforms &uniforms [[buffer(0)]],
        constant TransitionColorUniforms &colorUniforms [[buffer(1)]],
        texture2d<float> fromTex [[texture(0)]],
        texture2d<float> toTex [[texture(1)]],
        texture3d<float> fromLut [[texture(2)]],
        texture3d<float> toLut [[texture(3)]],
        texture2d<float> fromMask [[texture(4)]],
        texture2d<float> toMask [[texture(5)]],
        sampler samp [[sampler(0)]]
    ) {
        float2 fromUV = (in.uv - uniforms.fromOffset) / uniforms.fromScale;
        float2 toUV = (in.uv - uniforms.toOffset) / uniforms.toScale;
        float4 fromColor = sample_clamped(fromTex, samp, fromUV);
        float4 toColor = sample_clamped(toTex, samp, toUV);
        fromColor = apply_chroma_key(fromColor, colorUniforms.fromColor);
        toColor = apply_chroma_key(toColor, colorUniforms.toColor);
        fromColor.a *= mask_alpha(
            fromMask,
            samp,
            fromUV,
            uniforms.hasFromMask
        );
        toColor.a *= mask_alpha(
            toMask,
            samp,
            toUV,
            uniforms.hasToMask
        );
        fromColor.rgb = graded_color(
            fromLut,
            samp,
            fromColor.rgb,
            colorUniforms.fromColor
        );
        toColor.rgb = graded_color(
            toLut,
            samp,
            toColor.rgb,
            colorUniforms.toColor
        );

        if (uniforms.kind == 1) {
            float edge = smoothstep(
                uniforms.progress - 0.02,
                uniforms.progress + 0.02,
                in.uv.x
            );
            return mix(toColor, fromColor, edge);
        }
        if (uniforms.kind == 2) {
            float2 slideUV = toUV - float2(1.0 - uniforms.progress, 0.0);
            float4 sliding = sample_clamped(toTex, samp, slideUV);
            return mix(fromColor, sliding, sliding.a);
        }
        return mix(fromColor, toColor, uniforms.progress);
    }
    """
