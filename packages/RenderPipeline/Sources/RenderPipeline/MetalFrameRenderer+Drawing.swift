import CoreVideo
import Metal
import TimelineCore

extension MetalFrameRenderer {
    func drawVideo(
        _ layer: MetalFrameLayer,
        encoder: MTLRenderCommandEncoder,
        renderSize: CGSize,
        retainedTextures: inout [CVMetalTexture]
    ) {
        guard
            let source = sourceTexture(
                for: layer,
                retainedTextures: &retainedTextures
            ),
            let pipeline = pipelines[layer.blendMode]
        else {
            return
        }
        var state = Self.videoState(
            layer: layer,
            sourceSize: source.size,
            renderSize: renderSize
        )
        encodeVideo(
            layer: layer,
            pipeline: pipeline,
            source: source.texture,
            state: &state,
            encoder: encoder
        )
    }

    private struct VideoDrawState {
        var quad: QuadUniforms
        var uniforms: FragmentUniforms
        var colorUniforms: ColorUniforms
    }

    private func encodeVideo(
        layer: MetalFrameLayer,
        pipeline: MTLRenderPipelineState,
        source: MTLTexture,
        state: inout VideoDrawState,
        encoder: MTLRenderCommandEncoder
    ) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(
            &state.quad,
            length: MemoryLayout<QuadUniforms>.stride,
            index: 0
        )
        encoder.setFragmentBytes(
            &state.uniforms,
            length: MemoryLayout<FragmentUniforms>.stride,
            index: 0
        )
        encoder.setFragmentBytes(
            &state.colorUniforms,
            length: MemoryLayout<ColorUniforms>.stride,
            index: 1
        )
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentTexture(
            layer.lut.flatMap { lutTexture(for: $0) },
            index: 1
        )
        encoder.setFragmentTexture(
            layer.mask.flatMap { maskTexture(for: $0) },
            index: 2
        )
        encoder.setFragmentTexture(
            layer.color.curves.flatMap { curveTexture(for: $0) },
            index: 3
        )
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(
            type: .triangleStrip,
            vertexStart: 0,
            vertexCount: 4
        )
    }

    private static func videoState(
        layer: MetalFrameLayer,
        sourceSize: CGSize,
        renderSize: CGSize
    ) -> VideoDrawState {
        VideoDrawState(
            quad: quad(
                transform: layer.transform,
                sourceSize: sourceSize,
                preferredTransform: layer.preferredTransform,
                renderSize: renderSize
            ),
            uniforms: FragmentUniforms(
                opacity: min(max(layer.opacity, 0), 1),
                wipeProgress: 0,
                hasWipe: 0,
                hasMask: layer.mask == nil ? 0 : 1
            ),
            colorUniforms: ColorUniforms(
                color: layer.color,
                lut: layer.lut,
                strength: layer.lutStrength,
                chromaKey: layer.chromaKey,
                secondary: layer.secondary
            )
        )
    }

    private func sourceTexture(
        for layer: MetalFrameLayer,
        retainedTextures: inout [CVMetalTexture]
    ) -> (texture: MTLTexture, size: CGSize)? {
        if let buffer = layer.pixelBuffer {
            guard let made = makeTexture(from: buffer) else { return nil }
            retainedTextures.append(made.wrapper)
            return (
                made.metal,
                CGSize(
                    width: CVPixelBufferGetWidth(buffer),
                    height: CVPixelBufferGetHeight(buffer)
                )
            )
        }
        if let image = layer.stillImage {
            guard
                let texture = stillTexture(
                    for: layer.imageKey ?? "still-image",
                    image: image
                )
            else {
                return nil
            }
            return (
                texture,
                CGSize(width: image.width, height: image.height)
            )
        }
        return nil
    }

    func drawTransition(
        _ frame: MetalTransitionFrame,
        encoder: MTLRenderCommandEncoder,
        renderSize: CGSize,
        retainedTextures: inout [CVMetalTexture]
    ) {
        guard
            let fromTexture = transitionTexture(
                buffer: frame.fromBuffer,
                image: frame.fromStillImage,
                key: frame.fromImageKey,
                retainedTextures: &retainedTextures
            ),
            let toTexture = transitionTexture(
                buffer: frame.toBuffer,
                image: frame.toStillImage,
                key: frame.toImageKey,
                retainedTextures: &retainedTextures
            )
        else {
            return
        }
        var state = Self.transitionState(
            frame: frame,
            fromSize: CGSize(
                width: fromTexture.width,
                height: fromTexture.height
            ),
            toSize: CGSize(
                width: toTexture.width,
                height: toTexture.height
            ),
            renderSize: renderSize
        )
        encodeTransition(
            frame: frame,
            from: fromTexture,
            toTexture: toTexture,
            state: &state,
            encoder: encoder
        )
    }

    private struct TransitionDrawState {
        var quad = QuadUniforms.fullFrame
        var uniforms: TransitionUniforms
        var colorUniforms: TransitionColorUniforms
    }

    private func encodeTransition(
        frame: MetalTransitionFrame,
        from: MTLTexture,
        toTexture: MTLTexture,
        state: inout TransitionDrawState,
        encoder: MTLRenderCommandEncoder
    ) {
        encoder.setRenderPipelineState(transitionPipeline)
        encoder.setVertexBytes(
            &state.quad,
            length: MemoryLayout<QuadUniforms>.stride,
            index: 0
        )
        encoder.setFragmentBytes(
            &state.uniforms,
            length: MemoryLayout<TransitionUniforms>.stride,
            index: 0
        )
        encoder.setFragmentBytes(
            &state.colorUniforms,
            length: MemoryLayout<TransitionColorUniforms>.stride,
            index: 1
        )
        encoder.setFragmentTexture(from, index: 0)
        encoder.setFragmentTexture(toTexture, index: 1)
        encoder.setFragmentTexture(
            frame.fromLUT.flatMap { lutTexture(for: $0) },
            index: 2
        )
        encoder.setFragmentTexture(
            frame.toLUT.flatMap { lutTexture(for: $0) },
            index: 3
        )
        encoder.setFragmentTexture(
            frame.fromMask.flatMap { maskTexture(for: $0) },
            index: 4
        )
        encoder.setFragmentTexture(
            frame.toMask.flatMap { maskTexture(for: $0) },
            index: 5
        )
        encoder.setFragmentTexture(
            frame.fromColor.curves.flatMap { curveTexture(for: $0) },
            index: 6
        )
        encoder.setFragmentTexture(
            frame.toColor.curves.flatMap { curveTexture(for: $0) },
            index: 7
        )
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(
            type: .triangleStrip,
            vertexStart: 0,
            vertexCount: 4
        )
    }

    private static func transitionState(
        frame: MetalTransitionFrame,
        fromSize: CGSize,
        toSize: CGSize,
        renderSize: CGSize
    ) -> TransitionDrawState {
        TransitionDrawState(
            uniforms: transitionUniforms(
                frame: frame,
                fromSize: fromSize,
                toSize: toSize,
                renderSize: renderSize
            ),
            colorUniforms: TransitionColorUniforms(
                fromColor: ColorUniforms(
                    color: frame.fromColor,
                    lut: frame.fromLUT,
                    strength: frame.fromLUTStrength,
                    chromaKey: frame.fromChromaKey,
                    secondary: frame.fromSecondary
                ),
                toColor: ColorUniforms(
                    color: frame.toColor,
                    lut: frame.toLUT,
                    strength: frame.toLUTStrength,
                    chromaKey: frame.toChromaKey,
                    secondary: frame.toSecondary
                )
            )
        )
    }

    static func transitionUniforms(
        frame: MetalTransitionFrame,
        fromSize: CGSize,
        toSize: CGSize,
        renderSize: CGSize
    ) -> TransitionUniforms {
        let fromFit = sourceFit(
            sourceSize: fromSize,
            preferred: frame.fromPreferredTransform,
            renderSize: renderSize
        )
        let toFit = sourceFit(
            sourceSize: toSize,
            preferred: frame.toPreferredTransform,
            renderSize: renderSize
        )
        return TransitionUniforms(
            progress: min(max(frame.progress, 0), 1),
            kind: frame.kind.renderIndex,
            fromScale: fromFit.scale,
            fromOffset: fromFit.offset,
            toScale: toFit.scale,
            toOffset: toFit.offset,
            hasFromMask: frame.fromMask == nil ? 0 : 1,
            hasToMask: frame.toMask == nil ? 0 : 1
        )
    }

    static func sourceFit(
        sourceSize: CGSize,
        preferred: CGAffineTransform,
        renderSize: CGSize
    ) -> (scale: SIMD2<Float>, offset: SIMD2<Float>) {
        let oriented = CGRect(origin: .zero, size: sourceSize)
            .applying(preferred)
        let width = abs(oriented.width)
        let height = abs(oriented.height)
        guard
            width > 0,
            height > 0,
            renderSize.width > 0,
            renderSize.height > 0
        else {
            return (SIMD2(1, 1), .zero)
        }
        let sourceAspect = width / height
        let frameAspect = renderSize.width / renderSize.height
        if sourceAspect > frameAspect {
            let scaleY = Float(frameAspect / sourceAspect)
            return (SIMD2(1, scaleY), SIMD2(0, (1 - scaleY) / 2))
        }
        let scaleX = Float(sourceAspect / frameAspect)
        return (SIMD2(scaleX, 1), SIMD2((1 - scaleX) / 2, 0))
    }

    static func quad(
        transform: ClipTransform,
        sourceSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) -> QuadUniforms {
        guard
            let geometry = QuadGeometry(
                transform: transform,
                sourceSize: sourceSize,
                preferredTransform: preferredTransform,
                renderSize: renderSize
            )
        else {
            return .zero
        }
        return QuadUniforms(
            corner0: geometry.point(-geometry.width / 2, -geometry.height / 2),
            corner1: geometry.point(geometry.width / 2, -geometry.height / 2),
            corner2: geometry.point(-geometry.width / 2, geometry.height / 2),
            corner3: geometry.point(geometry.width / 2, geometry.height / 2),
            uv0: geometry.uv(0, 0),
            uv1: geometry.uv(geometry.orientedWidth, 0),
            uv2: geometry.uv(0, geometry.orientedHeight),
            uv3: geometry.uv(geometry.orientedWidth, geometry.orientedHeight)
        )
    }

    func makeTexture(
        from pixelBuffer: CVPixelBuffer,
        width: Int? = nil,
        height: Int? = nil
    ) throws -> (metal: MTLTexture, wrapper: CVMetalTexture) {
        let pixelWidth = width ?? CVPixelBufferGetWidth(pixelBuffer)
        let pixelHeight = height ?? CVPixelBufferGetHeight(pixelBuffer)
        var cacheTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            pixelWidth,
            pixelHeight,
            0,
            &cacheTexture
        )
        guard
            status == kCVReturnSuccess,
            let cacheTexture,
            let texture = CVMetalTextureGetTexture(cacheTexture)
        else {
            throw MetalRenderError.textureCreationFailed
        }
        return (texture, cacheTexture)
    }

    func makeTexture(
        from pixelBuffer: CVPixelBuffer
    ) -> (metal: MTLTexture, wrapper: CVMetalTexture)? {
        try? makeTexture(from: pixelBuffer, width: nil, height: nil)
    }
}
