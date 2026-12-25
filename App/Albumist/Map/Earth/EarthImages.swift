import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import MetalKit

/// The earth's pictures as the shader reads them (`EarthShader`): the day in colour, all others one value for each point.
struct EarthTextures: @unchecked Sendable {
    let day: any MTLTexture
    let relief: any MTLTexture
    let lights: any MTLTexture
    let shallows: any MTLTexture
    let border: any MTLTexture
    let country: any MTLTexture
    let coverage: any MTLTexture

    var all: [any MTLTexture] { [day, relief, lights, shallows, border, country, coverage] }
    var megabytes: Int { all.reduce(0) { $0 + $1.allocatedSize } / 1_048_576 }
}

struct EarthLoadError: Error {
    let message: String
}

/// A device handed to work off the main thread: Metal's devices may be used from any thread.
struct EarthDevice: @unchecked Sendable {
    let device: any MTLDevice
}

/// Loads the pictures from the app itself, never from the network (`EarthImageSource.txt` says where they come from):
/// `EarthBlueMarble-5400.jpg` the day, `EarthDetail.jpg` relief, lights and shallow sea, `EarthMask.png` the way to the next border,
/// the country's number (`EarthCountries`) and land. Plain values, no colour conversion: the shader works on the pictures' own.
enum EarthImages {
    /// `load` off the main thread, as a part of the task that asks.
    @concurrent
    static func loaded(_ box: EarthDevice, width: Int? = nil) async -> Result<EarthTextures, EarthLoadError> { load(box, width: width) }

    /// `width`: smaller pictures, for a small earth (`EarthStill`): the whole ones take about 170 MB.
    static func load(_ box: EarthDevice, width: Int? = nil) -> Result<EarthTextures, EarthLoadError> {
        let device = box.device
        do {
            guard let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer() else { throw EarthLoadError(message: "Metal queue") }
            let options: [MTKTextureLoader.Option: Any] = [
                .SRGB: NSNumber(value: false),
                .generateMipmaps: NSNumber(value: true),
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
            ]
            let loader = MTKTextureLoader(device: device), file = try url("EarthBlueMarble-5400", "jpg")
            let day = if let width { try smaller(file, width: width, device: device) } else { try loader.newTexture(URL: file, options: options) }
            try goOn()
            let detail = try channels(of: "EarthDetail", "jpg", smooth: [true, true, true], width: width, device: device)
            try goOn()
            let mask = try channels(of: "EarthMask", "png", smooth: [true, false, true], width: width, device: device)
            try goOn()
            guard let blit = commands.makeBlitCommandEncoder() else { throw EarthLoadError(message: "Metal blit") }
            for texture in detail + mask + (width == nil ? [] : [day]) {
                if texture.mipmapLevelCount > 1 { blit.generateMipmaps(for: texture) }
                blit.optimizeContentsForGPUAccess(texture: texture)
            }
            blit.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            guard commands.status == .completed else { throw EarthLoadError(message: commands.error?.localizedDescription ?? "Metal blit") }
            return .success(EarthTextures(day: day, relief: detail[0], lights: detail[1], shallows: detail[2],
                                          border: mask[0], country: mask[1], coverage: mask[2]))
        } catch let error as EarthLoadError {
            return .failure(error)
        } catch {
            return .failure(EarthLoadError(message: error.localizedDescription))
        }
    }

    /// The page closed meanwhile: nobody needs the pictures any more.
    private static func goOn() throws {
        if Task.isCancelled { throw EarthLoadError(message: "closed") }
    }

    private static func url(_ name: String, _ type: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: type) else { throw EarthLoadError(message: "\(name).\(type)") }
        return url
    }

    /// A photo of the earth at a smaller size, read as such: never whole in memory. Its bytes are put in the texture's order here: given to
    /// Metal's loader as ImageIO makes them (an unused byte, red, green, blue), it took them for blue, green, red and an unused one, and on
    /// the way out of the tile the countries were violet until the whole pictures came (Mac run 51514843320, 24.12.2026).
    private static func smaller(_ file: URL, width: Int, device: any MTLDevice) throws -> any MTLTexture {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                          kCGImageSourceThumbnailMaxPixelSize: width] as CFDictionary) else {
            throw EarthLoadError(message: file.lastPathComponent)
        }
        let columns = image.width, rows = image.height
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: columns, height: rows, mipmapped: true)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .shared
        guard let context = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let data = context.data,
              let texture = device.makeTexture(descriptor: descriptor) else { throw EarthLoadError(message: "\(file.lastPathComponent): memory") }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        withExtendedLifetime(context) {
            texture.replace(region: MTLRegionMake2D(0, 0, columns, rows), mipmapLevel: 0, withBytes: data, bytesPerRow: columns * 4)
        }
        return texture
    }

    /// Red, green and blue of a picture as a texture each; `smooth`: with smaller sizes of itself for the whole earth. The country's
    /// number has none: between two numbers there is no third.
    private static func channels(of name: String, _ type: String, smooth: [Bool], width smaller: Int?,
                                 device: any MTLDevice) throws -> [any MTLTexture] {
        let file = try url(name, type)
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw EarthLoadError(message: "\(name).\(type)")
        }
        // Drawn smaller without blending, below: the countries' numbers stay numbers.
        let width = min(smaller ?? image.width, image.width), height = image.height * width / image.width
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        // Four bytes a point: red, green, blue and one unused.
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let data = context.data else {
            throw EarthLoadError(message: "\(name): memory")
        }
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var picture = vImage_Buffer(data: data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
        var planes = try (0..<4).map { _ in try vImage_Buffer(width: width, height: height, bitsPerPixel: 8) }
        defer { for plane in planes { plane.free() } }
        // The function's order is that of the bytes in memory.
        guard vImageConvert_ARGB8888toPlanar8(&picture, &planes[0], &planes[1], &planes[2], &planes[3], vImage_Flags(kvImageNoFlags)) == kvImageNoError else {
            throw EarthLoadError(message: "\(name): planes")
        }
        return try zip(planes, smooth).map { plane, smooth in
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: smooth)
            descriptor.usage = smooth ? [.shaderRead, .renderTarget] : .shaderRead
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor), let bytes = plane.data else { throw EarthLoadError(message: "\(name): texture") }
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: plane.rowBytes)
            return texture
        }
    }
}
