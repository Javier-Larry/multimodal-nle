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
            library = try device.makeLibrary(source: source, options: nil)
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

    private static let source = """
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
    };

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant FragmentUniforms &uniforms [[buffer(0)]],
        texture2d<float> tex [[texture(0)]],
        sampler samp [[sampler(0)]]
    ) {
        if (uniforms.hasWipe != 0 && in.uv.x < uniforms.wipeProgress) {
            discard_fragment();
        }
        float4 color = tex.sample(samp, in.uv);
        color.a *= uniforms.opacity;
        return color;
    }

    struct TransitionUniforms {
        float progress;
        int kind;
        float2 fromScale;
        float2 fromOffset;
        float2 toScale;
        float2 toOffset;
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
        texture2d<float> fromTex [[texture(0)]],
        texture2d<float> toTex [[texture(1)]],
        sampler samp [[sampler(0)]]
    ) {
        float2 fromUV = (in.uv - uniforms.fromOffset) / uniforms.fromScale;
        float2 toUV = (in.uv - uniforms.toOffset) / uniforms.toScale;
        float4 fromColor = sample_clamped(fromTex, samp, fromUV);
        float4 toColor = sample_clamped(toTex, samp, toUV);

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
}
