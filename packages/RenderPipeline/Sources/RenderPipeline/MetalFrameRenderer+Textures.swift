import CoreVideo
import Metal
import TimelineCore

extension MetalFrameRenderer {
    func maskTexture(for coverage: MaskCoverage) -> MTLTexture? {
        if let cached = maskTextures[coverage.id] {
            return cached
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2D
        descriptor.pixelFormat = .r8Unorm
        descriptor.width = coverage.size
        descriptor.height = coverage.size
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        coverage.bytes.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else {
                return
            }
            texture.replace(
                region: MTLRegionMake2D(
                    0,
                    0,
                    coverage.size,
                    coverage.size
                ),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: coverage.size
            )
        }
        if maskTextures.count > 32 {
            maskTextures.removeAll()
        }
        maskTextures[coverage.id] = texture
        return texture
    }

    func lutTexture(for table: LUTTable) -> MTLTexture? {
        if let cached = lutTextures[table.id] {
            return cached
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba32Float
        descriptor.width = table.size
        descriptor.height = table.size
        descriptor.depth = table.size
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        let bytesPerRow = table.size * MemoryLayout<Float>.size * 4
        let bytesPerImage = bytesPerRow * table.size
        let didCopy = table.rgba.withUnsafeBytes { bytes -> Bool in
            guard let base = bytes.baseAddress else {
                return false
            }
            texture.replace(
                region: MTLRegionMake3D(
                    0,
                    0,
                    0,
                    table.size,
                    table.size,
                    table.size
                ),
                mipmapLevel: 0,
                slice: 0,
                withBytes: base,
                bytesPerRow: bytesPerRow,
                bytesPerImage: bytesPerImage
            )
            return true
        }
        guard didCopy else {
            return nil
        }
        // A rebuild creates fresh tables; do not hold every historical LUT.
        if lutTextures.count > 32 {
            lutTextures.removeAll()
        }
        lutTextures[table.id] = texture
        return texture
    }

    func stillTexture(for key: String, image: CGImage) -> MTLTexture? {
        if let cached = stillTextures[key] {
            return cached
        }
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard
            let context = CGContext(
                data: &bytes,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2D
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = width
        descriptor.height = height
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: width * 4
            )
        }
        if stillTextures.count > 64 {
            stillTextures.removeAll()
        }
        stillTextures[key] = texture
        return texture
    }

    func transitionTexture(
        buffer: CVPixelBuffer?,
        image: CGImage?,
        key: String?,
        retainedTextures: inout [CVMetalTexture]
    ) -> MTLTexture? {
        if let buffer {
            guard let made = makeTexture(from: buffer) else { return nil }
            retainedTextures.append(made.wrapper)
            return made.metal
        }
        if let image {
            return stillTexture(for: key ?? "transition-image", image: image)
        }
        return nil
    }

}
