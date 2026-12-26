// swiftlint:disable file_length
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
        float4 secondaryLift;
        float4 secondaryGamma;
        float4 secondaryGain;
        float4 qualifierA;
        float4 qualifierB;
        float4 secondaryParams;
        float4 secondaryParams2;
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

    float3 graded_params(
        float3 color,
        float exposure,
        float contrast,
        float saturation,
        float temperature,
        float tint,
        float3 lift,
        float3 gamma,
        float3 gain
    ) {
        float3 c = color;
        c *= exp2(exposure);
        c = (c - 0.5) * (1.0 + contrast) + 0.5;
        float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
        c = mix(float3(luma), c, saturation);
        c.r *= 1.0 + 0.25 * temperature;
        c.b *= 1.0 - 0.25 * temperature;
        c.g *= 1.0 - 0.25 * tint;
        c += lift;
        c = pow(max(c, 0.0), 1.0 / max(gamma, 0.001));
        c *= gain;
        return clamp(c, 0.0, 1.0);
    }

    float3 graded_color(
        texture3d<float> lut,
        sampler samp,
        float3 color,
        ColorUniforms uniforms
    ) {
        float3 c = graded_params(
            color,
            uniforms.exposure,
            uniforms.contrast,
            uniforms.saturation,
            uniforms.temperature,
            uniforms.tint,
            uniforms.lift.xyz,
            uniforms.gamma.xyz,
            uniforms.gain.xyz
        );
        return applied_lut(lut, samp, c, uniforms);
    }

    float3 rgb_to_hsl(float3 color) {
        float maxc = max(color.r, max(color.g, color.b));
        float minc = min(color.r, min(color.g, color.b));
        float lightness = (maxc + minc) * 0.5;
        float hue = 0.0;
        float saturation = 0.0;
        float delta = maxc - minc;
        if (delta > 0.00001) {
            saturation = lightness > 0.5
                ? delta / max(2.0 - maxc - minc, 0.0001)
                : delta / max(maxc + minc, 0.0001);
            if (maxc == color.r) {
                hue = (color.g - color.b) / delta + (color.g < color.b ? 6.0 : 0.0);
            } else if (maxc == color.g) {
                hue = (color.b - color.r) / delta + 2.0;
            } else {
                hue = (color.r - color.g) / delta + 4.0;
            }
            hue /= 6.0;
        }
        return float3(hue, saturation, lightness);
    }

    float qualifier_range(float value, float low, float high, float softness) {
        float feather = max(softness, 0.0005);
        float lower = low <= 0.0001
            ? 1.0
            : smoothstep(low - feather, low + feather, value);
        float upper = high >= 0.9999
            ? 1.0
            : 1.0 - smoothstep(high - feather, high + feather, value);
        return clamp(lower * upper, 0.0, 1.0);
    }

    float qualifier_mask(float3 source, ColorUniforms uniforms) {
        float3 hsl = rgb_to_hsl(clamp(source, 0.0, 1.0));
        float hueCenter = uniforms.qualifierA.x;
        float hueWidth = uniforms.qualifierA.y;
        float feather = max(uniforms.qualifierA.z, 0.0005);
        float diff = abs(hsl.x - hueCenter);
        diff = min(diff, 1.0 - diff);
        float hueMask = hueWidth >= 0.4999
            ? 1.0
            : 1.0 - smoothstep(hueWidth, hueWidth + feather, diff);
        float satMask = qualifier_range(
            hsl.y,
            uniforms.qualifierB.x,
            uniforms.qualifierB.y,
            uniforms.qualifierA.z
        );
        float lumMask = qualifier_range(
            hsl.z,
            uniforms.qualifierB.z,
            uniforms.qualifierB.w,
            uniforms.qualifierA.z
        );
        return clamp(hueMask * satMask * lumMask, 0.0, 1.0);
    }

    // The qualifier measures the pre-grade colour, then mixes a second grade
    // only inside the qualified region (or outside it when inverted).
    float3 apply_secondary_grade(
        float3 graded,
        float3 source,
        ColorUniforms uniforms
    ) {
        if (uniforms.qualifierA.w < 0.5) {
            return graded;
        }
        float mask = qualifier_mask(source, uniforms);
        if (uniforms.secondaryParams2.y > 0.5) {
            mask = 1.0 - mask;
        }
        float3 corrected = graded_params(
            graded,
            uniforms.secondaryParams.x,
            uniforms.secondaryParams.y,
            uniforms.secondaryParams.z,
            uniforms.secondaryParams.w,
            uniforms.secondaryParams2.x,
            uniforms.secondaryLift.xyz,
            uniforms.secondaryGamma.xyz,
            uniforms.secondaryGain.xyz
        );
        return mix(graded, corrected, mask);
    }

    // Curves are a 256x1 table: R/G/B tables are baked per channel in L1
    // order (master then per-channel) so the shader does three lookups.
    float3 apply_curve(
        texture2d<float> curve,
        sampler samp,
        float3 color,
        ColorUniforms uniforms
    ) {
        if (uniforms.reserved < 0.5) {
            return color;
        }
        float width = float(curve.get_width());
        float3 clamped = clamp(color, 0.0, 1.0);
        float redX = (clamped.r * (width - 1.0) + 0.5) / width;
        float greenX = (clamped.g * (width - 1.0) + 0.5) / width;
        float blueX = (clamped.b * (width - 1.0) + 0.5) / width;
        float redOut = curve.sample(samp, float2(redX, 0.5)).r;
        float greenOut = curve.sample(samp, float2(greenX, 0.5)).g;
        float blueOut = curve.sample(samp, float2(blueX, 0.5)).b;
        return float3(redOut, greenOut, blueOut);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant FragmentUniforms &uniforms [[buffer(0)]],
        constant ColorUniforms &colorUniforms [[buffer(1)]],
        texture2d<float> tex [[texture(0)]],
        texture3d<float> lut [[texture(1)]],
        texture2d<float> mask [[texture(2)]],
        texture2d<float> curve [[texture(3)]],
        sampler samp [[sampler(0)]]
    ) {
        if (uniforms.hasWipe != 0 && in.uv.x < uniforms.wipeProgress) {
            discard_fragment();
        }
        float4 color = tex.sample(samp, in.uv);
        color = apply_chroma_key(color, colorUniforms);
        float3 qualifierSource = color.rgb;
        color.rgb = graded_color(
            lut,
            samp,
            color.rgb,
            colorUniforms
        );
        color.rgb = apply_secondary_grade(
            color.rgb,
            qualifierSource,
            colorUniforms
        );
        color.rgb = apply_curve(curve, samp, color.rgb, colorUniforms);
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
        texture2d<float> fromCurve [[texture(6)]],
        texture2d<float> toCurve [[texture(7)]],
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
        float3 fromQualifierSource = fromColor.rgb;
        float3 toQualifierSource = toColor.rgb;
        fromColor.rgb = graded_color(
            fromLut,
            samp,
            fromColor.rgb,
            colorUniforms.fromColor
        );
        fromColor.rgb = apply_secondary_grade(
            fromColor.rgb,
            fromQualifierSource,
            colorUniforms.fromColor
        );
        toColor.rgb = graded_color(
            toLut,
            samp,
            toColor.rgb,
            colorUniforms.toColor
        );
        toColor.rgb = apply_secondary_grade(
            toColor.rgb,
            toQualifierSource,
            colorUniforms.toColor
        );
        fromColor.rgb = apply_curve(
            fromCurve,
            samp,
            fromColor.rgb,
            colorUniforms.fromColor
        );
        toColor.rgb = apply_curve(
            toCurve,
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

// swiftlint:enable file_length
