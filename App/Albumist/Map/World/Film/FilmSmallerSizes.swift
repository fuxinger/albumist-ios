import Metal

extension MTLCommandQueue {
    /// The picture with its smaller sizes (its mipmaps), which stand in where it is drawn small. iOS refuses the graphics chip's work while the
    /// app is in the background („Preparing your Metal app to run in the background“), and what the smaller sizes show then is undefined,
    /// mostly black: a photo got ready just as the user left the app came back dark (second check of 23.12.2026). So they count only once the
    /// chip has made them; else the picture goes without them. Waits for the chip: off the main thread.
    func withSmallerSizes(_ texture: any MTLTexture) -> (any MTLTexture)? {
        guard texture.mipmapLevelCount > 1 else { return texture }
        if let commands = makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            if commands.status == .completed { return texture }
        }
        return texture.withoutSmallerSizes
    }

    /// The same again once single places of the picture have changed. Nobody waits: the chip makes them before whatever it gets later in this
    /// queue, and where iOS refuses, the sizes made before stay.
    func renewSmallerSizes(of texture: any MTLTexture) {
        guard texture.mipmapLevelCount > 1, let commands = makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
    }

    /// Whether the chip works for the app right now: not in the background.
    var isAnswering: Bool {
        guard let commands = makeCommandBuffer() else { return false }
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed
    }
}

extension MTLTexture {
    var withoutSmallerSizes: (any MTLTexture)? {
        makeTextureView(pixelFormat: pixelFormat, textureType: textureType, levels: 0..<1, slices: 0..<arrayLength)
    }
}
