import CoreGraphics
import Foundation
import ImageIO
import Metal
import AlbumistMap

enum CinemaTerrainError: Error, LocalizedError {
    case manifestMissing(URL)
    case imageDecodeFailed(URL)
    case textureAllocationFailed

    var errorDescription: String? {
        switch self {
        case .manifestMissing(let u): "tuscany_poc.albdem manifest.json fehlt unter \(u.path)"
        case .imageDecodeFailed(let u): "Konnte PNG-Textur nicht dekodieren: \(u.lastPathComponent)"
        case .textureAllocationFailed: "Metal-Textur für Terrain konnte nicht allokiert werden."
        }
    }
}

struct CinemaTerrainManifest: Codable, Sendable {
    struct Projection: Codable, Sendable {
        let originLatitude: Double
        let originLongitude: Double
        let extentMeters: Double
        let gridSize: Int
        let texelMeters: Double
    }
    struct Elevation: Codable, Sendable {
        let minMeters: Double
        let maxMeters: Double
    }
    let formatVersion: Int
    let bundleId: String
    let projection: Projection
    let elevation: Elevation
}

/// Geladenes Terrain-Bundle im GPU-VRAM (12 MB total: 8 MB r16Unorm DEM + 4 MB r8Uint Landcover).
final class CinemaTerrainPackage {
    let manifest: CinemaTerrainManifest
    let heightTexture: any MTLTexture      // r16Unorm, 2048x2048
    let landcoverTexture: any MTLTexture   // r8Uint, 2048x2048
    let elevationSampler: CinemaElevationSampler

    init(bundleURL: URL, device: any MTLDevice) throws {
        let manifestURL = bundleURL.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw CinemaTerrainError.manifestMissing(manifestURL)
        }
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(CinemaTerrainManifest.self, from: manifestData)
        self.manifest = manifest

        let coarseURL = bundleURL.appendingPathComponent("height_coarse.json")
        let coarseData = try Data(contentsOf: coarseURL)
        self.elevationSampler = try JSONDecoder().decode(CinemaElevationSampler.self, from: coarseData)

        let heightURL = bundleURL.appendingPathComponent("height_u16.png")
        let lcURL = bundleURL.appendingPathComponent("landcover_u8.png")
        self.heightTexture = try Self.loadR16UnormPNG(url: heightURL, device: device)
        self.landcoverTexture = try Self.loadR8UintPNG(url: lcURL, device: device)
    }

    private static func loadR16UnormPNG(url: URL, device: any MTLDevice) throws -> any MTLTexture {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw CinemaTerrainError.imageDecodeFailed(url) }

        let w = cg.width, h = cg.height
        var pixels = [UInt16](repeating: 0, count: w * h)
        let cs = CGColorSpaceCreateDeviceGray()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 2,
            space: cs, bitmapInfo: info.rawValue
        ) else { throw CinemaTerrainError.imageDecodeFailed(url) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { throw CinemaTerrainError.textureAllocationFailed }
        pixels.withUnsafeBytes { ptr in
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: w * 2)
        }
        return tex
    }

    private static func loadR8UintPNG(url: URL, device: any MTLDevice) throws -> any MTLTexture {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw CinemaTerrainError.imageDecodeFailed(url) }

        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { throw CinemaTerrainError.imageDecodeFailed(url) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Uint, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { throw CinemaTerrainError.textureAllocationFailed }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w)
        return tex
    }
}
