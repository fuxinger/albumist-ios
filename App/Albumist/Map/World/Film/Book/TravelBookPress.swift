import CoreGraphics
import MetalKit
import AlbumistMap

/// Makes pictures into what the graphics chip reads (textures), off the main thread.
struct TravelBookPress: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue

    /// A surface from the app itself, with smaller sizes of itself for far away. `isColour`: a photo's colours; else plain numbers.
    func surface(_ name: String, isColour: Bool) throws -> any MTLTexture {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg") else { throw TravelBookError(message: name) }
        return try MTKTextureLoader(device: device).newTexture(URL: url, options: [
            .SRGB: NSNumber(value: isColour),
            .generateMipmaps: NSNumber(value: true),
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
        ])
    }

    /// One colour, blue first.
    func plain(_ colour: [UInt8], isColour: Bool) throws -> any MTLTexture {
        try numbers(colour, 1, 1, isColour ? .bgra8Unorm_srgb : .bgra8Unorm)
    }

    /// Numbers for each point, row by row from the top.
    func numbers<Value>(_ values: [Value], _ width: Int, _ height: Int, _ format: MTLPixelFormat) throws -> any MTLTexture {
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        (asked.usage, asked.storageMode) = (.shaderRead, .shared)
        guard let texture = device.makeTexture(descriptor: asked), values.count * MemoryLayout<Value>.stride % height == 0 else {
            throw TravelBookError(message: "numbers")
        }
        values.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: start, bytesPerRow: bytes.count / height)
        }
        return texture
    }

    /// A drawing `width` by `height` points large, from its upper left corner down, with smaller sizes of itself.
    /// `colours`: whose colours its numbers mean.
    func drawn(_ width: Int, _ height: Int, isColour: Bool = true, colours: CFString = CGColorSpace.sRGB,
               _ draw: (CGContext) -> Void) throws -> any MTLTexture {
        try finished([try canvas(width, height, colours, draw)], width, height, isColour: isColour, isStack: false)
    }

    /// Several pictures of one size, one behind the other; none: an empty one.
    func stacked(_ pictures: [CGImage], side: Int) throws -> any MTLTexture {
        let sheets = pictures.isEmpty ? [try canvas(side, side) { _ in }] : try pictures.map { picture in
            try canvas(side, side) { Self.put(picture, in: CGRect(x: 0, y: 0, width: side, height: side), of: $0) }
        }
        return try finished(sheets, side, side, isColour: true, isStack: true)
    }

    /// A drawing whose single places can still be drawn again before it is first shown (`again`).
    struct Draft: @unchecked Sendable {
        let texture: any MTLTexture
        fileprivate let sheet: CGContext

        /// What lies on it now.
        var picture: CGImage? { sheet.makeImage() }
    }

    func draft(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) throws -> Draft {
        let sheet = try canvas(width, height, CGColorSpace.sRGB, draw)
        return Draft(texture: try finished([sheet], width, height, isColour: true, isStack: false), sheet: sheet)
    }

    /// `draw` draws the whole anew, and only `places` of it, in the draft's own points, take it on.
    func again(_ draft: Draft, _ places: [CGRect], _ draw: (CGContext) -> Void) {
        let all = CGRect(x: 0, y: 0, width: draft.texture.width, height: draft.texture.height), row = draft.sheet.bytesPerRow
        let parts = places.map { $0.integral.intersection(all) }.filter { !$0.isEmpty }
        guard !parts.isEmpty, let bytes = draft.sheet.data else { return }
        for part in parts {
            draft.sheet.saveGState()
            draft.sheet.clip(to: part)
            draw(draft.sheet)
            draft.sheet.restoreGState()
            draft.texture.replace(region: MTLRegionMake2D(Int(part.minX), Int(part.minY), Int(part.width), Int(part.height)), mipmapLevel: 0,
                                  withBytes: bytes + Int(part.minY) * row + Int(part.minX) * 4, bytesPerRow: row)
        }
        queue.renewSmallerSizes(of: draft.texture)
    }

    /// Draws a picture upright into a context that counts from the top (`sheet`).
    static func put(_ picture: CGImage, in place: CGRect, of context: CGContext) {
        context.saveGState()
        context.translateBy(x: place.minX, y: place.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(picture, in: CGRect(origin: .zero, size: place.size))
        context.restoreGState()
    }

    private func canvas(_ width: Int, _ height: Int, _ colours: CFString = CGColorSpace.sRGB, _ draw: (CGContext) -> Void) throws -> CGContext {
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let space = CGColorSpace(name: colours),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)
        else { throw TravelBookError(message: "sheet") }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context)
        return context
    }

    private func finished(_ sheets: [CGContext], _ width: Int, _ height: Int, isColour: Bool, isStack: Bool) throws -> any MTLTexture {
        let format = isColour ? MTLPixelFormat.bgra8Unorm_srgb : .bgra8Unorm
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: true)
        if isStack { (asked.textureType, asked.arrayLength) = (.type2DArray, sheets.count) }
        (asked.usage, asked.storageMode) = ([.shaderRead, .renderTarget], .shared)
        guard let texture = device.makeTexture(descriptor: asked) else { throw TravelBookError(message: "picture") }
        for (index, sheet) in sheets.enumerated() {
            guard let bytes = sheet.data else { throw TravelBookError(message: "picture") }
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, slice: index, withBytes: bytes, bytesPerRow: width * 4,
                            bytesPerImage: 0)
        }
        guard let finished = queue.withSmallerSizes(texture) else { throw TravelBookError(message: "picture") }
        return finished
    }
}
